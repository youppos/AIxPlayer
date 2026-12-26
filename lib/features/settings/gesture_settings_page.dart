import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_themes.dart';

/// Sub-page under Settings -> 高级功能 -> 手势设置, allowing independent
/// gesture presets for portrait feed and landscape fullscreen modes.
class GestureSettingsPage extends ConsumerWidget {
  const GestureSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final notifier = ref.read(appPreferencesProvider.notifier);
    final tokens = AppThemeTokens.of(context);
    final accent = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('手势设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          _SectionLabel(label: '竖屏刷片模式', color: tokens.mutedText),
          _PresetCard(
            tokens: tokens,
            accent: accent,
            selected: prefs.portraitGesturePreset,
            onSelect: notifier.setPortraitGesturePreset,
          ),
          const SizedBox(height: 20),
          _SectionLabel(label: '全屏横屏模式', color: tokens.mutedText),
          _PresetCard(
            tokens: tokens,
            accent: accent,
            selected: prefs.landscapeGesturePreset,
            onSelect: notifier.setLandscapeGesturePreset,
          ),
          const SizedBox(height: 20),
          _SectionLabel(
            label: '垂直滑动调节（左 1/4 · 右 1/4）',
            color: tokens.mutedText,
          ),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.hairlineSeparator, width: 0.7),
            ),
            child: Material(
              color: tokens.cardBackground,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile(
                    key: const Key('gesture_left_swipe_brightness_switch'),
                    dense: true,
                    title: const Text(
                      '左边垂直滑动调节亮度',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      '屏幕左侧 1/4 上下滑调节亮度（5%~100%）',
                      style: TextStyle(fontSize: 12, color: tokens.mutedText),
                    ),
                    value: prefs.leftVerticalSwipeBrightness,
                    onChanged: notifier.setLeftVerticalSwipeBrightness,
                  ),
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: tokens.hairlineSeparator,
                  ),
                  SwitchListTile(
                    key: const Key('gesture_right_swipe_volume_switch'),
                    dense: true,
                    title: const Text(
                      '右边垂直滑动调节音量',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      '屏幕右侧 1/4 上下滑调节音量（0%~200%）',
                      style: TextStyle(fontSize: 12, color: tokens.mutedText),
                    ),
                    value: prefs.rightVerticalSwipeVolume,
                    onChanged: notifier.setRightVerticalSwipeVolume,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel(
            label: '长按侧边功能（经典模式 · 左 1/4 / 右 1/4）',
            color: tokens.mutedText,
          ),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.hairlineSeparator, width: 0.7),
            ),
            child: Material(
              color: tokens.cardBackground,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    key: const Key('gesture_left_edge_action_tile'),
                    dense: true,
                    leading: Icon(Icons.west_rounded, size: 18, color: accent),
                    title: const Text(
                      '左侧边缘长按',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      prefs.leftEdgeLongPressAction.label,
                      style: TextStyle(fontSize: 12, color: tokens.mutedText),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => _pickEdgeAction(
                      context,
                      title: '左侧边缘长按功能',
                      current: prefs.leftEdgeLongPressAction,
                      onSelected: notifier.setLeftEdgeLongPressAction,
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: tokens.hairlineSeparator,
                  ),
                  ListTile(
                    key: const Key('gesture_right_edge_action_tile'),
                    dense: true,
                    leading: Icon(Icons.east_rounded, size: 18, color: accent),
                    title: const Text(
                      '右侧边缘长按',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      prefs.rightEdgeLongPressAction.label,
                      style: TextStyle(fontSize: 12, color: tokens.mutedText),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => _pickEdgeAction(
                      context,
                      title: '右侧边缘长按功能',
                      current: prefs.rightEdgeLongPressAction,
                      onSelected: notifier.setRightEdgeLongPressAction,
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: tokens.hairlineSeparator,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _QuickComboChip(
                          label: '两侧多档倍速',
                          selected: prefs.leftEdgeLongPressAction ==
                                  EdgeLongPressAction.variableSpeed &&
                              prefs.rightEdgeLongPressAction ==
                                  EdgeLongPressAction.variableSpeed,
                          onTap: () {
                            notifier.setLeftEdgeLongPressAction(
                              EdgeLongPressAction.variableSpeed,
                            );
                            notifier.setRightEdgeLongPressAction(
                              EdgeLongPressAction.variableSpeed,
                            );
                          },
                        ),
                        _QuickComboChip(
                          label: '两侧固定 2x',
                          selected: prefs.leftEdgeLongPressAction ==
                                  EdgeLongPressAction.fixed2xLock &&
                              prefs.rightEdgeLongPressAction ==
                                  EdgeLongPressAction.fixed2xLock,
                          onTap: () {
                            notifier.setLeftEdgeLongPressAction(
                              EdgeLongPressAction.fixed2xLock,
                            );
                            notifier.setRightEdgeLongPressAction(
                              EdgeLongPressAction.fixed2xLock,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel(label: '长按侧边倍速条样式', color: tokens.mutedText),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.hairlineSeparator, width: 0.7),
            ),
            child: Material(
              color: tokens.cardBackground,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < EdgeSpeedBarStyle.values.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 14,
                        endIndent: 14,
                        color: tokens.hairlineSeparator,
                      ),
                    Builder(
                      builder: (_) {
                        final style = EdgeSpeedBarStyle.values[i];
                        final active = prefs.edgeSpeedBarStyle == style;
                        return ListTile(
                          key: Key('gesture_speed_bar_style_${style.name}'),
                          dense: true,
                          title: Text(
                            style.label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            style.description,
                            style: TextStyle(fontSize: 12, color: tokens.mutedText),
                          ),
                          trailing: Icon(
                            active
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: active ? accent : tokens.mutedText,
                            size: 20,
                          ),
                          onTap: () => notifier.setEdgeSpeedBarStyle(style),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickEdgeAction(
    BuildContext context, {
    required String title,
    required EdgeLongPressAction current,
    required ValueChanged<EdgeLongPressAction> onSelected,
  }) async {
    final accent = Theme.of(context).colorScheme.primary;
    final tokens = AppThemeTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final action in EdgeLongPressAction.values)
                        ListTile(
                          key: Key('edge_action_option_${action.name}'),
                          dense: true,
                          title: Text(
                            action.label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: action == current
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            action.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.mutedText,
                            ),
                          ),
                          trailing: Icon(
                            action == current
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: action == current ? accent : tokens.mutedText,
                            size: 20,
                          ),
                          onTap: () {
                            onSelected(action);
                            Navigator.of(sheetContext).pop();
                          },
                        ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickComboChip extends StatelessWidget {
  const _QuickComboChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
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

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.tokens,
    required this.accent,
    required this.selected,
    required this.onSelect,
  });

  final AppThemeTokens tokens;
  final Color accent;
  final GesturePreset selected;
  final ValueChanged<GesturePreset> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineSeparator, width: 0.7),
      ),
      child: Column(
        children: [
          _PresetOptionRow(
            title: '经典刷片手势',
            subtitle: '单击暂停/播放 · 双击收藏 · 长按打开播放菜单',
            selected: selected == GesturePreset.classicSwipe,
            accent: accent,
            mutedText: tokens.mutedText,
            onTap: () => onSelect(GesturePreset.classicSwipe),
          ),
          Divider(height: 1, indent: 16, color: tokens.hairlineSeparator),
          _PresetOptionRow(
            title: '抖音精选模式',
            subtitle: '单击显隐进度条与标题 · 双击暂停/播放 · 长按倍速播放',
            selected: selected == GesturePreset.douyinSelected,
            accent: accent,
            mutedText: tokens.mutedText,
            onTap: () => onSelect(GesturePreset.douyinSelected),
          ),
        ],
      ),
    );
  }
}

class _PresetOptionRow extends StatelessWidget {
  const _PresetOptionRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.mutedText,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final Color accent;
  final Color mutedText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: mutedText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: accent)
            else
              const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }
}
