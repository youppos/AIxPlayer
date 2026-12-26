import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_update_downloader.dart';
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
  final canDirectInstall =
      isInAppApkUpdateSupported && (info.apkUrl?.trim().isNotEmpty ?? false);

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
              if (canDirectInstall) {
                showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => _AppUpdateDownloadDialog(info: info),
                );
              } else {
                launchUpdateUrlOrCopy(context, info.preferredDownloadUrl);
              }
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
          '$message\n\n你可以稍后重试，或直接打开国内下载页（蒲公英）/ GitHub Releases 下载安装包，也可以在 QQ 群文件获取。',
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
            child: const Text('GitHub 下载'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              launchUpdateUrlOrCopy(context, kPgyerDownloadPageUrl);
            },
            child: const Text('国内下载页'),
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

enum _DownloadPhase { downloading, needsPermission, failed }

class _AppUpdateDownloadDialog extends StatefulWidget {
  const _AppUpdateDownloadDialog({required this.info});

  final AppUpdateInfo info;

  @override
  State<_AppUpdateDownloadDialog> createState() =>
      _AppUpdateDownloadDialogState();
}

class _AppUpdateDownloadDialogState extends State<_AppUpdateDownloadDialog> {
  final UpdateDownloadCancelToken _cancelToken = UpdateDownloadCancelToken();
  _DownloadPhase _phase = _DownloadPhase.downloading;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedPath;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _startDownload();
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _startDownload() async {
    setState(() {
      _phase = _DownloadPhase.downloading;
      _receivedBytes = 0;
      _totalBytes = widget.info.apkSizeBytes ?? 0;
      _errorMessage = null;
    });

    try {
      final path = await downloadUpdateApk(
        url: widget.info.apkUrl!.trim(),
        tagName: widget.info.tagName,
        cancelToken: _cancelToken,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            if (total > 0) _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      _downloadedPath = path;
      await _launchInstaller(path);
    } catch (err) {
      if (!mounted || _cancelToken.isCancelled) return;
      setState(() {
        _phase = _DownloadPhase.failed;
        _errorMessage = err.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _launchInstaller(String path) async {
    final result = await installDownloadedApk(path);
    if (!mounted) return;
    switch (result) {
      case ApkInstallResult.launched:
        Navigator.of(context).pop();
      case ApkInstallResult.permissionRequired:
        setState(() => _phase = _DownloadPhase.needsPermission);
      case ApkInstallResult.unsupported:
      case ApkInstallResult.failed:
        setState(() {
          _phase = _DownloadPhase.failed;
          _errorMessage = '未能自动拉起系统安装器，请改用浏览器下载安装。';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _totalBytes > 0
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    final pctText = progress != null
        ? '${(progress * 100).round()}%'
        : '下载中…';
    final sizeText = _totalBytes > 0
        ? '${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)} MB'
        : '${_formatMb(_receivedBytes)} MB';

    return AlertDialog(
      title: Text(
        switch (_phase) {
          _DownloadPhase.downloading => '正在下载 ${widget.info.tagName}',
          _DownloadPhase.needsPermission => '需要安装权限',
          _DownloadPhase.failed => '更新下载失败',
        },
      ),
      content: switch (_phase) {
        _DownloadPhase.downloading => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(sizeText, style: Theme.of(context).textTheme.bodySmall),
                  Text(pctText, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
          ),
        _DownloadPhase.needsPermission => const Text(
            '安装包已下载完成。\n\n请在系统设置中开启「允许 AIxPlayer 安装未知应用」，返回后点击「重试安装」即可直接覆盖升级。',
          ),
        _DownloadPhase.failed => Text(
            '${_errorMessage ?? '网络异常'}\n\n你也可以改用浏览器打开下载页。',
          ),
      },
      actions: switch (_phase) {
        _DownloadPhase.downloading => [
            TextButton(
              onPressed: () {
                _cancelToken.cancel();
                Navigator.of(context).pop();
              },
              child: const Text('取消'),
            ),
          ],
        _DownloadPhase.needsPermission => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍后'),
            ),
            FilledButton(
              onPressed: () {
                final path = _downloadedPath;
                if (path != null) {
                  _launchInstaller(path);
                } else {
                  _startDownload();
                }
              },
              child: const Text('重试安装'),
            ),
          ],
        _DownloadPhase.failed => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                launchUpdateUrlOrCopy(context, kPgyerDownloadPageUrl);
              },
              child: const Text('国内下载页'),
            ),
            FilledButton(
              onPressed: _startDownload,
              child: const Text('重试'),
            ),
          ],
      },
    );
  }
}
