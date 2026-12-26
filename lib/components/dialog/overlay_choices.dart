import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import 'adaptive_surfaces.dart';

class OverlaySwitch extends StatelessWidget {
  const OverlaySwitch({
    super.key,
    required this.title,
    this.subtitle,
    this.secondary,
    required this.value,
    required this.onChanged,
    this.dense,
    this.contentPadding,
  });
  final Text title;
  final Text? subtitle;
  final Widget? secondary;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool? dense;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    if (useGlassOverlays) {
      return MiuixSwitchPreference(
        title: title.data!,
        summary: subtitle?.data,
        startAction: secondary,
        value: value,
        onChanged: onChanged,
      );
    }
    return SwitchListTile(
      title: title,
      subtitle: subtitle,
      secondary: secondary,
      value: value,
      onChanged: onChanged,
      dense: dense,
      contentPadding: contentPadding,
    );
  }
}

Future<TimeOfDay?> showScheduleTimePicker(
  BuildContext context,
  TimeOfDay initialTime,
) {
  if (!useGlassOverlays) {
    return showTimePicker(context: context, initialTime: initialTime);
  }
  var hour = initialTime.hour;
  var minute = initialTime.minute;
  String digits(int value) => value.toString().padLeft(2, '0');
  return showDialog<TimeOfDay>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AppAlertDialog(
        title: const Text('选择时间'),
        content: Row(
          children: [
            Expanded(
              child: MiuixNumberPicker(
                value: hour,
                max: 23,
                label: digits,
                wrapAround: true,
                onValueChanged: (v) => refresh(() => hour = v),
              ),
            ),
            const Text('：'),
            Expanded(
              child: MiuixNumberPicker(
                value: minute,
                max: 59,
                label: digits,
                wrapAround: true,
                onValueChanged: (v) => refresh(() => minute = v),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, TimeOfDay(hour: hour, minute: minute)),
            child: const Text('确定'),
          ),
        ],
      ),
    ),
  );
}
