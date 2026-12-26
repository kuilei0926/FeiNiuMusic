import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../app/state/settings_state.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/state/settings_style.dart';
import '../layout/base/miuix_settings_layout.dart';
import 'labeled_slider.dart';

Widget? _settingIcon(
  BuildContext context,
  SettingsScope scope,
  Widget? leading,
) {
  if (!scope.has(StyleOption.icons)) return null;
  if (leading is! Icon || leading.icon == null) return leading;
  final colors = MiuixTheme.of(context).colors;
  final palette = [
    colors.primary,
    Colors.deepOrange,
    Colors.teal,
    Colors.indigo,
    Colors.purple,
    Colors.blue,
  ];
  final color = palette[leading.icon!.codePoint % palette.length];
  return Container(
    margin: const EdgeInsets.only(right: 12),
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Icon(leading.icon, size: 20, color: Colors.white),
  );
}

class AppSettingSection extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final bool showDividers;

  /// 行左侧带图标时传 true，分隔线从图标后的文字左缘开始。
  final bool hasLeadingIcons;

  const AppSettingSection({
    super.key,
    this.title,
    required this.children,
    this.margin,
    this.padding,
    this.showDividers = false,
    this.hasLeadingIcons = false,
  });

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    if (scope != null) {
      return Padding(
        padding: margin ?? EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null && scope.has(StyleOption.headings))
              MiuixSmallTitle(
                title!,
                insideMargin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              ),
            MiuixCard(
              insideMargin:
                  padding?.resolve(Directionality.of(context)) ??
                  EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, item) in children.indexed) ...[
                    if (index > 0 && scope.has(StyleOption.dividers))
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: MiuixHorizontalDivider(),
                      ),
                    item,
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }
    final tokens = context.tokens;
    final hairline = context.hairline;
    final dividerIndent = AppSettingTile.textInset(
      hasLeadingIcon: hasLeadingIcons,
    );
    final content = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 && showDividers) {
        content.add(
          Divider(
            height: hairline,
            thickness: hairline,
            indent: dividerIndent,
            color: tokens.separator,
          ),
        );
      }
      content.add(children[i]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppSettingTile.horizontalPadding,
              0,
              0,
              AppSpace.xs,
            ),
            child: Text(
              title!,
              style: AppType.footnote.copyWith(
                fontWeight: FontWeight.w600,
                color: tokens.textSecondary,
              ),
            ),
          ),
        // 不透明底、不加边框和阴影：滚动时不触发模糊重采样，层级只靠底色区分。
        Material(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: margin ?? EdgeInsets.zero,
            child: Padding(
              padding: padding ?? EdgeInsets.zero,
              child: Column(children: content),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class AppSettingTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  const AppSettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
  });

  static const double leadingWidth = 24;
  static const double _titleGap = 16;
  static const double _minHeight = 52;

  static double get horizontalPadding =>
      AppLayoutSettings.tvMode.value ? 24 : AppSpace.lg;

  /// 行内文字的左缘，分组标题与分隔线据此对齐。
  static double textInset({required bool hasLeadingIcon}) =>
      horizontalPadding + (hasLeadingIcon ? leadingWidth + _titleGap : 0);

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    if (scope != null) {
      final icon = _settingIcon(context, scope, leading);
      final end = trailing;
      if (end is Icon && end.icon == Icons.chevron_right_rounded) {
        return MiuixArrowPreference(
          title: title,
          summary: subtitle,
          startAction: icon,
          insideMargin: scope.inset,
          onClick: onTap,
        );
      }
      return MiuixBasicComponent(
        title: title,
        summary: subtitle,
        startAction: icon,
        insideMargin: scope.inset,
        endActions: end == null ? null : [end],
        onClick: onTap,
      );
    }
    final tokens = context.tokens;
    final isTv = AppLayoutSettings.tvMode.value;
    final trailingWidget = trailing;
    // 用透明 Material 包住 ListTile，让它的背景/涟漪画在自己的 Material
    // 上，避免外层分组的 Material 触发 SDK 的
    // "ListTile background color or ink splashes may be invisible" 断言。
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        // TV 端加大设置行高度，方便遥控器聚焦命中。
        minVerticalPadding: isTv ? 16 : null,
        minTileHeight: isTv ? null : _minHeight,
        minLeadingWidth: leadingWidth,
        horizontalTitleGap: _titleGap,
        iconColor: tokens.textSecondary,
        contentPadding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: isTv ? 6 : 0,
        ),
        leading: leading == null
            ? null
            : IconTheme.merge(
                data: const IconThemeData(size: 22),
                child: leading!,
              ),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: trailingWidget == null
            ? null
            : IconTheme.merge(
                data: IconThemeData(color: tokens.textTertiary, size: 20),
                child: trailingWidget,
              ),
        onTap: onTap,
      ),
    );
  }
}

class AppSettingSwitch extends StatelessWidget {
  const AppSettingSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (SettingsScope.of(context) == null) {
      return Switch.adaptive(value: value, onChanged: onChanged);
    }
    return MiuixSwitch(
      value: value,
      onChanged: onChanged,
      enabled: onChanged != null,
    );
  }
}

class AppSettingSwitchTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const AppSettingSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    if (scope != null) {
      return MiuixSwitchPreference(
        title: title,
        summary: subtitle,
        startAction: _settingIcon(context, scope, leading),
        insideMargin: scope.inset,
        value: value,
        enabled: onChanged != null,
        onChanged: onChanged ?? (_) {},
      );
    }
    return AppSettingTile(
      title: title,
      subtitle: subtitle,
      leading: leading,
      trailing: Switch.adaptive(value: value, onChanged: onChanged),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}

class AppSettingCheckboxTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const AppSettingCheckboxTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scope = SettingsScope.of(context);
    if (scope != null) {
      return MiuixCheckboxPreference(
        title: title,
        summary: subtitle,
        startAction: _settingIcon(context, scope, leading),
        insideMargin: scope.inset,
        value: value,
        enabled: onChanged != null,
        onChanged: onChanged,
      );
    }
    return AppSettingTile(
      title: title,
      subtitle: subtitle,
      leading: leading,
      trailing: SizedBox(
        width: 40,
        child: Align(
          alignment: Alignment.center,
          child: Checkbox(
            value: value,
            onChanged: onChanged == null ? null : (v) => onChanged!(v ?? value),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
      ),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}

class AppSettingSlider extends StatelessWidget {
  final String title;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? valueText;
  final String? description;
  final ValueChanged<double> onChanged;

  const AppSettingSlider({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.valueText,
    this.description,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (SettingsScope.of(context) != null && max > min && divisions != 1) {
      return MiuixSliderPreference(
        title: title,
        summary: description,
        value: value.clamp(min, max),
        min: min,
        max: max,
        steps: divisions == null ? 0 : divisions! - 1,
        valueText: valueText,
        onValueChange: onChanged,
      );
    }
    return LabeledSlider(
      title: title,
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      valueText: valueText,
      description: description,
      onChanged: onChanged,
      padding: EdgeInsets.fromLTRB(
        AppSettingTile.horizontalPadding,
        12,
        AppSettingTile.horizontalPadding,
        16,
      ),
    );
  }
}

class AppSettingDropdown<T extends Object> extends StatefulWidget {
  const AppSettingDropdown({
    super.key,
    required this.title,
    this.subtitle,
    required this.items,
    required this.value,
    required this.onChanged,
  });
  final String title;
  final String? subtitle;
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  State<AppSettingDropdown<T>> createState() => _AppSettingDropdownState<T>();
}

class _AppSettingDropdownState<T extends Object>
    extends State<AppSettingDropdown<T>> {
  bool _open = false;

  Future<void> _choose() async {
    if (_open) return;
    _open = true;
    try {
      final anchor = context.findRenderObject() as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()
              as RenderBox;
      final origin = anchor.localToGlobal(Offset.zero, ancestor: overlay);
      final colors = MiuixTheme.maybeOf(context)?.colors;
      final scheme = Theme.of(context).colorScheme;
      // Render on a separate route, outside the page's backdrop capture.
      final choice = await showMenu<T>(
        context: context,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(
            origin.dx + anchor.size.width - 18,
            origin.dy + anchor.size.height - 6,
            1,
            1,
          ),
          Offset.zero & overlay.size,
        ),
        color: colors?.surfaceContainer ?? scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: colors == null
            ? null
            : const MiuixSquircleBorder(cornerRadius: 20),
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(minWidth: 180, maxWidth: 270),
        items: [
          for (final item in widget.items.entries)
            PopupMenuItem<T>(
              value: item.key,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.value,
                      style: TextStyle(
                        color: item.key == widget.value
                            ? colors?.primary ?? scheme.primary
                            : colors?.onSurface ?? scheme.onSurface,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  if (item.key == widget.value)
                    Icon(
                      Icons.check_rounded,
                      color: colors?.primary ?? scheme.primary,
                    ),
                ],
              ),
            ),
        ],
      );
      if (mounted &&
          choice != null &&
          choice != widget.value &&
          widget.items.containsKey(choice)) {
        widget.onChanged(choice);
      }
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => AppSettingTile(
    title: widget.title,
    subtitle: widget.subtitle,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .4,
          ),
          child: Text(
            widget.items[widget.value] ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 4),
        const Icon(Icons.unfold_more_rounded, size: 20),
      ],
    ),
    onTap: _choose,
  );
}
