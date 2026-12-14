import 'package:flutter/material.dart';

import '../../app/state/settings_state.dart';
import '../../app/theme/app_tokens.dart';
import 'labeled_slider.dart';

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
