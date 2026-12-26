import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

class AppPrimaryButton extends StatelessWidget {
  const AppPrimaryButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.style,
  }) : icon = null;

  const AppPrimaryButton.icon({
    super.key,
    required this.onPressed,
    required this.icon,
    required Widget label,
    this.style,
  }) : child = label;

  final VoidCallback? onPressed;
  final Widget? icon;
  final Widget child;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    if (MiuixTheme.maybeOf(context) == null) {
      return icon == null
          ? FilledButton(onPressed: onPressed, style: style, child: child)
          : FilledButton.icon(
              onPressed: onPressed,
              style: style,
              icon: icon,
              label: child,
            );
    }
    final defaults = MiuixButtonDefaults.buttonColorsPrimary(context);
    final colors = MiuixButtonColors(
      color: style?.backgroundColor?.resolve({}) ?? defaults.color,
      contentColor:
          style?.foregroundColor?.resolve({}) ?? defaults.contentColor,
      disabledColor: defaults.disabledColor,
      disabledContentColor: defaults.disabledContentColor,
    );
    return MiuixButton(
      onPressed: onPressed,
      enabled: onPressed != null,
      colors: colors,
      insideMargin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: IconTheme.merge(
        data: IconThemeData(
          size: 20,
          color: onPressed == null
              ? colors.disabledContentColor
              : colors.contentColor,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon!, const SizedBox(width: 8)],
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}
