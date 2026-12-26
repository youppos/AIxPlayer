import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_update_service.dart';
import '../../../core/ui/quick_snackbar.dart';

/// Opens [url] in the system browser, or copies it to clipboard if the platform
/// cannot launch external browsers directly.
Future<void> launchUpdateUrlOrCopy(BuildContext context, String url) async {
  final opened = await openExternalUpdateUrl(url);
  if (opened || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: url));
  if (!context.mounted) return;
  showQuickFeedbackSnackBar(
    ScaffoldMessenger.of(context),
    message: '已复制下载链接，请在浏览器中打开',
  );
}

/// Dialog shown when a newer release is found.
Future<void> showAppUpdateAvailableDialog({
  required BuildContext context,
  required AppUpdateInfo info,
  required String currentVersionDisplay,
  required VoidCallback onIgnoreVersion,
}) async {
  final notes = info.releaseNotes.trim();
  final sizeSuffix = info.formattedSize.isNotEmpty
      ? ' · ${info.formattedSize}'
      : '';

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return AlertDialog(
        title: Text('发现新版本 ${info.tagName}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前版本：$currentVersionDisplay$sizeSuffix',
                  style: Theme.of(dialogCtx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text(
                  notes.isNotEmpty
                      ? notes
                      : '新版本已发布，直接覆盖安装即可保留现有媒体库、标签与书签数据。',
                  style: Theme.of(dialogCtx).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              onIgnoreVersion();
              Navigator.of(dialogCtx).pop();
            },
            child: const Text('忽略此版本'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              launchUpdateUrlOrCopy(context, info.preferredDownloadUrl);
            },
            child: const Text('立即更新'),
          ),
        ],
      );
    },
  );
}

/// Dialog shown only when a **manual** update check fails or times out.
Future<void> showAppUpdateFailedDialog({
  required BuildContext context,
  required String message,
  required VoidCallback onRetry,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return AlertDialog(
        title: const Text('检查更新失败'),
        content: Text(
          '$message\n\n你可以稍后重试，或直接打开 GitHub Releases 页面下载安装包（也可以在 QQ 群文件获取）。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('关闭'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              launchUpdateUrlOrCopy(context, kGithubReleasesPageUrl);
            },
            child: const Text('浏览器打开下载页'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              onRetry();
            },
            child: const Text('重试'),
          ),
        ],
      );
    },
  );
}
