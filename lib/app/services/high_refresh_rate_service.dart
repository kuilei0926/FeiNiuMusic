import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';

import '../state/settings_state.dart';
import 'debug_log_service.dart';

/// Android 高刷：启动时设置一次，之后每次回到前台重新设置。
///
/// 车机蓝牙、系统媒体控件等可能先拉起媒体服务，此时 main() 在没有 Activity 的
/// 引擎里执行，flutter_displaymode 会抛 `noActivity`。因此失败只记日志、绝不
/// 向外抛，等 Activity 出现（resumed）后再补设。
class HighRefreshRateService with WidgetsBindingObserver {
  HighRefreshRateService._();

  static final HighRefreshRateService instance = HighRefreshRateService._();

  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_apply());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_apply());
  }

  Future<void> _apply() async {
    // 运行中可能切到流畅模式：低端设备不再主动请求高刷。
    if (AppPerformanceSettings.streamlinedMode.value) return;
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (e) {
      DebugLogService.instance.add('[HighRefreshRate] 设置失败: $e');
    }
  }

  @visibleForTesting
  void resetForTest() {
    WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }
}
