import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/media_item.dart';
import '../player/video_engine.dart';
import '../sources/native/local_media_bridge.dart';

/// Callback resolving a playable URI for thumbnail extraction.
typedef ThumbnailUriResolver = Future<Uri?> Function(MediaItem item);

/// Hybrid single-worker LIFO lazy thumbnail extraction service with `.nomedia`
/// gallery isolation and a 500 MB LRU disk cache cap.
///
/// - Local Android/iOS videos fast-path through native hardware
///   `ThumbnailUtils` / `MediaMetadataRetriever` (~10–30 ms per frame).
/// - SMB/NAS, WebDAV, or unsupported formats fall back to a single `media_kit`
///   keyframe capture worker that passes `item.httpHeaders`, waits for the
///   first decoded video frame (up to [frameReadyTimeout]), retries once on
///   transient failures, and logs concise failure reasons for debugging.
class ThumbnailService {
  ThumbnailService({
    required this.engine,
    this.maxCacheBytes = 500 * 1024 * 1024,
    this.interJobDelay = const Duration(milliseconds: 250),
    this.frameReadyTimeout = const Duration(seconds: 10),
    Directory? cacheDirectoryOverride,
  }) : _cacheDir = cacheDirectoryOverride;

  final VideoEngine engine;
  final int maxCacheBytes;
  final Duration interJobDelay;
  final Duration frameReadyTimeout;

  final ListQueue<_ThumbJob> _queue = ListQueue<_ThumbJob>();
  final Map<String, _ThumbJob> _pendingById = {};
  final Set<String> _failedIds = <String>{};
  Directory? _cacheDir;
  VideoPlayerHandle? _workerPlayer;
  bool _processing = false;
  bool _disposed = false;

  Future<Directory> _ensureCacheDir() async {
    if (_cacheDir != null) return _cacheDir!;
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'thumbnails'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final nomedia = File(p.join(dir.path, '.nomedia'));
    if (!await nomedia.exists()) {
      await nomedia.create();
    }
    _cacheDir = dir;
    return dir;
  }

  String _cacheKey(String itemId) {
    return sha256.convert(utf8.encode(itemId)).toString();
  }

  /// Clears in-memory failure marks so the next request retries previously
  /// failed items (e.g., after reconnecting to a NAS or manual refresh).
  void clearFailureCache() {
    _failedIds.clear();
  }

  /// Returns cached thumbnail file path immediately if present on disk.
  Future<String?> getCachedPath(String itemId) async {
    final dir = await _ensureCacheDir();
    final file = File(p.join(dir.path, '${_cacheKey(itemId)}.jpg'));
    if (await file.exists() && (await file.length()) > 0) {
      return file.path;
    }
    return null;
  }

  /// Persists raw JPEG [bytes] as the cached thumbnail for [itemId].
  Future<String?> saveThumbnailBytes(String itemId, Uint8List bytes) async {
    if (_disposed || bytes.isEmpty) return null;
    final dir = await _ensureCacheDir();
    final outPath = p.join(dir.path, '${_cacheKey(itemId)}.jpg');
    final outFile = File(outPath);
    await outFile.writeAsBytes(bytes, flush: true);
    _failedIds.remove(itemId);
    await _enforceLruLimit(dir);
    return outFile.path;
  }

  /// Captures a thumbnail directly from an already-playing [player] without
  /// opening any extra network stream. No-op when a cached thumbnail already
  /// exists on disk.
  Future<String?> captureFromActivePlayer(
    MediaItem item,
    VideoPlayerHandle player,
  ) async {
    if (_disposed || player.isDisposed) return null;
    if (item.thumbnailPath != null && item.thumbnailPath!.isNotEmpty) {
      return item.thumbnailPath;
    }
    final existing = await getCachedPath(item.id);
    if (existing != null) return existing;
    if (player.videoWidth <= 0 || player.videoHeight <= 0) return null;
    try {
      final bytes =
          await player.screenshot().timeout(const Duration(seconds: 3));
      if (bytes == null || bytes.isEmpty || _disposed) return null;
      return await saveThumbnailBytes(item.id, bytes);
    } catch (e) {
      debugPrint(
        '[Thumb] active-player capture skipped for "${item.title}": $e',
      );
      return null;
    }
  }

  /// Enqueues [item] at the front of the LIFO queue (visible viewport items
  /// take priority) and resolves with the cached JPEG file path, or `null`.
  Future<String?> requestThumbnail(
    MediaItem item,
    ThumbnailUriResolver uriResolver,
  ) async {
    if (_disposed) return null;
    final cached = await getCachedPath(item.id);
    if (cached != null) return cached;
    if (_failedIds.contains(item.id)) return null;

    final existing = _pendingById[item.id];
    if (existing != null) {
      return existing.completer.future;
    }

    final job = _ThumbJob(
      item: item,
      uriResolver: uriResolver,
      completer: Completer<String?>(),
    );
    _pendingById[item.id] = job;
    _queue.addFirst(job);
    unawaited(_drainQueue());
    return job.completer.future;
  }

  /// Cancels a queued (not yet started) thumbnail request when a card scrolls
  /// off-screen.
  void cancelPending(String itemId) {
    final job = _pendingById.remove(itemId);
    if (job != null) {
      _queue.remove(job);
      if (!job.completer.isCompleted) {
        job.completer.complete(null);
      }
    }
  }

  _ThumbJob? _activeJob;

  Future<void> _drainQueue() async {
    if (_processing || _disposed) return;
    _processing = true;
    try {
      final dir = await _ensureCacheDir();
      while (_queue.isNotEmpty && !_disposed) {
        final job = _queue.removeFirst();
        _pendingById.remove(job.item.id);
        _activeJob = job;
        try {
          String? resultPath;
          for (var attempt = 0; attempt < 2; attempt++) {
            if (_disposed || job.deleted) break;
            try {
              resultPath = await _extractSingle(job, dir);
              if (resultPath != null) break;
            } catch (e) {
              debugPrint(
                '[Thumb] attempt ${attempt + 1} failed for "${job.item.title}": $e',
              );
              await _workerPlayer
                  ?.stop()
                  .timeout(const Duration(seconds: 3), onTimeout: () {})
                  .catchError((_) {});
            }
            if (attempt == 0 && !_disposed && !job.deleted) {
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
          }
          if (job.deleted) {
            if (resultPath != null) {
              try {
                await File(resultPath).delete();
              } catch (_) {}
            }
            if (!job.completer.isCompleted) job.completer.complete(null);
            continue;
          }
          if (resultPath == null) {
            _failedIds.add(job.item.id);
          } else {
            _failedIds.remove(job.item.id);
            await _enforceLruLimit(dir);
          }
          if (!job.completer.isCompleted) {
            job.completer.complete(resultPath);
          }
        } catch (e) {
          debugPrint('[Thumb] unexpected error for "${job.item.title}": $e');
          _failedIds.add(job.item.id);
          if (!job.completer.isCompleted) {
            job.completer.complete(null);
          }
        } finally {
          _activeJob = null;
        }
        if (_queue.isNotEmpty && !_disposed) {
          final delay = job.item.sourceType == MediaSourceType.local
              ? const Duration(milliseconds: 30)
              : interJobDelay;
          await Future<void>.delayed(delay);
        }
      }
    } finally {
      _processing = false;
    }
  }

  /// Opens [uri] on the reused [player] and waits for a *fresh* decoded frame
  /// from the newly opened media.
  ///
  /// IMPORTANT: `media_kit` does not always reset `state.width`/`state.height`
  /// to 0 after `stop()`, so checking `player.videoWidth > 0` synchronously
  /// would immediately false-positive on the previous video's dimensions while
  /// the new stream is still at `dur=0ms`. We therefore subscribe BEFORE
  /// `open()` and require fresh stream signals (`position > 0` or fresh
  /// `duration > 0` + `videoSize`) from the new media.
  Future<bool> _openAndWaitForFirstFrame(
    VideoPlayerHandle player,
    Uri uri, {
    required Map<String, String> httpHeaders,
    required Duration timeout,
  }) async {
    final ready = Completer<bool>();
    var opened = false;
    var seenFreshSize = false;
    var seenFreshDuration = false;
    var seenFreshPosition = false;

    void tryComplete() {
      if (!opened || ready.isCompleted) return;
      final hasDims = player.videoWidth > 0 && player.videoHeight > 0;
      if ((seenFreshPosition && hasDims) ||
          (seenFreshSize && seenFreshDuration && hasDims)) {
        ready.complete(true);
      }
    }

    StreamSubscription<({int width, int height})>? sizeSub;
    StreamSubscription<Duration>? durSub;
    StreamSubscription<Duration>? posSub;
    try {
      sizeSub = player.videoSizeStream.listen((size) {
        if (size.width > 0 && size.height > 0) {
          seenFreshSize = true;
          tryComplete();
        }
      });
      durSub = player.durationStream.listen((dur) {
        if (dur > Duration.zero) {
          seenFreshDuration = true;
          tryComplete();
        }
      });
      posSub = player.positionStream.listen((pos) {
        if (pos > Duration.zero) {
          seenFreshPosition = true;
          tryComplete();
        }
      });

      await player
          .open(
            uri,
            play: true,
            httpHeaders: httpHeaders,
          )
          .timeout(const Duration(seconds: 10));
      opened = true;
      tryComplete();

      return await ready.future.timeout(timeout, onTimeout: () => false);
    } finally {
      await sizeSub?.cancel();
      await durSub?.cancel();
      await posSub?.cancel();
    }
  }

  Future<String?> _extractSingle(_ThumbJob job, Directory dir) async {
    final outPath = p.join(dir.path, '${_cacheKey(job.item.id)}.jpg');

    // Fast hardware path for local Android & iOS videos.
    if ((Platform.isAndroid || Platform.isIOS) &&
        job.item.sourceType == MediaSourceType.local &&
        !job.item.uri.startsWith('mock://')) {
      final ok = await LocalMediaBridge.extractLocalThumbnail(
        videoPath: job.item.uri,
        outputPath: outPath,
      );
      if (ok) return outPath;
    }

    Uri? uri;
    try {
      uri = await job.uriResolver(job.item).timeout(const Duration(seconds: 8));
    } on TimeoutException {
      uri = null;
    }
    if (uri == null || _disposed) {
      debugPrint('[Thumb] uri resolve null/timeout for "${job.item.title}"');
      return null;
    }

    _workerPlayer ??= await engine.createPlayer();
    final player = _workerPlayer!;
    try {
      await player.setVolume(0);
      final isLocalFile = uri.isScheme('file') ||
          job.item.sourceType == MediaSourceType.local;
      final waitTimeout =
          isLocalFile ? const Duration(seconds: 4) : frameReadyTimeout;
      final frameReady = await _openAndWaitForFirstFrame(
        player,
        uri,
        httpHeaders: job.item.httpHeaders,
        timeout: waitTimeout,
      );
      if (_disposed || job.deleted) return null;

      if (!frameReady && (player.videoWidth <= 0 || player.videoHeight <= 0)) {
        debugPrint(
          '[Thumb] frame ready timeout (${waitTimeout.inSeconds}s) for '
          '"${job.item.title}"',
        );
        return null;
      }

      // Give the decoder a settle window and capture an immediate fallback
      // frame before attempting a seek (large remote MKV/MP4 files can stall
      // on seek within short windows).
      await Future<void>.delayed(const Duration(milliseconds: 180));
      Uint8List? fallbackBytes;
      try {
        fallbackBytes =
            await player.screenshot().timeout(const Duration(seconds: 4));
      } catch (_) {}

      final duration = player.currentDuration;
      Uint8List? bytes;
      if (duration >= const Duration(seconds: 3)) {
        final targetMs = (duration.inMilliseconds * 0.1).round().clamp(500, 3000);
        try {
          await player
              .seek(Duration(milliseconds: targetMs))
              .timeout(const Duration(seconds: 6));
          await Future<void>.delayed(const Duration(milliseconds: 600));
          await player.pause();
          bytes =
              await player.screenshot().timeout(const Duration(seconds: 4));
        } catch (e) {
          debugPrint(
            '[Thumb] seek/capture skipped for "${job.item.title}": $e',
          );
        }
      } else {
        await player.pause();
      }

      if (bytes == null || bytes.isEmpty) {
        bytes = fallbackBytes;
      }
      if (bytes == null || bytes.isEmpty) {
        // Final retry on current frame directly.
        try {
          bytes =
              await player.screenshot().timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      if (bytes == null || bytes.isEmpty) {
        debugPrint(
          '[Thumb] empty screenshot for "${job.item.title}" '
          '(size=${player.videoWidth}x${player.videoHeight}, dur=${duration.inMilliseconds}ms)',
        );
        return null;
      }

      final outFile = File(outPath);
      await outFile.writeAsBytes(bytes, flush: true);
      return outFile.path;
    } finally {
      await player
          .stop()
          .timeout(const Duration(seconds: 3), onTimeout: () {})
          .catchError((_) {});
    }
  }

  Future<void> _enforceLruLimit(Directory dir) async {
    final files = <({File file, int size, DateTime modified})>[];
    var totalBytes = 0;

    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      if (p.basename(entity.path) == '.nomedia') continue;
      final stat = await entity.stat();
      totalBytes += stat.size;
      files.add((file: entity, size: stat.size, modified: stat.modified));
    }

    if (totalBytes <= maxCacheBytes) return;

    files.sort((a, b) => a.modified.compareTo(b.modified));
    for (final entry in files) {
      if (totalBytes <= maxCacheBytes) break;
      try {
        await entry.file.delete();
        totalBytes -= entry.size;
      } catch (_) {}
    }
  }

  /// Returns total bytes currently used by cached thumbnails.
  Future<int> getCacheSizeBytes() async {
    final dir = await _ensureCacheDir();
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && p.basename(entity.path) != '.nomedia') {
        total += (await entity.stat()).size;
      }
    }
    return total;
  }

  /// Deletes the cached thumbnail JPEG for [itemId] and cancels any pending job.
  Future<void> deleteThumbnail(String itemId) async {
    if (_activeJob?.item.id == itemId) _activeJob!.deleted = true;
    _failedIds.remove(itemId);
    cancelPending(itemId);
    final dir = await _ensureCacheDir();
    final file = File(p.join(dir.path, '${_cacheKey(itemId)}.jpg'));
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  /// Deletes cached thumbnail JPEGs for all given [itemIds].
  Future<void> deleteThumbnails(Iterable<String> itemIds) async {
    if (itemIds.isEmpty) return;
    for (final itemId in itemIds) {
      if (_activeJob?.item.id == itemId) _activeJob!.deleted = true;
      _failedIds.remove(itemId);
      cancelPending(itemId);
    }
    final dir = await _ensureCacheDir();
    for (final itemId in itemIds) {
      final file = File(p.join(dir.path, '${_cacheKey(itemId)}.jpg'));
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }

  /// Clears all cached thumbnails while keeping `.nomedia` intact.
  Future<void> clearCache() async {
    _failedIds.clear();
    final dir = await _ensureCacheDir();
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && p.basename(entity.path) != '.nomedia') {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    while (_queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (!job.completer.isCompleted) {
        job.completer.complete(null);
      }
    }
    _pendingById.clear();
    _failedIds.clear();
    await _workerPlayer?.dispose();
    _workerPlayer = null;
  }
}

class _ThumbJob {
  _ThumbJob({
    required this.item,
    required this.uriResolver,
    required this.completer,
  });

  bool deleted = false;
  final MediaItem item;
  final ThumbnailUriResolver uriResolver;
  final Completer<String?> completer;
}
