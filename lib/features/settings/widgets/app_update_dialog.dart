import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_update_downloader.dart';
import '../../../core/config/app_update_service.dart';
import '../../../core/l10n/app_localizations.dart';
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
    message: AppLocalizations.of(context).s.setUpdateCopiedUrlSnack,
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
      final l10n = AppLocalizations.of(dialogCtx);
      return AlertDialog(
        title: Text(l10n.s.setUpdateAvailableTitle(info.tagName)),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.s.setUpdateCurrentVersion(
                    currentVersionDisplay,
                    sizeSuffix,
                  ),
                  style: Theme.of(dialogCtx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text(
                  notes.isNotEmpty ? notes : l10n.s.setUpdateDefaultNotes,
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
            child: Text(l10n.s.setUpdateIgnoreBtn),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(l10n.s.setUpdateLaterBtn),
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
            child: Text(l10n.s.setUpdateNowBtn),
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
      final l10n = AppLocalizations.of(dialogCtx);
      return AlertDialog(
        title: Text(l10n.s.setUpdateCheckFailedTitle),
        content: Text(l10n.s.setUpdateCheckFailedBody(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(l10n.s.commonClose),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              launchUpdateUrlOrCopy(context, kGithubReleasesPageUrl);
            },
            child: Text(l10n.s.setUpdateGithubDlBtn),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              launchUpdateUrlOrCopy(context, kPgyerDownloadPageUrl);
            },
            child: Text(l10n.s.setUpdateMirrorDlBtn),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              onRetry();
            },
            child: Text(l10n.s.commonRetry),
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
          _errorMessage =
              AppLocalizations.of(context).s.setUpdateInstallLaunchFailed;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final progress = _totalBytes > 0
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    final pctText = progress != null
        ? '${(progress * 100).round()}%'
        : l10n.s.setUpdateDownloadingPct;
    final sizeText = _totalBytes > 0
        ? '${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)} MB'
        : '${_formatMb(_receivedBytes)} MB';

    return AlertDialog(
      title: Text(
        switch (_phase) {
          _DownloadPhase.downloading =>
            l10n.s.setUpdateDownloadingTitle(widget.info.tagName),
          _DownloadPhase.needsPermission => l10n.s.setUpdateNeedsPermTitle,
          _DownloadPhase.failed => l10n.s.setUpdateDlFailedTitle,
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
        _DownloadPhase.needsPermission => Text(l10n.s.setUpdateNeedsPermBody),
        _DownloadPhase.failed => Text(
            l10n.s.setUpdateDlFailedBody(
              _errorMessage ?? l10n.s.setUpdateNetworkErrorFallback,
            ),
          ),
      },
      actions: switch (_phase) {
        _DownloadPhase.downloading => [
            TextButton(
              onPressed: () {
                _cancelToken.cancel();
                Navigator.of(context).pop();
              },
              child: Text(l10n.s.commonCancel),
            ),
          ],
        _DownloadPhase.needsPermission => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.s.setUpdateLaterBtn),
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
              child: Text(l10n.s.setUpdateRetryInstallBtn),
            ),
          ],
        _DownloadPhase.failed => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.s.commonClose),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                launchUpdateUrlOrCopy(context, kPgyerDownloadPageUrl);
              },
              child: Text(l10n.s.setUpdateMirrorDlBtn),
            ),
            FilledButton(
              onPressed: _startDownload,
              child: Text(l10n.s.commonRetry),
            ),
          ],
      },
    );
  }
}
