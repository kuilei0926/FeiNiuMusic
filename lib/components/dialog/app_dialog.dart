import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../app/state/settings_layout_state.dart';
import '../layout/base/miuix_settings_layout.dart';
import 'adaptive_surfaces.dart';

class AppDialog extends StatelessWidget {
  final String title;
  final Widget? content;
  final String? contentText;
  final String cancelText;
  final String confirmText;
  final VoidCallback? onCancel;
  final VoidCallback onConfirm;
  final bool isDestructive;
  final bool showCancel;

  const AppDialog({
    super.key,
    required this.title,
    this.content,
    this.contentText,
    this.cancelText = '取消',
    this.confirmText = '确定',
    this.onCancel,
    required this.onConfirm,
    this.isDestructive = false,
    this.showCancel = true,
  }) : assert(
         content != null || contentText != null,
         'Either content or contentText must be provided',
       );

  static bool get useGlass => useGlassOverlays;

  static Future<bool?> showConfirm(
    BuildContext context, {
    required String title,
    required String content,
    String cancelText = '取消',
    String confirmText = '确定',
    bool isDestructive = false,
  }) {
    if (useGlass) {
      return showGeneralDialog<bool>(
        context: context,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => MiuixTheme(
          data: settingsTheme(context),
          child: _GlassConfirmation(
            title: title,
            message: content,
            confirm: confirmText,
            cancel: cancelText,
            destructive: isDestructive,
          ),
        ),
      );
    }
    return showDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        title: title,
        contentText: content,
        cancelText: cancelText,
        confirmText: confirmText,
        isDestructive: isDestructive,
        onConfirm: () {},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (useGlass) {
      return AppAlertDialog(
        title: Text(title),
        content: content ?? Text(contentText!),
        destructive: isDestructive,
        actions: [
          if (showCancel)
            TextButton(onPressed: onCancel ?? () => Navigator.of(context).pop(false), child: Text(cancelText)),
          FilledButton(onPressed: () {
            onConfirm();
            Navigator.of(context).pop(true);
          }, child: Text(confirmText)),
        ],
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor =
        Theme.of(context).dialogTheme.backgroundColor ??
        Theme.of(context).colorScheme.surface;

    return Dialog(
      backgroundColor: backgroundColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: double.infinity),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                if (contentText != null)
                  Text(
                    contentText!,
                    style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.color?.withAlpha(204),
                      height: 1.5,
                    ),
                  )
                else
                  content!,
                const SizedBox(height: 24),
                Row(
                  children: [
                    if (showCancel) ...[
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: TextButton(
                            autofocus: AppLayoutSettings.tvMode.value,
                            style: TextButton.styleFrom(
                              backgroundColor: isDark
                                  ? Colors.white.withAlpha(20)
                                  : Colors.grey.withAlpha(26),
                              foregroundColor: isDark
                                  ? Colors.white70
                                  : Colors.black87,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(22),
                              ),
                              elevation: 0,
                            ),
                            onPressed:
                                onCancel ??
                                () => Navigator.of(context).pop(false),
                            child: Text(
                              cancelText,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          autofocus:
                              AppLayoutSettings.tvMode.value && !showCancel,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDestructive
                                ? Theme.of(context).colorScheme.error
                                : Theme.of(context).primaryColor,
                            foregroundColor: isDestructive
                                ? Theme.of(context).colorScheme.onError
                                : Theme.of(context).colorScheme.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () {
                            onConfirm();
                            Navigator.of(context).pop(true);
                          },
                          child: Text(
                            confirmText,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassConfirmation extends StatefulWidget {
  const _GlassConfirmation({
    required this.title,
    required this.message,
    required this.confirm,
    required this.cancel,
    required this.destructive,
  });
  final String title;
  final String message;
  final String confirm;
  final String cancel;
  final bool destructive;
  @override
  State<_GlassConfirmation> createState() => _GlassConfirmationState();
}

class _GlassConfirmationState extends State<_GlassConfirmation> {
  bool _show = true;
  bool? _result;

  void _close(bool? result) {
    if (!_show) return;
    setState(() {
      _result = result;
      _show = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MiuixGlassDialog(
      show: _show,
      title: widget.title,
      summary: widget.message,
      onDismissRequest: () => _close(null),
      onDismissFinished: () {
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          Navigator.of(context).pop(_result);
        }
      },
      child: Row(
        children: [
          Expanded(
            child: MiuixGlassDialogButton(
              onPressed: () => _close(false),
              child: MiuixText(widget.cancel),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MiuixGlassDialogButton(
              role: widget.destructive
                  ? MiuixGlassDialogButtonRole.destructive
                  : MiuixGlassDialogButtonRole.primary,
              onPressed: () => _close(true),
              child: MiuixText(widget.confirm),
            ),
          ),
        ],
      ),
    );
  }
}
