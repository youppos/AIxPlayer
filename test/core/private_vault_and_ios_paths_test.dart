import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:aix_player/core/models/media_item.dart';
import 'package:aix_player/core/privacy/private_vault_service_io.dart';
import 'package:aix_player/core/sources/media_source.dart';
import 'package:aix_player/features/library/widgets/folder_browser_view.dart';

void main() {
  group('PrivateVaultService', () {
    test('imports, lists, and deletes isolated files safely without deleting originals by default', () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('aix_vault_test_');
      final sourceDir =
          await Directory('${tempRoot.path}/src').create(recursive: true);
      final vaultRoot =
          await Directory('${tempRoot.path}/support').create(recursive: true);
      final sample = File('${sourceDir.path}/secret_clip.mp4');
      await sample.writeAsBytes([1, 2, 3, 4, 5, 6, 7, 8]);

      final service = PrivateVaultService(overrideRoot: vaultRoot);
      final imported = await service.importFilePaths([sample.path]);
      expect(imported, hasLength(1));
      expect(await sample.exists(), isTrue);

      final listed = await service.listItems();
      expect(listed, hasLength(1));
      expect(listed.first.title, 'secret_clip');
      expect(listed.first.sizeBytes, 8);
      expect(await File(listed.first.vaultPath).exists(), isTrue);

      await service.deleteItem(listed.first.id);
      expect(await service.listItems(), isEmpty);
      expect(await File(listed.first.vaultPath).exists(), isFalse);

      await tempRoot.delete(recursive: true);
    });
  });

  group('resolveLocalFolderAbsolutePath for iOS paths', () {
    test('returns phasset-album:// URI for iOS Photos items instead of Android /storage path', () {
      const folder = FolderNodeEntry(
        name: '相册',
        path: '相册',
        recursiveItems: [
          MediaItem(
            id: 'p1',
            sourceId: kDefaultDeviceMediaSourceId,
            sourceType: MediaSourceType.local,
            relativePath: '相册/demo.mp4',
            title: 'demo',
            uri: 'phasset://ABC-123',
          ),
        ],
        directSubfolderNames: {},
      );

      final resolved = resolveLocalFolderAbsolutePath(folder, const []);
      expect(resolved, 'phasset-album://相册');
    });

    test('returns PrivateMedia root for hidden iOS sandbox folders', () {
      const folder = FolderNodeEntry(
        name: 'AIxPlayer',
        path: 'AIxPlayer',
        recursiveItems: [
          MediaItem(
            id: 's1',
            sourceId: kDefaultDeviceMediaSourceId,
            sourceType: MediaSourceType.local,
            relativePath: 'AIxPlayer/clip.mp4',
            title: 'clip',
            uri:
                '/var/mobile/Containers/Data/Application/UUID1/Library/Application Support/PrivateMedia/f123/clip.mp4',
          ),
        ],
        directSubfolderNames: {},
      );

      final resolved = resolveLocalFolderAbsolutePath(folder, const []);
      expect(
        resolved,
        '/var/mobile/Containers/Data/Application/UUID1/Library/Application Support/PrivateMedia/f123',
      );
    });
  });
}
