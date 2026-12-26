import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../layout/base/miuix_settings_layout.dart';

class SettingsChoiceSheet<T extends Object> extends StatefulWidget {
  const SettingsChoiceSheet({
    super.key,
    required this.title,
    required this.items,
    this.selected,
    this.summaries,
    this.destructive,
  });
  final String title;
  final Map<T, String> items;
  final T? selected;
  final T? destructive;
  final Map<T, String>? summaries;

  static Future<V?> show<V extends Object>(
    BuildContext context, {
    required String title,
    required Map<V, String> items,
    V? selected,
    V? destructive,
    Map<V, String>? summaries,
  }) => showGeneralDialog<V>(
    context: context,
    transitionDuration: Duration.zero,
    barrierColor: Colors.transparent,
    pageBuilder: (context, _, _) => MiuixTheme(
      data: settingsTheme(context),
      child: MiuixScaffold(
        containerColor: Colors.transparent,
        content: (_) => SettingsChoiceSheet<V>(
          title: title,
          items: items,
          selected: selected,
          destructive: destructive,
          summaries: summaries,
        ),
      ),
    ),
  );

  @override
  State<SettingsChoiceSheet<T>> createState() => _SettingsChoiceSheetState<T>();
}

class _SettingsChoiceSheetState<T extends Object>
    extends State<SettingsChoiceSheet<T>> {
  bool _show = true;
  T? _result;

  void _dismiss([T? value]) {
    if (!_show) return;
    setState(() {
      _result = value;
      _show = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MiuixGlassBottomSheet(
      title: widget.title,
      show: _show,
      onDismissRequest: _dismiss,
      onDismissFinished: () {
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          Navigator.of(context).pop(_result);
        }
      },
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in widget.items.entries)
              MiuixBasicComponent(
                title: item.value,
                summary: widget.summaries?[item.key],
                titleColor: item.key == widget.destructive
                    ? MiuixBasicComponentColors(
                        color: MiuixTheme.of(context).colors.error,
                        disabledColor: MiuixTheme.of(
                          context,
                        ).colors.error.withValues(alpha: .5),
                      )
                    : null,
                endActions: item.key == widget.selected
                    ? [MiuixIcon(vector: MiuixIcons.basic.check)]
                    : null,
                onClick: () => _dismiss(item.key),
              ),
          ],
        ),
      ),
    );
  }
}
