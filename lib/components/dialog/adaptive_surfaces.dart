import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../app/state/settings_layout_state.dart';
import '../../app/state/settings_style.dart';
import '../layout/base/miuix_settings_layout.dart';

bool get useGlassOverlays =>
    SettingsStyle.enabled &&
    !AppLayoutSettings.tvMode.value &&
    SettingsStyle.options.value.contains(StyleOption.dialogs);

/// Keep the existing modal route in charge of dragging, focus and return values.
class AppSheetSurface extends StatelessWidget {
  const AppSheetSurface({
    super.key,
    required this.child,
    required this.color,
    this.radius = 24,
    this.padding,
    this.constraints,
  });
  final Widget child;
  final Color color;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      constraints: constraints,
      padding: padding,
      child: child,
    );
    if (!useGlassOverlays) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        ),
        child: content,
      );
    }
    return MiuixTheme(
      data: settingsTheme(context),
      child: Builder(
        builder: (context) {
          return miuixGlassBottomSheetSurface()(
            context,
            32,
            MiuixGlassBottomSheetDefaults.scrimColor,
            false,
            Material(
              type: MaterialType.transparency,
              child: SettingsScope(
                options: SettingsStyle.options.value,
                child: MiuixActionTheme(child: content),
              ),
            ),
          );
        },
      ),
    );
  }
}

class AppModalDialog extends Dialog {
  const AppModalDialog({
    super.key,
    super.child,
    super.insetPadding,
    super.shape,
    super.backgroundColor,
    super.clipBehavior,
    super.elevation,
    super.surfaceTintColor,
  });

  @override
  Widget build(BuildContext context) {
    if (!useGlassOverlays) return super.build(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: MiuixTheme(
          data: settingsTheme(context),
          child: Builder(
            builder: (context) => miuixGlassDialogSurface()(
              context,
              28,
              MiuixGlassDialogDefaults.scrimColor,
              1,
              Material(
                type: MaterialType.transparency,
                child: MiuixActionTheme(
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppAlertDialog extends AlertDialog {
  const AppAlertDialog({
    super.key,
    super.icon,
    super.title,
    super.content,
    super.actions,
    super.backgroundColor,
    super.shape,
    super.insetPadding,
    super.actionsAlignment,
    super.contentPadding,
    super.scrollable,
    this.destructive = false,
  });
  final bool destructive;

  Widget _action(BuildContext context, Widget action, bool last) {
    if (action is! ButtonStyleButton || action.child == null) return action;
    final style = action.style;
    final danger =
        (destructive && last) ||
        style?.foregroundColor?.resolve({}) == Colors.red ||
        style?.backgroundColor?.resolve({}) ==
            Theme.of(context).colorScheme.error;
    return MiuixGlassDialogButton(
      key: action.key,
      role: danger
          ? MiuixGlassDialogButtonRole.destructive
          : last
          ? MiuixGlassDialogButtonRole.primary
          : MiuixGlassDialogButtonRole.normal,
      onPressed: action.onPressed,
      child: action.child!,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!useGlassOverlays) return super.build(context);
    final buttons = (actions ?? const <Widget>[])
        .where((item) => item is! SizedBox || item.child != null)
        .toList();
    return AppModalDialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (icon != null) ...[
              Center(child: icon!),
              const SizedBox(height: 10),
            ],
            if (title != null) ...[
              DefaultTextStyle.merge(
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                child: title!,
              ),
              const SizedBox(height: 14),
            ],
            if (content != null)
              DefaultTextStyle.merge(
                style: Theme.of(context).textTheme.bodyLarge,
                child: content!,
              ),
            if (buttons.isNotEmpty) ...[
              const SizedBox(height: 22),
              LayoutBuilder(
                builder: (context, constraints) {
                  final vertical =
                      buttons.length > 2 ||
                      (buttons.length > 1 &&
                          constraints.maxWidth <
                              MediaQuery.textScalerOf(context).scale(244));
                  return Flex(
                    direction: vertical ? Axis.vertical : Axis.horizontal,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: vertical
                        ? CrossAxisAlignment.stretch
                        : CrossAxisAlignment.center,
                    children: [
                      for (final (i, button) in buttons.indexed) ...[
                        if (i != 0) const SizedBox(width: 12, height: 10),
                        if (vertical)
                          _action(context, button, i == buttons.length - 1)
                        else
                          Expanded(
                            child: _action(
                              context,
                              button,
                              i == buttons.length - 1,
                            ),
                          ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AppSheetSafeArea extends StatelessWidget {
  const AppSheetSafeArea({
    super.key,
    required this.child,
    this.scrollable = false,
  });
  final Widget child;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    if (!useGlassOverlays) return SafeArea(child: child);
    return AppSheetSurface(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: scrollable ? SingleChildScrollView(child: child) : child,
      ),
    );
  }
}

class AppOverlaySlider extends StatelessWidget {
  const AppOverlaySlider({
    super.key,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.label,
    required this.onChanged,
    this.onChangeEnd,
  });
  final double min, max, value;
  final int divisions;
  final String label;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    if (!useGlassOverlays) {
      return Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }
    var latest = value;
    return Semantics(
      value: label,
      child: MiuixSlider(
        value: value,
        min: min,
        max: max,
        steps: divisions - 1,
        onValueChanged: (v) {
          latest = v;
          onChanged(v);
        },
        onValueChangeFinished: () => onChangeEnd?.call(latest),
      ),
    );
  }
}

class AppOverlayButton extends StatelessWidget {
  const AppOverlayButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.primary = true,
  });
  final Widget child;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    if (useGlassOverlays) {
      return MiuixGlassDialogButton(
        role: primary
            ? MiuixGlassDialogButtonRole.primary
            : MiuixGlassDialogButtonRole.normal,
        enabled: onPressed != null,
        onPressed: onPressed,
        child: child,
      );
    }
    return primary
        ? FilledButton(onPressed: onPressed, child: child)
        : OutlinedButton(onPressed: onPressed, child: child);
  }
}
