import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart' as mx;

import '../../app/state/settings_style.dart';
import '../../components/layout/base/miuix_settings_layout.dart';

import '../../app/state/settings_state.dart';
import '../../app/theme/app_tokens.dart';
import '../focus/tv_focusable.dart';

/// 列表行：歌曲、歌手、排行榜共用。
///
/// 行高 60（TV 72），主标题 body、副标题 footnote + secondary，各占一行；
/// 当前播放行（[isHighlighted]）标题用 accent 色。传入 [onMore] 时右侧显示
/// `···`，多选时隐藏。
class MediaListTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final bool multiSelect;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;
  final EdgeInsetsGeometry? padding;
  final Widget? trailing;

  static const double height = 60;
  static const double tvHeight = 72;

  const MediaListTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.multiSelect,
    required this.isHighlighted,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.padding,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isTv = AppLayoutSettings.tvMode.value;
    final scope = SettingsScope.of(context);
    final compact = scope?.has(StyleOption.compact) ?? false;
    final colors = scope == null ? null : mx.MiuixTheme.of(context).colors;
    final subtitleText = subtitle;

    final leadingWidget = multiSelect
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_circle : Icons.circle_outlined,
                size: 20,
                color: selected ? tokens.accent : tokens.textDisabled,
              ),
              const SizedBox(width: AppSpace.sm),
              leading ?? const SizedBox.shrink(),
            ],
          )
        : leading;

    final more = onMore;
    final trailingWidget =
        trailing ??
        (more != null && !multiSelect ? _MoreButton(onPressed: more) : null);

    return TvContextMenuAction(
      onInvoke: more,
      child: TvFocusable(
        enabled: isTv,
        allowDescendants: true,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onActivate: onTap,
        child: Focus(
          canRequestFocus: false,
          child: Material(
            color: colors == null
                ? Colors.transparent
                : isHighlighted
                ? colors.primary.withValues(alpha: .09)
                : colors.surfaceContainer,
            borderRadius: colors == null ? null : BorderRadius.circular(16),
            clipBehavior: colors == null ? Clip.none : Clip.antiAlias,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              onLongPress: onLongPress,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: isTv
                      ? tvHeight
                      : colors == null
                      ? height
                      : compact
                      ? 56
                      : 68,
                ),
                child: Padding(
                  padding:
                      padding ??
                      const EdgeInsets.symmetric(horizontal: AppSpace.md),
                  child: Row(
                    children: [
                      if (leadingWidget != null) ...[
                        leadingWidget,
                        const SizedBox(width: AppSpace.sm),
                      ],
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.body.copyWith(
                                color: isHighlighted
                                    ? colors?.primary ?? tokens.accent
                                    : colors?.onSurface ?? tokens.textPrimary,
                              ),
                            ),
                            if (subtitleText != null &&
                                subtitleText.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitleText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.footnote.copyWith(
                                  color:
                                      colors?.onSurfaceVariantSummary ??
                                      tokens.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (trailingWidget != null) ...[
                        const SizedBox(width: AppSpace.xs),
                        trailingWidget,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: '更多',
      icon: const Icon(Icons.more_horiz_rounded),
      color: context.tokens.textTertiary,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded),
    );
  }
}
