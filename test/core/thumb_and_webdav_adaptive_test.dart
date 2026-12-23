import 'dart:convert';

import 'package:aix_player/core/models/media_item.dart';
import 'package:aix_player/core/models/source_config.dart';
import 'package:aix_player/core/sources/remote/webdav_media_source.dart';
import 'package:aix_player/features/library/widgets/poster_placeholder_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'PosterPlaceholderCover strips URL query strings from format badge',
    (tester) async {
      final item = MediaItem(
        id: 'weibo_1',
        sourceId: 'browser',
        sourceType: MediaSourceType.remoteFeed,
        relativePath: 'video.php?foo=0&ORI=0&PS=1',
        title: '微博',
        uri: 'https://example.com/video.php?foo=0&ORI=0&PS=1',
        sizeBytes: 6 * 1024 * 1024,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 100,
              child: PosterPlaceholderCover(item: item),
            ),
          ),
        ),
      );

      expect(find.textContaining('ORI'), findsNothing);
      expect(find.text('VIDEO'), findsOneWidget);
    },
  );

  test(
    'WebDavMediaSource.scanMediaWithProgress scans BFS with retry, skip, and batches',
    () async {
      String propfindXml(List<({String href, bool isDir, int size})> entries) {
        final buf = StringBuffer(
          '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:">',
        );
        for (final e in entries) {
          buf.write('<D:response><D:href>${e.href}</D:href><D:propstat><D:prop>');
          if (e.isDir) {
            buf.write('<D:resourcetype><D:collection/></D:resourcetype>');
          } else {
            buf.write('<D:resourcetype/><D:getcontentlength>${e.size}</D:getcontentlength>');
          }
          buf.write('</D:prop></D:propstat></D:response>');
        }
        buf.write('</D:multistatus>');
        return buf.toString();
      }

      var badDirHits = 0;
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path == '/dav/') {
          return http.Response.bytes(
            utf8.encode(propfindXml([
              (href: '/dav/', isDir: true, size: 0),
              (href: '/dav/a/', isDir: true, size: 0),
              (href: '/dav/bad/', isDir: true, size: 0),
              (href: '/dav/root.mp4', isDir: false, size: 100),
            ])),
            207,
          );
        }
        if (path == '/dav/a/') {
          return http.Response.bytes(
            utf8.encode(propfindXml([
              (href: '/dav/a/', isDir: true, size: 0),
              (href: '/dav/a/clip1.mp4', isDir: false, size: 200),
              (href: '/dav/a/clip2.mkv', isDir: false, size: 300),
            ])),
            207,
          );
        }
        if (path == '/dav/bad/') {
          badDirHits++;
          return http.Response('Service Unavailable', 503);
        }
        return http.Response('Not Found', 404);
      });

      final source = WebDavMediaSource(
        SourceConfig(
          id: 'wd1',
          name: 'Test DAV',
          type: MediaSourceType.webdav,
          rootPath: 'http://192.168.0.10/dav',
        ),
        httpClient: client,
      );

      final progressEvents = <WebDavScanProgress>[];
      final batches = <List<MediaItem>>[];
      final items = await source.scanMediaWithProgress(
        batchSize: 2,
        onProgress: progressEvents.add,
        onBatch: (batch) async => batches.add(batch),
      );

      expect(items.length, 3);
      expect(badDirHits, 2); // Retried once on 503 then skipped
      expect(source.lastScanErrors.length, 1);
      expect(progressEvents, isNotEmpty);
      expect(batches.fold<int>(0, (sum, b) => sum + b.length), 3);
    },
  );
}
