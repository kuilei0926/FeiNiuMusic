import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../../app/state/settings_style.dart';
import 'app_top_bar.dart';

class SettingsScope extends InheritedWidget {
  const SettingsScope({super.key, required this.options, required super.child});
  final Set<StyleOption> options;
  static SettingsScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsScope>();
  bool has(StyleOption option) => options.contains(option);
  EdgeInsets get inset => EdgeInsets.symmetric(
    horizontal: 16,
    vertical: has(StyleOption.compact) ? 10 : 16,
  );

  @override
  bool updateShouldNotify(SettingsScope oldWidget) =>
      options != oldWidget.options;
}

MiuixThemeData settingsTheme(BuildContext context) {
  final app = Theme.of(context);
  final dark = app.brightness == Brightness.dark;
  var colors = dark ? darkColorScheme() : lightColorScheme();
  colors = colors.copy(background: colors.surface);
  if (SettingsStyle.options.value.contains(StyleOption.accent)) {
    colors = colors.copy(
      primary: app.colorScheme.primary,
      onPrimary: app.colorScheme.onPrimary,
    );
  }
  return dark
      ? MiuixThemeData.dark(colors: colors)
      : MiuixThemeData.light(colors: colors);
}

class MiuixActionTheme extends StatelessWidget {
  const MiuixActionTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = MiuixTheme.of(context).colors;
    final shape = const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    );
    final primary = FilledButton.styleFrom(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      disabledBackgroundColor: colors.disabledPrimaryButton,
      disabledForegroundColor: colors.disabledOnPrimary,
      shape: shape,
      minimumSize: const Size(58, 42),
    );
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(style: primary),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: primary.copyWith(elevation: const WidgetStatePropertyAll(0)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.onSecondaryVariant,
            backgroundColor: colors.secondaryVariant,
            side: BorderSide.none,
            shape: shape,
            minimumSize: const Size(58, 42),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: colors.primary,
            shape: shape,
          ),
        ),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: colors.onSurface,
            shape: shape,
          ),
        ),
      ),
      child: child,
    );
  }
}

class MiuixPageLayout extends StatefulWidget {
  const MiuixPageLayout({
    super.key,
    required this.bar,
    required this.options,
    this.constrained = true,
    required this.child,
  });
  final AppTopBar bar;
  final Set<StyleOption> options;
  final bool constrained;
  final Widget child;

  @override
  State<MiuixPageLayout> createState() => _MiuixPageLayoutState();
}

class _MiuixPageLayoutState extends State<MiuixPageLayout> {
  final _behavior = MiuixExitUntilCollapsedScrollBehavior();
  final _backdrop = MiuixLayerBackdrop();

  @override
  void dispose() {
    _behavior.state.dispose();
    _backdrop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = widget.options.contains(StyleOption.glass);
    final large =
        widget.options.contains(StyleOption.largeTitle) &&
        widget.bar.leading == null &&
        widget.bar.bottom == null &&
        widget.bar.title != '搜索';
    Widget action(Widget item) {
      if (!glass || item is! IconButton) return item;
      return MiuixGlassIconButton(
        key: item.key,
        tooltip: item.tooltip,
        onPressed: item.onPressed,
        child: item.icon,
      );
    }

    final actions = widget.bar.pageActions.map(action).toList();
    final data = settingsTheme(context);
    void back() => Navigator.of(context).maybePop();
    final icon = Icon(
      Icons.arrow_back_rounded,
      color: data.colors.onBackground,
    );
    final nav = widget.bar.leading != null
        ? action(widget.bar.leading!)
        : !widget.bar.showBackButton
        ? null
        : glass
        ? MiuixGlassIconButton(
            onPressed: back,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            child: icon,
          )
        : BackButton(onPressed: back);
    return SettingsScope(
      options: widget.options,
      child: MiuixTheme(
        data: data,
        child: MiuixActionTheme(
          child: Scaffold(
            backgroundColor: data.colors.background,
            resizeToAvoidBottomInset: widget.constrained,
            body: MiuixScaffold(
              containerColor: data.colors.background,
              topBar: !large
                  ? MiuixSmallTopAppBar(
                      title: widget.bar.title!,
                      navigationIcon: nav,
                      actions: actions,
                      bottomContent: widget.bar.bottom,
                    )
                  : glass
                  ? MiuixGlassTopAppBar(
                      title: widget.bar.title!,
                      scrollBehavior: _behavior,
                      navigationIcon: nav,
                      actions: actions,
                      bottomContent: widget.bar.bottom,
                      backdrop: _backdrop,
                      progressiveBlur: true,
                    )
                  : MiuixTopAppBar(
                      title: widget.bar.title!,
                      scrollBehavior: _behavior,
                      navigationIcon: nav,
                      actions: actions,
                      bottomContent: widget.bar.bottom,
                    ),
              content: (padding) {
                Widget body = Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: widget.constrained ? 720 : double.infinity,
                    ),
                    child: widget.child,
                  ),
                );
                if (large) {
                  body = MiuixScrollBehaviorListener(
                    behavior: _behavior,
                    child: body,
                  );
                }
                body = Padding(
                  padding: widget.constrained
                      ? padding.copyWith(bottom: 0)
                      : padding,
                  child: body,
                );
                return glass && large
                    ? MiuixLayerBackdropCapture(
                        backdrop: _backdrop,
                        child: body,
                      )
                    : body;
              },
            ),
          ),
        ),
      ),
    );
  }
}
