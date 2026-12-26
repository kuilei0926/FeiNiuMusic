import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart' as mx;

import '../../../app/state/settings_style.dart';
import '../../../components/layout/base/miuix_settings_layout.dart';

import '../../../app/state/settings_layout_state.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../app/tv/tv_layout.dart';
import '../../../components/focus/tv_focusable.dart';
import 'home_panel.dart';

/// 首页快捷入口数据。
class HomeShortcutItem {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const HomeShortcutItem({required this.icon, required this.label, this.onTap});
}

/// 首页快捷入口。
///
/// 手机端是一行描边胶囊（放不下时自动换行）；`grid2x2` 时改为 2×2 四宫格
/// （大屏顶部右侧）。不按入口区分颜色，图标统一用 secondary 色。
class HomeShortcutMenu extends StatelessWidget {
  final List<HomeShortcutItem> items;

  /// 是否用 2×2 四宫格布局（大屏首页顶部右侧）。
  final bool grid2x2;

  const HomeShortcutMenu({
    super.key,
    required this.items,
    this.grid2x2 = false,
  });

  @override
  Widget build(BuildContext context) {
    if (grid2x2) {
      return Column(
        children: [
          for (var r = 0; r < 2; r++) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (var c = 0; c < 2; c++) ...[
                  if (c > 0) const SizedBox(width: 8),
                  Expanded(child: _GridItem(item: items[r * 2 + c])),
                ],
              ],
            ),
          ],
        ],
      );
    }
    final scope = SettingsScope.of(context);
    if (scope != null) {
      final colors = mx.MiuixTheme.of(context).colors;
      return mx.MiuixCard(
        child: Row(
          children: [
            for (final item in items)
              Expanded(
                child: Semantics(
                  button: true,
                  child: InkWell(
                    onTap: item.onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (scope.has(StyleOption.icons)) ...[
                            Icon(item.icon, color: colors.primary, size: 26),
                            const SizedBox(height: 6),
                          ],
                          mx.MiuixText(item.label),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Wrap(
      spacing: AppSpace.xs,
      runSpacing: AppSpace.xs,
      children: [for (final item in items) _ShortcutPill(item: item)],
    );
  }
}

double _scaleOf(BuildContext context) =>
    AppLayoutSettings.tvMode.value ? TvLayout.uiScale(context) : 1.0;

class _ShortcutPill extends StatelessWidget {
  final HomeShortcutItem item;

  const _ShortcutPill({required this.item});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scale = _scaleOf(context);
    // 只描边不填色：首页的颜色留给封面。
    return Material(
      type: MaterialType.transparency,
      shape: StadiumBorder(
        side: BorderSide(color: tokens.textPrimary.withValues(alpha: 0.16)),
      ),
      clipBehavior: Clip.antiAlias,
      child: TvFocusable(
        enabled: AppLayoutSettings.tvMode.value,
        borderRadius: const BorderRadius.all(Radius.circular(99)),
        onActivate: item.onTap,
        child: InkWell(
          onTap: item.onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14 * scale,
              vertical: 10 * scale,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.icon, size: 18 * scale, color: tokens.textSecondary),
                SizedBox(width: 6 * scale),
                Text(
                  item.label,
                  maxLines: 1,
                  style: AppType.subhead.copyWith(
                    fontSize: AppType.subhead.fontSize! * scale,
                    fontWeight: FontWeight.w500,
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GridItem extends StatelessWidget {
  final HomeShortcutItem item;

  const _GridItem({required this.item});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scale = _scaleOf(context);
    final iconSize = 44.0 * scale;
    // 四宫格项是 Material + InkWell：本身可聚焦（Material 自带焦点环 +
    // 主题 focusColor 高亮），聚焦范围即完整卡片。不再包 TvFocusable
    // 缩放/描边，避免聚焦范围只剩图标一小块、右侧空白。
    return HomePanel(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: TvFocusable(
        enabled: AppLayoutSettings.tvMode.value,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onActivate: item.onTap,
        child: InkWell(
          onTap: item.onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 12 * scale),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: iconSize,
                  height: iconSize,
                  decoration: BoxDecoration(
                    color: tokens.surfaceHigh,
                    borderRadius: BorderRadius.circular(AppRadius.md * scale),
                  ),
                  child: Icon(
                    item.icon,
                    size: iconSize * 0.5,
                    color: tokens.textSecondary,
                  ),
                ),
                SizedBox(height: 6 * scale),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12 * scale,
                    fontWeight: FontWeight.w600,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
