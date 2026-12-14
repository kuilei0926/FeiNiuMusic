import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../components/feedback/app_toast.dart';

/// 统一处理外部链接：直接尝试启动浏览器，失败时复制链接并提示。
///
/// 不使用 canLaunchUrl 作为前置判断，避免 Android 11+ 包可见性限制
/// 导致浏览器明明可用却被误判为不可用。
class ExternalUrlService {
  static Future<void> open(BuildContext context, String url) async {
    try {
      final launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    } catch (_) {
      // 启动失败时回退到复制链接。
    }

    if (!context.mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    AppToast.show(context, '无法打开浏览器，地址已复制');
  }
}
