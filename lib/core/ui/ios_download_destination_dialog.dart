import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';

/// Resolves whether an iOS download should be saved to the system Photos app
/// (`true`), to `文件 App · AIxPlayer` (`false`), or `null` if cancelled.
///
/// On non-iOS platforms this immediately returns `true`.
Future<bool?> resolveIosSaveToPhotos(
  BuildContext context,
  WidgetRef ref,
) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
    return true;
  }
  final prefs = ref.read(appPreferencesProvider);
  switch (prefs.iosDownloadSaveLocation) {
    case IosDownloadSaveLocation.photos:
      return true;
    case IosDownloadSaveLocation.files:
      return false;
    case IosDownloadSaveLocation.ask:
      if (!context.mounted) return null;
      final choice = await showDialog<({bool toPhotos, bool remember})>(
        context: context,
        builder: (_) => const _IosDownloadDestinationDialog(),
      );
      if (choice == null) return null;
      if (choice.remember) {
        ref.read(appPreferencesProvider.notifier).setIosDownloadSaveLocation(
              choice.toPhotos
                  ? IosDownloadSaveLocation.photos
                  : IosDownloadSaveLocation.files,
            );
      }
      return choice.toPhotos;
  }
}

/// Formats a user-facing destination label after saving a video.
String formatDownloadDestinationLabel(String savedUri) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    return savedUri.startsWith('phasset://') ? '系统相册' : '文件 App · AIxPlayer';
  }
  return 'Movies/AIxPlayer';
}

/// Formats a user-facing destination label before starting a download.
String formatPendingDownloadTargetLabel(bool saveToPhotos) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    return saveToPhotos ? '系统相册' : '文件 App · AIxPlayer';
  }
  return 'Movies/AIxPlayer';
}

class _IosDownloadDestinationDialog extends StatefulWidget {
  const _IosDownloadDestinationDialog();

  @override
  State<_IosDownloadDestinationDialog> createState() =>
      _IosDownloadDestinationDialogState();
}

class _IosDownloadDestinationDialogState
    extends State<_IosDownloadDestinationDialog> {
  bool _toPhotos = true;
  bool _remember = true;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AlertDialog(
      title: const Text('选择下载保存位置'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DestinationOptionTile(
            icon: Icons.photo_library_outlined,
            title: '系统相册',
            subtitle: '可在系统「照片」中直接查看',
            selected: _toPhotos,
            accent: accent,
            onTap: () => setState(() => _toPhotos = true),
          ),
          const SizedBox(height: 8),
          _DestinationOptionTile(
            icon: Icons.folder_outlined,
            title: '文件 App · AIxPlayer',
            subtitle: '不会自动添加到系统相册',
            selected: !_toPhotos,
            accent: accent,
            onTap: () => setState(() => _toPhotos = false),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _remember,
            onChanged: (v) => setState(() => _remember = v ?? true),
            title: const Text(
              '记住我的选择',
              style: TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            toPhotos: _toPhotos,
            remember: _remember,
          )),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _DestinationOptionTile extends StatelessWidget {
  const _DestinationOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? accent
                : Theme.of(context).dividerColor.withValues(alpha: 0.4),
            width: selected ? 1.5 : 1,
          ),
          color: selected ? accent.withValues(alpha: 0.08) : null,
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? accent : null),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle_rounded, color: accent, size: 20),
          ],
        ),
      ),
    );
  }
}
