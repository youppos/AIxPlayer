import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'random_access_byte_source.dart';

/// Half-open byte interval `[start, end)`.
class ByteRange {
  const ByteRange(this.start, this.end);

  final int start;
  final int end;

  int get length => end - start;

  Map<String, int> toJson() => {'s': start, 'e': end};

  static ByteRange? fromJson(Object? raw) {
    if (raw is Map) {
      final s = raw['s'];
      final e = raw['e'];
      if (s is int && e is int && s >= 0 && e > s) {
        return ByteRange(s, e);
      }
    } else if (raw is List && raw.length == 2) {
      final s = raw[0];
      final e = raw[1];
      if (s is int && e is int && s >= 0 && e > s) {
        return ByteRange(s, e);
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is ByteRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '[$start, $end)';
}

/// A slice within a requested `[start, end)` read, indicating whether bytes
/// are already present on local disk ([isCached] == true) or must be fetched.
typedef ByteSegment = ({int start, int end, bool isCached});

/// Sorts and merges overlapping or directly adjacent [ranges].
List<ByteRange> mergeByteRanges(List<ByteRange> ranges) {
  if (ranges.length <= 1) {
    return ranges.where((r) => r.end > r.start).toList(growable: false);
  }
  final valid = ranges.where((r) => r.end > r.start).toList()
    ..sort((a, b) {
      final cmp = a.start.compareTo(b.start);
      return cmp != 0 ? cmp : a.end.compareTo(b.end);
    });
  if (valid.isEmpty) return const [];
  final merged = <ByteRange>[valid.first];
  for (var i = 1; i < valid.length; i++) {
    final cur = valid[i];
    final prev = merged.last;
    if (cur.start <= prev.end) {
      merged[merged.length - 1] =
          ByteRange(prev.start, math.max(prev.end, cur.end));
    } else {
      merged.add(cur);
    }
  }
  return merged;
}

/// Partitions `[start, end)` into ordered cached/uncovered [ByteSegment]s.
List<ByteSegment> planByteSegments(
  int start,
  int end,
  List<ByteRange> coveredRanges,
) {
  if (end <= start) return const [];
  final merged = mergeByteRanges(coveredRanges);
  final out = <ByteSegment>[];
  var cursor = start;
  for (final r in merged) {
    if (r.end <= cursor) continue;
    if (r.start >= end) break;
    if (r.start > cursor) {
      out.add((start: cursor, end: math.min(r.start, end), isCached: false));
    }
    final covStart = math.max(cursor, r.start);
    final covEnd = math.min(end, r.end);
    if (covEnd > covStart) {
      out.add((start: covStart, end: covEnd, isCached: true));
      cursor = covEnd;
    }
  }
  if (cursor < end) {
    out.add((start: cursor, end: end, isCached: false));
  }
  return out;
}

/// Persistent sparse/interval disk cache backing a single remote video.
///
/// Stores raw bytes in `<basePath>.rcache` and covered `[start, end)` intervals
/// in `<basePath>.rcache.idx`. All file mutations and index updates are
/// serialized through an async lock so concurrent HTTP Range requests (e.g.
/// MP4 header + trailing `moov` probes) remain consistent and crash-safe.
class RangeDiskCache {
  RangeDiskCache({
    required this.basePath,
    this.flushThresholdBytes = 256 * 1024,
    this.readChunkSize = 64 * 1024,
  });

  /// File path prefix without extension (e.g. `/cache/<sha256>`).
  final String basePath;
  final int flushThresholdBytes;
  final int readChunkSize;

  String get dataPath => '$basePath.rcache';
  String get indexPath => '$basePath.rcache.idx';

  bool _loaded = false;
  int _totalLength = 0;
  String? _contentType;
  List<ByteRange> _ranges = const [];
  int _bytesSinceFlush = 0;
  Future<void> _ioChain = Future<void>.value();

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _ioChain = _ioChain.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    final idxFile = File(indexPath);
    final dataFile = File(dataPath);
    if (!await idxFile.exists() || !await dataFile.exists()) {
      _ranges = const [];
      _totalLength = 0;
      return;
    }
    try {
      final raw = jsonDecode(await idxFile.readAsString());
      if (raw is! Map) return;
      final len = raw['length'];
      final type = raw['contentType'];
      final rawRanges = raw['ranges'];
      final fileLen = await dataFile.length();
      final parsed = <ByteRange>[];
      if (rawRanges is List) {
        for (final entry in rawRanges) {
          final r = ByteRange.fromJson(entry);
          if (r != null && r.start < fileLen) {
            parsed.add(ByteRange(r.start, math.min(r.end, fileLen)));
          }
        }
      }
      _totalLength = len is int && len > 0 ? len : 0;
      _contentType = type is String && type.isNotEmpty ? type : null;
      _ranges = mergeByteRanges(parsed);
    } catch (_) {
      _ranges = const [];
      _totalLength = 0;
    }
  }

  Future<int> getTotalLength() => _synchronized(() async {
        await _ensureLoaded();
        return _totalLength;
      });

  Future<String?> getContentType() => _synchronized(() async {
        await _ensureLoaded();
        return _contentType;
      });

  Future<List<ByteRange>> getCoveredRanges() => _synchronized(() async {
        await _ensureLoaded();
        return List<ByteRange>.unmodifiable(_ranges);
      });

  Future<bool> isComplete() => _synchronized(() async {
        await _ensureLoaded();
        if (_totalLength <= 0 || _ranges.length != 1) return false;
        return _ranges.first.start == 0 && _ranges.first.end >= _totalLength;
      });

  Future<void> setMetadata({
    required int totalLength,
    String? contentType,
  }) =>
      _synchronized(() async {
        await _ensureLoaded();
        var changed = false;
        if (totalLength > 0 && _totalLength != totalLength) {
          _totalLength = totalLength;
          changed = true;
        }
        if (contentType != null &&
            contentType.isNotEmpty &&
            _contentType != contentType) {
          _contentType = contentType;
          changed = true;
        }
        if (changed && _ranges.isNotEmpty) {
          await _writeIndexLocked();
        }
      });

  /// Writes [bytes] at exact file [offset] and merges the covered interval.
  Future<void> writeBytes(int offset, Uint8List bytes) {
    if (bytes.isEmpty || offset < 0) return Future<void>.value();
    return _synchronized(() async {
      await _ensureLoaded();
      final dataFile = File(dataPath);
      if (!await dataFile.parent.exists()) {
        await dataFile.parent.create(recursive: true);
      }
      final raf = await dataFile.open(mode: FileMode.append);
      try {
        await raf.setPosition(offset);
        await raf.writeFrom(bytes);
      } finally {
        await raf.close();
      }
      final updated = <ByteRange>[
        ..._ranges,
        ByteRange(offset, offset + bytes.length),
      ];
      _ranges = mergeByteRanges(updated);
      _bytesSinceFlush += bytes.length;
      if (_bytesSinceFlush >= flushThresholdBytes) {
        await _writeIndexLocked();
      }
    });
  }

  /// Reads `[start, end)` from local disk if present.
  Future<Uint8List> readSlice(int start, int end) => _synchronized(() async {
        await _ensureLoaded();
        final length = end - start;
        if (length <= 0) return Uint8List(0);
        final dataFile = File(dataPath);
        final raf = await dataFile.open(mode: FileMode.read);
        try {
          await raf.setPosition(start);
          final out = Uint8List(length);
          var readTotal = 0;
          while (readTotal < length) {
            final n = await raf.readInto(out, readTotal, length);
            if (n <= 0) break;
            readTotal += n;
          }
          return readTotal == length ? out : Uint8List.sublistView(out, 0, readTotal);
        } finally {
          await raf.close();
        }
      });

  /// Persists any pending interval index changes to disk.
  Future<void> flushIndex() => _synchronized(() async {
        if (!_loaded || _bytesSinceFlush == 0) return;
        await _writeIndexLocked();
      });

  Future<void> _writeIndexLocked() async {
    final idxFile = File(indexPath);
    if (!await idxFile.parent.exists()) {
      await idxFile.parent.create(recursive: true);
    }
    final payload = jsonEncode({
      'length': _totalLength,
      if (_contentType != null) 'contentType': _contentType,
      'ranges': _ranges.map((r) => r.toJson()).toList(growable: false),
      'updatedAt': DateTime.now().toIso8601String(),
    });
    final tmp = File('$indexPath.tmp');
    await tmp.writeAsString(payload, flush: true);
    await tmp.rename(indexPath);
    _bytesSinceFlush = 0;
  }

  /// Removes both `.rcache` and `.rcache.idx` files from disk.
  Future<void> delete() => _synchronized(() async {
        _ranges = const [];
        _totalLength = 0;
        _bytesSinceFlush = 0;
        for (final path in [dataPath, indexPath, '$indexPath.tmp']) {
          try {
            final f = File(path);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      });
}

/// Decorates any [RandomAccessByteSource] with persistent interval-based disk
/// caching so repeated playback (even after pausing/exiting mid-video) serves
/// already-fetched byte ranges directly from local storage with zero network I/O.
class CachingRandomAccessByteSource implements RandomAccessByteSource {
  CachingRandomAccessByteSource({
    required this.inner,
    required this.diskCache,
    this.isCacheEnabled,
  });

  final RandomAccessByteSource inner;
  final RangeDiskCache diskCache;
  final bool Function()? isCacheEnabled;

  @override
  String get contentType => inner.contentType;

  bool get _cacheOn => isCacheEnabled?.call() ?? true;

  @override
  Future<int> getLength() async {
    if (_cacheOn) {
      final cachedLen = await diskCache.getTotalLength();
      if (cachedLen > 0) return cachedLen;
    }
    final len = await inner.getLength();
    if (_cacheOn && len > 0) {
      await diskCache.setMetadata(
        totalLength: len,
        contentType: inner.contentType,
      );
    }
    return len;
  }

  @override
  Stream<Uint8List> openRange(int start, int end) async* {
    if (end <= start) return;
    if (!_cacheOn) {
      yield* inner.openRange(start, end);
      return;
    }

    final covered = await diskCache.getCoveredRanges();
    final segments = planByteSegments(start, end, covered);

    try {
      for (final seg in segments) {
        if (seg.isCached) {
          var cursor = seg.start;
          while (cursor < seg.end) {
            final next = math.min(cursor + diskCache.readChunkSize, seg.end);
            final bytes = await diskCache.readSlice(cursor, next);
            if (bytes.isEmpty) {
              // Underlying file was pruned/missing: fall back to upstream.
              await for (final chunk in inner.openRange(cursor, seg.end)) {
                if (chunk.isEmpty) continue;
                yield chunk;
                await diskCache.writeBytes(cursor, chunk);
                cursor += chunk.length;
              }
              break;
            }
            yield bytes;
            cursor += bytes.length;
          }
        } else {
          var cursor = seg.start;
          await for (final chunk in inner.openRange(seg.start, seg.end)) {
            if (chunk.isEmpty) continue;
            yield chunk;
            if (_cacheOn) {
              await diskCache.writeBytes(cursor, chunk);
            }
            cursor += chunk.length;
          }
        }
      }
    } finally {
      unawaited(diskCache.flushIndex());
    }
  }
}
