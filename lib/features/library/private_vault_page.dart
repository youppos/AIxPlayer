import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/media_item.dart';
import '../../core/privacy/privacy_guard.dart';
import '../../core/privacy/private_vault_service.dart';
import '../../core/providers/app_providers.dart';
import '../../core/sources/media_source.dart';
import '../../core/sources/source_factory.dart';
import '../../core/theme/app_themes.dart';
import '../../core/thumbnails/local_thumbnail_image.dart';
import '../../core/ui/ios_download_destination_dialog.dart';
import '../../core/ui/quick_snackbar.dart';
import '../feed/feed_controller.dart';
import '../feed/standalone_player_page.dart';

final privateVaultServiceProvider = Provider<PrivateVaultService>(
  (_) => const PrivateVaultService(),
);

/// Isolated private media vault & hidden-album manager gated by Face ID / PIN.
class PrivateVaultPage extends ConsumerStatefulWidget {
  const PrivateVaultPage({super.key});

  @override
  ConsumerState<PrivateVaultPage> createState() => _PrivateVaultPageState();
}

class _PrivateVaultPageState extends ConsumerState<PrivateVaultPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _pinCtrl = TextEditingController();

  bool _unlocked = false;
  bool _authenticating = true;
  bool _hasPin = false;
  bool _canBiometric = false;
  String? _authError;

  bool _loading = false;
  List<PrivateVaultItem> _vaultItems = const [];
  List<MediaItem> _iosHiddenPhotoItems = const [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    unawaited(_authenticate());
  }

  @override
  void dispose() {
    _tabController.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _authenticate() async {
    setState(() {
      _authenticating = true;
      _authError = null;
    });
    final vault = ref.read(credentialVaultProvider);
    final guard = PrivacyGuard();
    final hasPin = await vault.hasPin();
    final canBiometric = await guard.canCheckBiometrics();
    if (!mounted) return;
    setState(() {
      _hasPin = hasPin;
      _canBiometric = canBiometric;
    });

    if (canBiometric) {
      final ok = await guard.authenticateBiometric(
        reason: '验证身份以进入私密保险箱',
      );
      if (!mounted) return;
      if (ok) {
        setState(() {
          _unlocked = true;
          _authenticating = false;
        });
        unawaited(_loadData());
        return;
      }
    }

    if (!canBiometric && !hasPin) {
      setState(() {
        _unlocked = true;
        _authenticating = false;
      });
      unawaited(_loadData());
      return;
    }

    setState(() {
      _authenticating = false;
      if (canBiometric) {
        _authError = hasPin ? '生物识别未通过，请输入应用锁 PIN 码' : '请通过 Face ID / Touch ID 验证后进入';
      }
    });
  }

  Future<void> _verifyPin() async {
    final pin = _pinCtrl.text.trim();
    if (pin.isEmpty) return;
    final ok = await ref.read(credentialVaultProvider).verifyPin(pin);
    if (!mounted) return;
    if (ok) {
      _pinCtrl.clear();
      setState(() {
        _unlocked = true;
        _authError = null;
      });
      unawaited(_loadData());
    } else {
      setState(() => _authError = 'PIN 码错误，请重试');
    }
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final items = await ref.read(privateVaultServiceProvider).listItems();
    var hiddenPhotos = const <MediaItem>[];
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      hiddenPhotos = await ref
          .read(folderVisibilityServiceProvider)
          .queryIosHiddenPhotoVideos(sourceId: kDefaultDeviceMediaSourceId);
    }
    if (!mounted) return;
    setState(() {
      _vaultItems = items;
      _iosHiddenPhotoItems = hiddenPhotos;
      _loading = false;
    });
  }

  Future<void> _importVideos() async {
    final messenger = ScaffoldMessenger.of(context);
    final added =
        await ref.read(privateVaultServiceProvider).importPickedVideos();
    if (!mounted) return;
    if (added.isNotEmpty) {
      showQuickFeedbackSnackBar(
        messenger,
        message: '已导入 ${added.length} 个视频到私密保险箱',
      );
      await _loadData();
    }
  }

  Future<void> _exportItem(
    PrivateVaultItem item, {
    required bool toPhotos,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await ref
          .read(privateVaultServiceProvider)
          .exportItem(item, toPhotos: toPhotos);
      if (!mounted) return;
      showQuickFeedbackSnackBar(
        messenger,
        message: '已导出到 ${formatDownloadDestinationLabel(res.uri)}',
      );
    } catch (e) {
      if (!mounted) return;
      showQuickFeedbackSnackBar(messenger, message: '导出失败：$e');
    }
  }

  Future<void> _deleteItem(PrivateVaultItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从私密保险箱删除？'),
        content: Text('将永久删除「${item.title}」的保险箱副本，无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(privateVaultServiceProvider).deleteItem(item.id);
    if (!mounted) return;
    showQuickFeedbackSnackBar(
      ScaffoldMessenger.of(context),
      message: '已删除「${item.title}」',
    );
    await _loadData();
  }

  Future<void> _restoreSystemHiddenAsset(MediaItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    final res = await ref
        .read(folderVisibilityServiceProvider)
        .setIosPhotoAssetsHidden(uris: [item.uri], hidden: false);
    if (!mounted) return;
    showQuickFeedbackSnackBar(messenger, message: res.message);
    if (res.ok) {
      await ref
          .read(feedControllerProvider.notifier)
          .scanDefaultLocalMedia(force: true);
      await _loadData();
    }
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '未知大小';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final prefs = ref.watch(appPreferencesProvider);

    if (!_unlocked) {
      return Scaffold(
        appBar: AppBar(title: const Text('私密保险箱')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.shield_outlined, size: 56, color: accent),
                  const SizedBox(height: 16),
                  const Text(
                    '需要身份验证',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _authError ?? '请通过面容 ID / 指纹或 PIN 码解锁私密保险箱',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: tokens.mutedText),
                  ),
                  const SizedBox(height: 20),
                  if (_hasPin) ...[
                    TextField(
                      controller: _pinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '输入应用锁 PIN 码',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _verifyPin(),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _verifyPin,
                        child: const Text('解锁'),
                      ),
                    ),
                  ],
                  if (_canBiometric && !_authenticating) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _authenticate,
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: const Text('重新触发面容 / 生物识别'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('私密保险箱'),
        actions: [
          IconButton(
            tooltip: '导入视频到私密保险箱',
            onPressed: _importVideos,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: '私密视频 (${_vaultItems.length})'),
            Tab(
              text:
                  '隐藏管理 (${prefs.appHiddenFolderKeys.length + _iosHiddenPhotoItems.length})',
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildVaultTab(tokens),
                _buildHiddenManagerTab(tokens, prefs),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importVideos,
        icon: const Icon(Icons.add_to_photos_outlined),
        label: const Text('导入私密视频'),
      ),
    );
  }

  Widget _buildVaultTab(AppThemeTokens tokens) {
    if (_vaultItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 52, color: tokens.mutedText),
              const SizedBox(height: 12),
              const Text(
                '私密保险箱暂无视频',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                '导入的视频保存在应用独立私有目录，不会出现在系统相册和「文件」App 中',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: tokens.mutedText),
              ),
            ],
          ),
        ),
      );
    }

    final mediaItems =
        _vaultItems.map((e) => e.toMediaItem()).toList(growable: false);

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: _vaultItems.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = _vaultItems[index];
        final media = mediaItems[index];
        return Card(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            leading: SizedBox(
              width: 72,
              height: 52,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: _VaultThumbnail(item: media),
              ),
            ),
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${_formatSize(item.sizeBytes)} · ${item.fileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: tokens.mutedText),
            ),
            onTap: () {
              unawaited(
                StandaloneVideoPlayerPage.open(
                  context,
                  items: mediaItems,
                  initialIndex: index,
                  title: '私密保险箱',
                ),
              );
            },
            trailing: PopupMenuButton<String>(
              onSelected: (action) {
                switch (action) {
                  case 'export_photos':
                    _exportItem(item, toPhotos: true);
                    break;
                  case 'export_files':
                    _exportItem(item, toPhotos: false);
                    break;
                  case 'delete':
                    _deleteItem(item);
                    break;
                }
              },
              itemBuilder: (_) => [
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
                  const PopupMenuItem(
                    value: 'export_photos',
                    child: Text('导出到系统相册'),
                  ),
                const PopupMenuItem(
                  value: 'export_files',
                  child: Text('导出到公开文件夹'),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('永久删除'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHiddenManagerTab(AppThemeTokens tokens, AppPreferences prefs) {
    final appHidden = prefs.appHiddenFolderKeys;
    if (appHidden.isEmpty && _iosHiddenPhotoItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '暂无应用内隐藏分组或系统「已隐藏」视频',
            style: TextStyle(fontSize: 14, color: tokens.mutedText),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        if (appHidden.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '仅在 AIxPlayer 内隐藏的分组',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.mutedText,
              ),
            ),
          ),
          for (final key in appHidden)
            Card(
              child: ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: Text(key.replaceFirst('phasset-album://', '')),
                subtitle: const Text('不影响系统相册，点击右侧恢复在资源库显示'),
                trailing: TextButton(
                  onPressed: () {
                    ref
                        .read(appPreferencesProvider.notifier)
                        .setAppHiddenFolderKey(key, hidden: false);
                    showQuickFeedbackSnackBar(
                      ScaffoldMessenger.of(context),
                      message: '已恢复在资源库显示',
                    );
                  },
                  child: const Text('恢复显示'),
                ),
              ),
            ),
          const SizedBox(height: 16),
        ],
        if (_iosHiddenPhotoItems.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'iOS 系统「已隐藏」相簿视频',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.mutedText,
              ),
            ),
          ),
          for (var i = 0; i < _iosHiddenPhotoItems.length; i++)
            Card(
              child: ListTile(
                leading: SizedBox(
                  width: 64,
                  height: 46,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: _VaultThumbnail(item: _iosHiddenPhotoItems[i]),
                  ),
                ),
                title: Text(
                  _iosHiddenPhotoItems[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _formatSize(_iosHiddenPhotoItems[i].sizeBytes),
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                onTap: () {
                  unawaited(
                    StandaloneVideoPlayerPage.open(
                      context,
                      items: _iosHiddenPhotoItems,
                      initialIndex: i,
                      title: '系统已隐藏相簿',
                    ),
                  );
                },
                trailing: TextButton(
                  onPressed: () =>
                      _restoreSystemHiddenAsset(_iosHiddenPhotoItems[i]),
                  child: const Text('取消隐藏'),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _VaultThumbnail extends ConsumerStatefulWidget {
  const _VaultThumbnail({required this.item});

  final MediaItem item;

  @override
  ConsumerState<_VaultThumbnail> createState() => _VaultThumbnailState();
}

class _VaultThumbnailState extends ConsumerState<_VaultThumbnail> {
  String? _thumbPath;

  @override
  void initState() {
    super.initState();
    unawaited(_loadThumb());
  }

  @override
  void didUpdateWidget(covariant _VaultThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _thumbPath = null;
      unawaited(_loadThumb());
    }
  }

  Future<void> _loadThumb() async {
    final svc = ref.read(thumbnailServiceProvider);
    final cached = await svc.getCachedPath(widget.item.id);
    if (cached != null) {
      if (mounted) setState(() => _thumbPath = cached);
      return;
    }
    final generated = await svc.requestThumbnail(
      widget.item,
      (_) => resolveStandaloneLocalUri(widget.item.uri),
    );
    if (generated != null && mounted) {
      setState(() => _thumbPath = generated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    if (_thumbPath != null) {
      return buildLocalThumbnailImage(_thumbPath!);
    }
    return Container(
      color: tokens.cardBackground,
      alignment: Alignment.center,
      child: Icon(Icons.movie_outlined, color: tokens.mutedText, size: 22),
    );
  }
}
