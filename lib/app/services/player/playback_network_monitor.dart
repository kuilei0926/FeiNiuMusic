import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../state/settings_fn_state.dart';
import '../feiniu/api_client.dart';
import '../feiniu/fn_connection_probe_service.dart';
import '../fn_auto_reconnect_service.dart';

/// 播放出错时判断是不是断网，并等服务器重新可达。
///
/// 播放器自己拉流（不经过 Dio），断网不会让自动重连服务察觉；这里在播放
/// 报加载失败时主动探测一次，断网就交给 [FnAutoReconnectService] 周期重连，
/// 播放器只等连接恢复。
class PlaybackNetworkMonitor {
  PlaybackNetworkMonitor({
    Future<bool?> Function()? probe,
    ValueListenable<bool>? serverConnected,
    void Function()? onConnectionLost,
    this.pollInterval = const Duration(seconds: 1),
  }) : _probe = probe ?? _probeCurrentServer,
       _serverConnected =
           serverConnected ?? AppFnConnectionSettings.serverConnected,
       _onConnectionLost =
           onConnectionLost ??
           (() => FnAutoReconnectService.instance.onConnectionLost(
             reason: '播放中网络断开',
           ));

  final Future<bool?> Function() _probe;
  final ValueListenable<bool> _serverConnected;
  final void Function() _onConnectionLost;
  final Duration pollInterval;

  static Future<bool?> _probeCurrentServer() {
    final api = FeiNiuApiClient.instance;
    if (api.baseUrl.isEmpty) return Future.value(true);
    return FnConnectionProbeService.instance.isAddressReachable(
      api.baseUrl,
      isRelay: api.relayMode,
    );
  }

  /// 服务器当前是否可达。别的探测正在进行时拿不到结果，用连接状态兜底。
  Future<bool> isServerReachable() async {
    try {
      return await _probe() ?? _serverConnected.value;
    } catch (error) {
      if (kDebugMode) debugPrint('[PlaybackNetwork] probe failed: $error');
      return _serverConnected.value;
    }
  }

  /// 标记连接断开、触发自动重连，然后等到连接恢复。
  ///
  /// 恢复返回 true；[isCancelled] 变真（换歌、退出）或超过 [timeout] 返回
  /// false。
  Future<bool> waitUntilReconnected({
    required Duration timeout,
    required bool Function() isCancelled,
  }) async {
    _onConnectionLost();
    final deadline = DateTime.now().add(timeout);
    while (!_serverConnected.value) {
      if (isCancelled() || !DateTime.now().isBefore(deadline)) return false;
      await Future<void>.delayed(pollInterval);
    }
    return !isCancelled();
  }
}
