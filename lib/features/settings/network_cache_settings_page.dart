import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cache/network_cache_policy.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_themes.dart';
import '../../core/thumbnails/remote_thumbnail_matcher.dart';
import '../../core/ui/quick_snackbar.dart';
import '../library/cache_tasks_page.dart';

/// Sub-page under Settings -> 高级功能 -> 网络缓存设置, managing disk usage,
/// cache trigger strategy, retention duration, and LRU size cap.
class NetworkCacheSettingsPage extends ConsumerStatefulWidget {
  const NetworkCacheSettingsPage({super.key});

  @override
  ConsumerState<NetworkCacheSettingsPage> createState() =>
      _NetworkCacheSettingsPageState();
}

class _NetworkCacheSettingsPageState
    extends ConsumerState<NetworkCacheSettingsPage> {
  int _networkCacheBytes = 0;
  int _networkCacheFiles = 0;
  int _thumbnailCacheBytes = 0;

  @override
  void initState() {
    super.initState();
    _refreshStats();
  }

  Future<void> _refreshStats() async {
    final prefs = ref.read(appPreferencesProvider);
    final stats = await ref.read(networkVideoCacheProvider).getCacheStats(
          maxAge: prefs.networkCacheRetention.maxAge,
        );
    final thumbBytes =
        await ref.read(thumbnailServiceProvider).getCacheSizeBytes();
    if (!mounted) return;
    setState(() {
      _networkCacheBytes = stats.bytes;
      _networkCacheFiles = stats.fileCount;
      _thumbnailCacheBytes = thumbBytes;
    });
  }

  Future<void> _clearThumbnailCache() async {
    await ref.read(thumbnailServiceProvider).clearCache();
    await _refreshStats();
    if (!mounted) return;
    showQuickFeedbackSnackBar(
      ScaffoldMessenger.of(context),
      message: '已清空视频封面缓存',
    );
  }

  Future<void> _clearCache() async {
    await ref.read(networkVideoCacheProvider).clearCache();
    await _refreshStats();
    if (!mounted) return;
    showQuickFeedbackSnackBar(
      ScaffoldMessenger.of(context),
      message: '已清空网络视频缓存',
    );
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _pickStrategy(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: tokens.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairlineSeparator,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '网络视频缓存策略',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final strategy in NetworkCacheStrategy.values)
            ListTile(
              title: Text(strategy.title),
              subtitle: Text(
                strategy.subtitle,
                style: TextStyle(fontSize: 12, color: tokens.mutedText),
              ),
              trailing: prefs.networkCacheStrategy == strategy
                  ? Icon(Icons.check_circle_rounded, color: accent)
                  : null,
              onTap: () {
                notifier.setNetworkCacheStrategy(strategy);
                Navigator.of(sheetCtx).pop();
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Future<void> _pickNetworkThumbnailPolicy(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: tokens.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairlineSeparator,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '网络视频封面抽取策略',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final policy in NetworkThumbnailPolicy.values)
            ListTile(
              title: Text(policy.label),
              subtitle: Text(
                policy.description,
                style: TextStyle(fontSize: 12, color: tokens.mutedText),
              ),
              trailing: prefs.networkThumbnailPolicy == policy
                  ? Icon(Icons.check_circle_rounded, color: accent)
                  : null,
              onTap: () {
                notifier.setNetworkThumbnailPolicy(policy);
                if (policy != NetworkThumbnailPolicy.disabled) {
                  ref.read(thumbnailServiceProvider).clearFailureCache();
                }
                Navigator.of(sheetCtx).pop();
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Future<void> _pickRetention(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: tokens.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairlineSeparator,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '网络缓存保留时间',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final retention in NetworkCacheRetention.values)
            ListTile(
              title: Text(retention.label),
              trailing: prefs.networkCacheRetention == retention
                  ? Icon(Icons.check_circle_rounded, color: accent)
                  : null,
              onTap: () async {
                notifier.setNetworkCacheRetention(retention);
                Navigator.of(sheetCtx).pop();
                await ref
                    .read(networkVideoCacheProvider)
                    .prune(maxAge: retention.maxAge);
                await _refreshStats();
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Future<void> _pickThumbnailCacheMaxSize(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: tokens.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairlineSeparator,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '封面缓存上限',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final size in ThumbnailCacheMaxSize.values)
            ListTile(
              title: Text(size.label),
              trailing: prefs.thumbnailCacheMaxSize == size
                  ? Icon(Icons.check_circle_rounded, color: accent)
                  : null,
              onTap: () {
                notifier.setThumbnailCacheMaxSize(size);
                Navigator.of(sheetCtx).pop();
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Future<void> _editRemoteThumbnailFolders(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _RemoteThumbFolderDialog(
        initialValue: prefs.remoteThumbnailFolderNames,
      ),
    );
    if (updated == null || !mounted) return;
    notifier.setRemoteThumbnailFolderNames(updated);
    ref.read(thumbnailServiceProvider).clearFailureCache();
    showQuickFeedbackSnackBar(
      ScaffoldMessenger.of(context),
      message: '已更新预览图子目录，重新扫描网络库后生效',
    );
  }

  Future<void> _pickMaxSize(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: tokens.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairlineSeparator,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '网络缓存容量上限',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final cap in NetworkCacheMaxSize.values)
            ListTile(
              title: Text(cap.label),
              trailing: prefs.networkCacheMaxSize == cap
                  ? Icon(Icons.check_circle_rounded, color: accent)
                  : null,
              onTap: () async {
                notifier.setNetworkCacheMaxSize(cap);
                Navigator.of(sheetCtx).pop();
                await ref
                    .read(networkVideoCacheProvider)
                    .prune(maxBytes: cap.maxBytes);
                await _refreshStats();
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Future<void> _pickIosSaveLocation(
    AppPreferences prefs,
    AppPreferencesNotifier notifier,
  ) async {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: tokens.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairlineSeparator,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'iOS 下载保存位置',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          for (final loc in IosDownloadSaveLocation.values)
            ListTile(
              title: Text(loc.label),
              subtitle: Text(
                loc.subtitle,
                style: TextStyle(fontSize: 12, color: tokens.mutedText),
              ),
              trailing: prefs.iosDownloadSaveLocation == loc
                  ? Icon(Icons.check_circle_rounded, color: accent)
                  : null,
              onTap: () {
                notifier.setIosDownloadSaveLocation(loc);
                Navigator.of(sheetCtx).pop();
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPreferencesProvider);
    final notifier = ref.read(appPreferencesProvider.notifier);
    final l10n = AppLocalizations.of(context);
    final tokens = AppThemeTokens.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('网络缓存设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Text(
              '存储占用与清理',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.mutedText,
              ),
            ),
          ),
          Material(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_download_outlined,
                        size: 20,
                        color: tokens.mutedText,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '网络视频缓存占用',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '已占用 ${_formatSize(_networkCacheBytes)}（$_networkCacheFiles 个视频）· 上限 ${prefs.networkCacheMaxSize.label}',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          visualDensity: VisualDensity.compact,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: _clearCache,
                        child: Text(
                          l10n.clearCacheButton,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(indent: 48, height: 1),
                ValueListenableBuilder<List<NetworkCacheTaskInfo>>(
                  valueListenable:
                      ref.read(networkVideoCacheProvider).tasksNotifier,
                  builder: (ctx, tasks, _) {
                    final activeCount = tasks.where((t) => t.isActive).length;
                    return ListTile(
                      key: const Key('settings_cache_tasks_entry'),
                      leading: Icon(
                        Icons.downloading_rounded,
                        size: 20,
                        color: tokens.mutedText,
                      ),
                      title: const Text(
                        '缓存任务与进度',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            activeCount > 0 ? '$activeCount 个进行中' : '查看列表',
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.mutedText,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: tokens.mutedText,
                          ),
                        ],
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const CacheTasksPage(),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
            child: Text(
              '自动缓存策略与保留规则',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.mutedText,
              ),
            ),
          ),
          Material(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  key: const Key('settings_network_cache_strategy'),
                  leading: Icon(
                    Icons.tune_rounded,
                    size: 20,
                    color: tokens.mutedText,
                  ),
                  title: const Text(
                    '缓存触发策略',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    prefs.networkCacheStrategy.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: tokens.mutedText),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        prefs.networkCacheStrategy.title,
                        style: TextStyle(fontSize: 13, color: tokens.mutedText),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                  onTap: () => _pickStrategy(prefs, notifier),
                ),
                const Divider(indent: 48),
                ListTile(
                  key: const Key('settings_network_cache_retention'),
                  leading: Icon(
                    Icons.schedule_rounded,
                    size: 20,
                    color: tokens.mutedText,
                  ),
                  title: const Text(
                    '缓存保留时间',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        prefs.networkCacheRetention.label,
                        style: TextStyle(fontSize: 13, color: tokens.mutedText),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                  onTap: () => _pickRetention(prefs, notifier),
                ),
                const Divider(indent: 48),
                ListTile(
                  key: const Key('settings_network_cache_max_size'),
                  leading: Icon(
                    Icons.sd_storage_outlined,
                    size: 20,
                    color: tokens.mutedText,
                  ),
                  title: const Text(
                    '缓存容量上限',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        prefs.networkCacheMaxSize.label,
                        style: TextStyle(fontSize: 13, color: tokens.mutedText),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                  onTap: () => _pickMaxSize(prefs, notifier),
                ),
                const Divider(indent: 48),
                ListTile(
                  key: const Key('settings_network_thumbnail_policy'),
                  leading: Icon(
                    Icons.image_outlined,
                    size: 20,
                    color: tokens.mutedText,
                  ),
                  title: const Text(
                    '网络视频封面抽取',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    prefs.networkThumbnailPolicy.description,
                    style: TextStyle(fontSize: 12, color: tokens.mutedText),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        prefs.networkThumbnailPolicy.label,
                        style: TextStyle(fontSize: 13, color: tokens.mutedText),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                  onTap: () => _pickNetworkThumbnailPolicy(prefs, notifier),
                ),
                const Divider(indent: 48),
                SwitchListTile(
                  key: const Key('settings_prefer_remote_sidecar_thumbnails'),
                  secondary: Icon(
                    Icons.photo_library_outlined,
                    size: 20,
                    color: tokens.mutedText,
                  ),
                  title: const Text(
                    '优先读取 NAS 现成预览图',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    '扫描时自动匹配同目录及预览子目录的同名图片，未命中时按上方策略处理',
                    style: TextStyle(fontSize: 12, color: tokens.mutedText),
                  ),
                  value: prefs.preferRemoteSidecarThumbnails,
                  onChanged: (enabled) {
                    notifier.setPreferRemoteSidecarThumbnails(enabled);
                    ref.read(thumbnailServiceProvider).clearFailureCache();
                  },
                ),
                if (prefs.preferRemoteSidecarThumbnails) ...[
                  const Divider(indent: 48),
                  ListTile(
                    key: const Key('settings_remote_thumbnail_folders'),
                    leading: Icon(
                      Icons.folder_special_outlined,
                      size: 20,
                      color: tokens.mutedText,
                    ),
                    title: const Text(
                      '预览图子目录名',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      prefs.remoteThumbnailFolderNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tokens.mutedText),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: tokens.mutedText,
                    ),
                    onTap: () => _editRemoteThumbnailFolders(prefs, notifier),
                  ),
                ],
                const Divider(indent: 48),
                ListTile(
                  key: const Key('settings_thumbnail_cache_max_size'),
                  leading: Icon(
                    Icons.collections_outlined,
                    size: 20,
                    color: tokens.mutedText,
                  ),
                  title: const Text(
                    '封面缓存上限',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    '当前已占 ${_formatSize(_thumbnailCacheBytes)}',
                    style: TextStyle(fontSize: 12, color: tokens.mutedText),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_thumbnailCacheBytes > 0) ...[
                        TextButton(
                          onPressed: _clearThumbnailCache,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('清理', style: TextStyle(fontSize: 12)),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        prefs.thumbnailCacheMaxSize.label,
                        style: TextStyle(fontSize: 13, color: tokens.mutedText),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                  onTap: () => _pickThumbnailCacheMaxSize(prefs, notifier),
                ),
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) ...[
                  const Divider(indent: 48),
                  ListTile(
                    key: const Key('settings_ios_download_location'),
                    leading: Icon(
                      Icons.save_alt_rounded,
                      size: 20,
                      color: tokens.mutedText,
                    ),
                    title: const Text(
                      'iOS 下载保存位置',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          prefs.iosDownloadSaveLocation.label,
                          style:
                              TextStyle(fontSize: 13, color: tokens.mutedText),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: tokens.mutedText,
                        ),
                      ],
                    ),
                    onTap: () => _pickIosSaveLocation(prefs, notifier),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoteThumbFolderDialog extends StatefulWidget {
  const _RemoteThumbFolderDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_RemoteThumbFolderDialog> createState() =>
      _RemoteThumbFolderDialogState();
}

class _RemoteThumbFolderDialogState extends State<_RemoteThumbFolderDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('预览图子目录名'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '多个目录名用逗号分隔。扫描视频目录时，会优先匹配同目录及这些子目录中的同名 JPG/PNG/WebP 预览图。',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: kDefaultRemoteThumbnailFolders,
            ),
            maxLines: 2,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            _controller.text = kDefaultRemoteThumbnailFolders;
          },
          child: const Text('恢复默认'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
