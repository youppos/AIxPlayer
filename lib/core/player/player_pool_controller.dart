import 'dart:async';

import '../models/media_item.dart';
import 'video_engine.dart';

/// Resolves a playable [Uri] for a [MediaItem] when loading into the pool.
typedef PlayableUriResolver = Future<Uri> Function(MediaItem item);

/// Resolves both playable [Uri] and optional HTTP headers for a [MediaItem].
typedef PlayableStreamResolver =
    Future<({Uri uri, Map<String, String> headers})> Function(MediaItem item);

/// Sliding-window video player pool strictly capping active decoder instances
/// to at most 3 (`[currentIndex - 1, currentIndex, currentIndex + 1]`).
///
/// Recycles the 3 [VideoPlayerHandle] instances via `stop()` + `open()` instead
/// of disposing `libmpv` handles on every swipe, preventing `NativeCallable`
/// teardown races and avoiding texture re-allocation overhead.
class PlayerPoolController {
  PlayerPoolController({
    required this.engine,
    required this.uriResolver,
    this.streamResolver,
    this.preloadDelay = Duration.zero,
    this.onSlotChanged,
  });

  final VideoEngine engine;
  final PlayableUriResolver uriResolver;
  final PlayableStreamResolver? streamResolver;
  final Duration preloadDelay;
  final void Function(int index)? onSlotChanged;

  final Map<int, VideoPlayerHandle> _slots = {};
  final List<VideoPlayerHandle> _recycled = [];
  final Map<int, Future<VideoPlayerHandle?>> _loads = {};
  final Set<VideoPlayerHandle> _inFlightHandles = {};
  List<MediaItem> _items = const [];
  int _activeIndex = -1;
  int _playlistEpoch = 0;
  bool _disposed = false;

  /// Number of currently bound feed slots in the sliding window (always <= 3).
  int get activeCount => _slots.length;

  /// Currently focused feed index.
  int get activeIndex => _activeIndex;

  /// Returns the handle for [index] if loaded in the sliding window.
  VideoPlayerHandle? handleAt(int index) => _slots[index];

  /// Replaces the backing playlist and resets playback slots.
  Future<void> setPlaylist(
    List<MediaItem> items, {
    int initialIndex = 0,
    bool autoPlay = true,
  }) async {
    final epoch = ++_playlistEpoch;
    _items = List<MediaItem>.unmodifiable(items);
    if (_items.isEmpty) {
      _activeIndex = -1;
      await _recycleAllSlots();
      return;
    }
    final clamped = initialIndex.clamp(0, _items.length - 1);
    _activeIndex = clamped;
    await _recycleAllSlots();
    if (_disposed || epoch != _playlistEpoch || _activeIndex != clamped) return;
    await activateIndex(clamped, autoPlay: autoPlay);
  }

  /// Activates [index], recycles handles outside `[index - 1, index + 1]`,
  /// pauses neighbors, optionally starts playing [index], and silently preloads
  /// adjacent slots inside the 3-slot window (`index + 1` and `index - 1`),
  /// prioritizing the current swipe direction.
  ///
  /// When [restartIfCached] is `true` and [index] is already cached inside the
  /// sliding window with a non-zero position (e.g. swiping back up with
  /// auto-resume disabled), it seeks back to [Duration.zero] before playing.
  Future<void> activateIndex(
    int index, {
    bool autoPlay = true,
    bool restartIfCached = false,
  }) async {
    if (_disposed || _items.isEmpty) return;
    if (index < 0 || index >= _items.length) return;
    final previousIndex = _activeIndex;
    final movingBackward = previousIndex > index;
    _activeIndex = index;
    final epoch = _playlistEpoch;

    final keepRangeStart = index - 1;
    final keepRangeEnd = index + 1;

    // 1. Recycle handles outside the 3-slot window without tearing down libmpv.
    final evictKeys = _slots.keys
        .where((k) => k < keepRangeStart || k > keepRangeEnd)
        .toList(growable: false);
    for (final key in evictKeys) {
      final handle = _slots.remove(key);
      if (handle != null && !handle.isDisposed) {
        await handle.pause();
        await handle.stop();
        _recycled.add(handle);
      }
    }

    // 2. Pause neighbors inside the window.
    for (final entry in _slots.entries.toList()) {
      if (_disposed || epoch != _playlistEpoch || _activeIndex != index) return;
      if (entry.key != index) {
        await entry.value.pause();
        await entry.value.setVolume(0);
      }
    }

    // 3. Ensure active index is loaded and playing/paused per [autoPlay].
    if (_disposed || epoch != _playlistEpoch || _activeIndex != index) return;
    final wasCached = _slots.containsKey(index);
    final currentHandle = await _ensureLoaded(index, autoPlay: autoPlay);
    if (_disposed || epoch != _playlistEpoch || _activeIndex != index) return;
    if (currentHandle != null && _activeIndex == index && !_disposed) {
      if (wasCached &&
          restartIfCached &&
          currentHandle.currentPosition > Duration.zero) {
        await currentHandle.seek(Duration.zero);
      }
      await currentHandle.setVolume(100);
      if (autoPlay) {
        await currentHandle.play();
      } else {
        await currentHandle.pause();
      }
    }

    // 4. Silently preload adjacent items inside `[index - 1, index + 1]`
    // paused & muted, prioritizing the current swipe direction so swiping
    // back up (e.g. 2 -> 1 -> 0) warms `index - 1` before the next swipe.
    // Network/SMB sources are limited to 1 delayed preload per activation to
    // avoid competing for bandwidth with the active stream.
    final preloadOrder = movingBackward
        ? <int>[index - 1, index + 1]
        : <int>[index + 1, index - 1];
    var scheduledNetworkPreload = false;
    for (final targetIndex in preloadOrder) {
      if (_disposed || epoch != _playlistEpoch || _activeIndex != index) return;
      if (targetIndex < 0 ||
          targetIndex >= _items.length ||
          _slots.containsKey(targetIndex)) {
        continue;
      }
      final isNetwork = _items[targetIndex].sourceType.isNetworkSource;
      if (isNetwork) {
        if (scheduledNetworkPreload) continue;
        scheduledNetworkPreload = true;
      }
      final shouldDelay = preloadDelay > Duration.zero && isNetwork;
      if (shouldDelay) {
        unawaited(
          Future<void>.delayed(preloadDelay, () async {
            if (_disposed || epoch != _playlistEpoch || _activeIndex != index) {
              return;
            }
            final loaded = await _ensureLoaded(targetIndex, autoPlay: false);
            if (loaded != null && !_disposed && epoch == _playlistEpoch) {
              onSlotChanged?.call(targetIndex);
            }
          }),
        );
      } else {
        final loaded = await _ensureLoaded(targetIndex, autoPlay: false);
        if (loaded != null && !_disposed && epoch == _playlistEpoch) {
          onSlotChanged?.call(targetIndex);
        }
      }
    }
  }

  /// Pauses the currently active player (e.g. when app goes to background).
  Future<void> pauseActive() async {
    final handle = _slots[_activeIndex];
    if (handle != null) {
      await handle.pause();
    }
  }

  /// Resumes the currently active player (e.g. when returning to Feed tab).
  Future<void> resumeActive() async {
    final handle = _slots[_activeIndex];
    if (handle != null) {
      await handle.play();
    }
  }

  Future<VideoPlayerHandle?> _ensureLoaded(
    int index, {
    required bool autoPlay,
  }) async {
    if (_disposed || index < 0 || index >= _items.length) return null;
    // A swipe can arrive while the next video's URI or player is still opening.
    final pending = _loads[index];
    if (pending != null) return pending;
    if (_slots.containsKey(index)) return _slots[index];
    final load = _openItem(index, autoPlay, _playlistEpoch);
    _loads[index] = load;
    try {
      return await load;
    } finally {
      if (identical(_loads[index], load)) _loads.remove(index);
    }
  }

  Future<VideoPlayerHandle?> _openItem(
    int index,
    bool autoPlay,
    int epoch,
  ) async {
    final item = _items[index];
    final resolved = streamResolver != null
        ? await streamResolver!(item)
        : (uri: await uriResolver(item), headers: item.httpHeaders);
    if (_disposed ||
        epoch != _playlistEpoch ||
        (index - _activeIndex).abs() > 1) {
      return null;
    }
    final handle = _recycled.isNotEmpty
        ? _recycled.removeLast()
        : await engine.createPlayer();

    // Re-check epoch and window after async resolution in case playlist
    // changed or user swiped rapidly.
    if (_disposed ||
        epoch != _playlistEpoch ||
        (index - _activeIndex).abs() > 1) {
      if (!_disposed) {
        await handle.stop();
        _recycled.add(handle);
      } else {
        await handle.dispose();
      }
      return null;
    }

    _inFlightHandles.add(handle);
    try {
      await handle.setVolume(autoPlay ? 100 : 0);
      await handle.open(
        resolved.uri,
        play: autoPlay,
        httpHeaders: resolved.headers,
      );
      // Use live [_activeIndex] check rather than stale [autoPlay] alone so a
      // preloaded slot whose page became active mid-open is not re-paused.
      if ((index != _activeIndex && !autoPlay) || _disposed) {
        await handle.pause();
      } else if (index != _activeIndex) {
        await handle.pause();
      }
    } catch (_) {
      _inFlightHandles.remove(handle);
      await handle.dispose();
      rethrow;
    } finally {
      _inFlightHandles.remove(handle);
    }
    if (_disposed ||
        epoch != _playlistEpoch ||
        (index - _activeIndex).abs() > 1) {
      await handle.setVolume(0).catchError((_) {});
      await handle.pause().catchError((_) {});
      await handle.stop().catchError((_) {});
      if (!_disposed) {
        await handle.setRate(1.0).catchError((_) {});
        _recycled.add(handle);
      } else {
        await handle.dispose();
      }
      return null;
    }
    _slots[index] = handle;
    return handle;
  }

  Future<void> _recycleAllSlots() async {
    final handles = _slots.values.toList(growable: false);
    _slots.clear();
    _loads.clear();
    await Future.wait(
      handles.where((h) => !h.isDisposed).map((handle) async {
        await handle.setVolume(0).catchError((_) {});
        await handle.pause().catchError((_) {});
        await handle.setRate(1.0).catchError((_) {});
        await handle.stop().catchError((_) {});
        _recycled.add(handle);
      }),
    );
  }

  /// Disposes every player handle in the pool while keeping controller reusable.
  Future<void> disposeAllHandles() async {
    final all = <VideoPlayerHandle>[
      ..._slots.values,
      ..._recycled,
      ..._inFlightHandles,
    ];
    _slots.clear();
    _recycled.clear();
    _inFlightHandles.clear();
    _playlistEpoch++;
    _loads.clear();
    final active = all.where((h) => !h.isDisposed).toList(growable: false);
    // Silence and pause every decoder concurrently first so no sibling slot
    // keeps playing audio while waiting for sequential native disposal.
    await Future.wait(
      active.map((handle) async {
        await handle.setVolume(0).catchError((_) {});
        await handle.pause().catchError((_) {});
        await handle.stop().catchError((_) {});
      }),
    );
    await Future.wait(
      active.map((handle) => handle.dispose().catchError((_) {})),
    );
  }

  /// Permanently disposes this pool controller and all handles.
  Future<void> dispose() async {
    _disposed = true;
    _playlistEpoch++;
    await disposeAllHandles();
  }
}
