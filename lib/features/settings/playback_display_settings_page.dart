import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_themes.dart';
import 'favorite_icon_settings_page.dart';
import 'video_fit_settings_page.dart';

/// Sub-page under Settings -> 高级功能 -> 播放与显示设置.
///
/// Aggregates portrait auto clear-screen timeout (custom seconds or never)
/// and auto-resume from last playback position (enabled switch, minimum
/// duration threshold in minutes, and optional toast hint).
class PlaybackDisplaySettingsPage extends ConsumerStatefulWidget {
  const PlaybackDisplaySettingsPage({super.key});

  @override
  ConsumerState<PlaybackDisplaySettingsPage> createState() =>
      _PlaybackDisplaySettingsPageState();
}

class _PlaybackDisplaySettingsPageState
    extends ConsumerState<PlaybackDisplaySettingsPage> {
  late final TextEditingController _clearSecondsCtrl;
  late final TextEditingController _resumeMinMinutesCtrl;
  int _lastPositiveClearSeconds = 3;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(appPreferencesProvider);
    final currentClear = prefs.effectivePortraitAutoClearDuration?.inSeconds;
    if (currentClear != null && currentClear > 0) {
      _lastPositiveClearSeconds = currentClear;
    }
    _clearSecondsCtrl = TextEditingController(
      text: '$_lastPositiveClearSeconds',
    );
    _resumeMinMinutesCtrl = TextEditingController(
      text: '${prefs.autoResumeMinDurationMinutes}',
    );
  }

  @override
  void dispose() {
    _clearSecondsCtrl.dispose();
    _resumeMinMinutesCtrl.dispose();
    super.dispose();
  }

  void _applyClearSeconds(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null) return;
    final clamped = parsed.clamp(1, 600);
    _lastPositiveClearSeconds = clamped;
    ref
        .read(appPreferencesProvider.notifier)
        .setPortraitAutoClearSeconds(clamped);
  }

  void _applyResumeMinMinutes(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null) return;
    ref
        .read(appPreferencesProvider.notifier)
        .setAutoResumeMinDurationMinutes(parsed.clamp(0, 999));
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPreferencesProvider);
    final notifier = ref.read(appPreferencesProvider.notifier);
    final tokens = AppThemeTokens.of(context);
    final isNeverHide = prefs.effectivePortraitAutoClearDuration == null;

    return Scaffold(
      appBar: AppBar(title: const Text('播放与显示设置')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          36 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          _SectionLabel(
            label: '沉浸式全屏观看',
            color: tokens.mutedText,
          ),
          _SettingsCard(
            tokens: tokens,
            children: [
              SwitchListTile(
                key: const Key('playback_immersive_hide_status_bar_switch'),
                title: const Text(
                  '沉浸式全屏观看（隐藏状态栏）',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  '刷片、资源库与浏览器播放视频时自动隐藏顶部状态栏（时间、电量等），从顶部边缘下滑可临时查看',
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                value: prefs.immersivePlaybackHideStatusBar,
                onChanged: notifier.setImmersivePlaybackHideStatusBar,
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(
            label: '竖屏自动清屏（经典刷片模式）',
            color: tokens.mutedText,
          ),
          _SettingsCard(
            tokens: tokens,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(
                  '经典模式下播放视频无操作达到设定时长后自动隐藏浮层与底部栏，轻点屏幕可唤醒。',
                  style: TextStyle(fontSize: 13, color: tokens.mutedText),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const Key('playback_auto_clear_custom'),
                      label: const Text('定时自动隐藏'),
                      selected: !isNeverHide,
                      onSelected: (_) {
                        final parsed = int.tryParse(_clearSecondsCtrl.text.trim());
                        final target = (parsed != null && parsed > 0)
                            ? parsed.clamp(1, 600)
                            : _lastPositiveClearSeconds;
                        _lastPositiveClearSeconds = target;
                        _clearSecondsCtrl.text = '$target';
                        notifier.setPortraitAutoClearSeconds(target);
                      },
                    ),
                    ChoiceChip(
                      key: const Key('playback_auto_clear_never'),
                      label: const Text('永不隐藏'),
                      selected: isNeverHide,
                      onSelected: (_) =>
                          notifier.setPortraitAutoClearSeconds(0),
                    ),
                  ],
                ),
              ),
              if (!isNeverHide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: TextField(
                    key: const Key('playback_auto_clear_seconds_input'),
                    controller: _clearSecondsCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: const InputDecoration(
                      labelText: '自动清屏延时',
                      hintText: '例如：3',
                      suffixText: '秒',
                      helperText: '范围 1 ~ 600 秒（默认 3 秒）',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: _applyClearSeconds,
                  ),
                ),
              Divider(height: 1, indent: 16, color: tokens.hairlineSeparator),
              SwitchListTile(
                key: const Key('playback_auto_hide_bottom_bar_switch'),
                title: const Text(
                  '刷片时隐藏底部导航栏',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  '进入刷片页即隐藏底部 4 个 Tab，切视频不闪动',
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                value: prefs.autoHideFeedBottomBar,
                onChanged: notifier.setAutoHideFeedBottomBar,
              ),
              if (prefs.autoHideFeedBottomBar)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '底栏唤起方式',
                        style: TextStyle(fontSize: 12.5, color: tokens.mutedText),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            key: const Key('bottom_bar_wake_back_only'),
                            label: const Text('仅返回键唤起'),
                            selected: prefs.feedBottomBarWakeMode ==
                                FeedBottomBarWakeMode.backOnly,
                            onSelected: (_) => notifier.setFeedBottomBarWakeMode(
                              FeedBottomBarWakeMode.backOnly,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('bottom_bar_wake_tap_or_back'),
                            label: const Text('轻点屏幕 / 返回键'),
                            selected: prefs.feedBottomBarWakeMode ==
                                FeedBottomBarWakeMode.tapOrBack,
                            onSelected: (_) => notifier.setFeedBottomBarWakeMode(
                              FeedBottomBarWakeMode.tapOrBack,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        prefs.feedBottomBarWakeMode ==
                                FeedBottomBarWakeMode.backOnly
                            ? '轻点暂停/播放不弹出底栏，仅按返回键时显示底部 4 个 Tab。'
                            : '轻点暂停/唤出控件或按返回键时显示底部 4 个 Tab。',
                        style: TextStyle(fontSize: 12, color: tokens.mutedText),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(
            label: '自动续播（记住上次进度）',
            color: tokens.mutedText,
          ),
          _SettingsCard(
            tokens: tokens,
            children: [
              SwitchListTile(
                key: const Key('playback_auto_resume_switch'),
                title: const Text(
                  '开启自动续播',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  '再次打开视频时自动跳到上次播放进度',
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                value: prefs.autoResumeEnabled,
                onChanged: notifier.setAutoResumeEnabled,
              ),
              if (prefs.autoResumeEnabled) ...[
                Divider(height: 1, indent: 16, color: tokens.hairlineSeparator),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: TextField(
                    key: const Key('playback_auto_resume_min_minutes_input'),
                    controller: _resumeMinMinutesCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: const InputDecoration(
                      labelText: '触发续播的最小时长',
                      hintText: '例如：3',
                      suffixText: '分钟',
                      helperText: '填 0 表示不限时长（默认 ≥ 3 分钟，避免短视频误跳）',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: _applyResumeMinMinutes,
                  ),
                ),
                Divider(height: 1, indent: 16, color: tokens.hairlineSeparator),
                SwitchListTile(
                  key: const Key('playback_auto_resume_toast_switch'),
                  title: const Text(
                    '续播时右侧轻提示',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    '跳转后在右下角显示简短的「已为您定位至 XX:XX」提示',
                    style: TextStyle(fontSize: 12, color: tokens.mutedText),
                  ),
                  value: prefs.autoResumeShowToast,
                  onChanged: notifier.setAutoResumeShowToast,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Text(
                    '安全规则：仅在上次已播 ≥ 10 秒，且剩余 ≥ 15 秒（进度 < 95%）时触发续播。',
                    style: TextStyle(fontSize: 12, color: tokens.mutedText),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(
            label: '画面信息提示',
            color: tokens.mutedText,
          ),
          _SettingsCard(
            tokens: tokens,
            children: [
              SwitchListTile(
                key: const Key('playback_resolution_badge_switch'),
                title: const Text(
                  '开播分辨率提示',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  '视频开播或切换时，在顶部显示分辨率（如 1920 x 1080），3 秒后自动消失',
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                value: prefs.showVideoResolutionBadge,
                onChanged: notifier.setShowVideoResolutionBadge,
              ),
              Divider(height: 1, indent: 16, color: tokens.hairlineSeparator),
              SwitchListTile(
                key: const Key('playback_zoom_reset_button_switch'),
                title: const Text(
                  '显示缩放还原按钮',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  '双指放大画面后显示「还原」按钮；关闭后仍可通过双指轻点还原',
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                value: prefs.showZoomResetButton,
                onChanged: notifier.setShowZoomResetButton,
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(
            label: '画面与图标',
            color: tokens.mutedText,
          ),
          _SettingsCard(
            tokens: tokens,
            children: [
              InkWell(
                key: const Key('settings_video_fit_entry'),
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const VideoFitSettingsPage(),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.aspect_ratio_rounded,
                        size: 20,
                        color: tokens.mutedText,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '画面比例与铺满',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '竖屏 ${prefs.portraitVideoFit.label} · 全屏 ${prefs.landscapeVideoFit.label}',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, indent: 48, color: tokens.hairlineSeparator),
              InkWell(
                key: const Key('settings_favorite_icon_entry'),
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const FavoriteIconSettingsPage(),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        prefs.favoriteIconStyle == FavoriteIconStyle.hidden
                            ? Icons.visibility_off_outlined
                            : Icons.favorite_outline_rounded,
                        size: 20,
                        color: tokens.mutedText,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '收藏图标样式',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              prefs.favoriteIconStyle.label,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: tokens.mutedText,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.tokens, required this.children});

  final AppThemeTokens tokens;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: tokens.cardBackground,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}
