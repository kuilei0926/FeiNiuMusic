import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/settings_fn_state.dart';
import 'debug_log_service.dart';
import 'feiniu/account_store.dart';
import 'feiniu/api_client.dart';
import 'feiniu/auth_service.dart';
import 'feiniu/fn_connection_probe_service.dart';
import 'feiniu/fn_models.dart';

/// 自动重连探测服务（单例）
///
/// 只在「连接不上」时才探测，不维持后台探测：
/// 1. 网络状态变更（WiFi / 移动数据断开后重连、IP 变更）
/// 2. 连续 API 请求失败（连接超时、连接拒绝、网络错误）
/// 3. 连接断开期间的周期重试（服务器持续不可达时每隔一段时间自动再探测，
///    直到恢复）
/// 4. App 从后台回到前台（网络环境可能已变化，做一次性轻量校验，只有
///    当前连接不可达才触发完整重连）
///
/// 触发后执行全链路 FN 探测，成功后更新连接信息并停止重试。
class FnAutoReconnectService with WidgetsBindingObserver {
  FnAutoReconnectService._();

  static final FnAutoReconnectService instance = FnAutoReconnectService._();

  /// 是否已初始化
  bool _initialized = false;

  /// 网络状态流订阅
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// 连续失败计数器
  int _consecutiveFailures = 0;

  /// 连续失败阈值（达到此值触发重连）
  static const int _failureThreshold = 3;

  /// 重连防抖定时器（网络频繁变化时不重复触发）
  Timer? _debounceTimer;

  /// 重连防抖延迟
  static const Duration _debounceDelay = Duration(seconds: 3);

  /// 断开后周期重试定时器（服务器持续不可达时每隔一段时间自动再探测）
  Timer? _retryTimer;

  /// 断开重试间隔
  static const Duration _retryInterval = Duration(seconds: 5);

  /// 是否有被推迟的重连（触发时探测正好在进行中）。
  ///
  /// 置位后在探测结束（isProbing 变 false）时由监听器补发一次，
  /// 避免「探测进行中 → 重连被跳过」的重连请求被静默吞掉。
  bool _pendingReconnect = false;

  /// 回前台校验是否在途（防止与另一次校验重叠）
  bool _verifyInFlight = false;

  /// 前台 FN Connect 页面正在执行诊断时，暂停后台自动重连。
  bool _foregroundProbeActive = false;

  /// 自动重连整个流程单飞，避免多个触发源重复应用同一个探测结果。
  bool _reconnectInFlight = false;
  String? _reconnectFnId;
  int _reconnectGeneration = 0;

  /// 初始化：监听网络变化 + App 生命周期 + 注入 Dio 拦截器
  void init() {
    if (_initialized) return;
    _initialized = true;

    if (kDebugMode) {
      debugPrint('[AutoReconnect] Initializing...');
    }

    // 0. 注册 App 生命周期监听（后台 → 前台时做一次性校验）
    WidgetsBinding.instance.addObserver(this);

    // 1. 监听网络变化
    DebugLogService.instance.add('[Network] 开始监听网络状态变化');
    _connectivitySub = Connectivity().onConnectivityChanged.listen(
      _onConnectivityChanged,
      onError: (Object error, StackTrace stackTrace) {
        DebugLogService.instance.add('[Network] 网络状态监听异常: $error');
      },
    );

    // 2. 注入 Dio 拦截器监听 API 失败
    FeiNiuApiClient.instance.addReconnectMonitor(_onApiFailure);

    // 3. 注册 API 成功回调（重置断开状态）
    FeiNiuApiClient.instance.addRecoveryMonitor(_onApiRecovery);

    // 4. 探测结束补发被推迟的重连
    FnConnectionProbeService.instance.isProbing.addListener(
      _onProbeStateChanged,
    );

    DebugLogService.instance.add('[AutoReconnect] 自动重连服务初始化完成');
    if (kDebugMode) {
      debugPrint('[AutoReconnect] Initialized');
    }
  }

  /// 探测结束（isProbing 变 false）且存在被推迟的重连时补发一次。
  void _onProbeStateChanged() {
    DebugLogService.instance.add(
      '[AutoReconnect] 探测状态变化: probing=${FnConnectionProbeService.instance.isProbing.value}, pending=$_pendingReconnect, manual=${FnConnectionProbeService.instance.manualProbeInProgress}',
    );
    if (FnConnectionProbeService.instance.manualProbeInProgress) {
      _pendingReconnect = false;
      return;
    }
    if (FnConnectionProbeService.instance.isProbing.value) return;
    if (!_pendingReconnect) return;
    _pendingReconnect = false;
    _triggerReconnect(reason: '补发：上次重连被探测进行中推迟');
  }

  /// App 生命周期回调：从后台回到前台时做一次性轻量校验。
  ///
  /// 后台期间 Dart isolate 被挂起，网络变化事件可能丢失（如内网 → 公网
  /// 切换恰好发生在后台），恢复时用快探（[kFnCachedProbeConnectTimeout]，
  /// 直连 3s / 中继 10s）验证当前连接；只有不可达才触发完整重连，可达时
  /// 不打扰用户。不做周期探测。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_verifyInFlight) return;
    if (FnConnectionProbeService.instance.isProbing.value) return;
    final fnId = AppFnConnectionSettings.lastFnId;
    if (fnId == null || fnId.isEmpty) return;
    final current = FeiNiuApiClient.instance.baseUrl;
    if (current.isEmpty) return;

    _verifyInFlight = true;
    unawaited(() async {
      try {
        final reachable = await FnConnectionProbeService.instance
            .isAddressReachable(
              current,
              isRelay: FeiNiuApiClient.instance.relayMode,
            );
        // 账号已切换 / 已退出登录时，丢弃旧账号的校验结果。
        if (!AuthService.instance.isLoggedIn.value ||
            AppFnConnectionSettings.lastFnId != fnId) {
          return;
        }
        // 被并发占用（null）或可达 → 连接正常，不打扰用户
        if (reachable != false) return;

        if (kDebugMode) {
          debugPrint(
            '[AutoReconnect] Resume verify failed: $current, reconnecting...',
          );
        }
        AppFnConnectionSettings.serverConnected.value = false;
        _triggerReconnect(reason: '回到前台，连接不可达，重新连接');
        _scheduleRetryIfDisconnected();
      } finally {
        _verifyInFlight = false;
      }
    }());
  }

  /// 网络状态变化回调
  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final hasConnection = results.any((r) => r != ConnectivityResult.none);
    DebugLogService.instance.add(
      '[Network] 网络状态变化: $results, hasConnection=$hasConnection',
    );

    if (kDebugMode) {
      debugPrint(
        '[AutoReconnect] Connectivity changed: $results → ${hasConnection ? "connected" : "disconnected"}',
      );
    }

    if (hasConnection) {
      // 网络恢复后再等一会，让网络稳定下来
      _debounceTimer?.cancel();
      DebugLogService.instance.add('[AutoReconnect] 网络恢复，${_debounceDelay.inSeconds}s 后触发重连防抖');
      _debounceTimer = Timer(_debounceDelay, () {
        DebugLogService.instance.add('[AutoReconnect] 网络恢复防抖结束');
        _triggerReconnect(reason: '网络已恢复');
      });
    } else {
      DebugLogService.instance.add('[Network] 网络已断开，重置连续 API 失败计数');
      // 网络断开，重置连续失败计数器
      _consecutiveFailures = 0;
    }
  }

  /// 连接被标记为断开时调用（如启动预热失败），立即触发一次重连，
  /// 失败后保持周期重试直到恢复。
  void onConnectionLost({String reason = '服务器连接失败'}) {
    DebugLogService.instance.add('[AutoReconnect] 连接丢失: $reason');
    AppFnConnectionSettings.serverConnected.value = false;
    _triggerReconnect(reason: reason);
    _scheduleRetryIfDisconnected();
  }

  /// 断开期间周期重试：每 [_retryInterval] 探测一次，直到连接恢复
  void _scheduleRetryIfDisconnected() {
    if (AppFnConnectionSettings.serverConnected.value) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryInterval, _onRetryTick);
  }

  void _onRetryTick() {
    DebugLogService.instance.add('[AutoReconnect] 周期重试触发: connected=${AppFnConnectionSettings.serverConnected.value}');
    if (AppFnConnectionSettings.serverConnected.value) return;
    _triggerReconnect(reason: '连接断开自动重试');
    _scheduleRetryIfDisconnected();
  }

  /// API 请求成功回调：恢复连接状态
  void _onApiRecovery() {
    DebugLogService.instance.add('[AutoReconnect] API 请求恢复成功: baseUrl=${FeiNiuApiClient.instance.baseUrl}');
    _consecutiveFailures = 0;
    _pendingReconnect = false;
    if (!AppFnConnectionSettings.serverConnected.value) {
      AppFnConnectionSettings.serverConnected.value = true;
      if (kDebugMode) {
        debugPrint('[AutoReconnect] API recovered, connection restored');
      }
    }
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  /// API 请求失败回调
  void _onApiFailure(DioException error) {
    // 只关注网络层面的错误（超时、连接拒绝、DNS 等）
    final isNetworkError = switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };

    if (!isNetworkError) return;

    DebugLogService.instance.add('[AutoReconnect] API 网络请求失败: type=${error.type}, uri=${error.requestOptions.uri}, message=${error.message}');
    _consecutiveFailures++;

    if (kDebugMode) {
      debugPrint(
        '[AutoReconnect] API failure #$_consecutiveFailures: ${error.type}',
      );
    }

    if (_consecutiveFailures >= _failureThreshold) {
      _consecutiveFailures = 0;
      AppFnConnectionSettings.serverConnected.value = false;
      _triggerReconnect(reason: '连接连续失败 $_failureThreshold 次');
      _scheduleRetryIfDisconnected();
    }
  }

  /// 前台 FN Connect 页面接管探测：使当前后台重连失效并取消其网络请求。
  void beginForegroundProbe() {
    _foregroundProbeActive = true;
    _pendingReconnect = false;
    _reconnectGeneration++;
    _reconnectInFlight = false;
    _reconnectFnId = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    FnConnectionProbeService.instance.cancel();
  }

  /// 前台探测结束后恢复后台重连调度。
  void endForegroundProbe() {
    _foregroundProbeActive = false;
    if (!AppFnConnectionSettings.serverConnected.value) {
      _scheduleRetryIfDisconnected();
    }
  }

  /// 触发重连
  void _triggerReconnect({required String reason}) {
    DebugLogService.instance.add('[AutoReconnect] 收到重连请求: reason=$reason, probing=${FnConnectionProbeService.instance.isProbing.value}, inFlight=$_reconnectInFlight, pending=$_pendingReconnect, foreground=$_foregroundProbeActive');
    if (_foregroundProbeActive) {
      DebugLogService.instance.add('[AutoReconnect] 忽略重连：前台诊断接管中');
      return;
    }
    // A user-requested diagnostic run is intentionally isolated: API failures
    // or network notifications during it must not launch a second probe after
    // the user has copied the failure logs.
    if (FnConnectionProbeService.instance.manualProbeInProgress) {
      _pendingReconnect = false;
      return;
    }

    // 只有已登录且有上次 FNID 时才自动重连
    if (!AuthService.instance.isLoggedIn.value) return;
    final fnId = AppFnConnectionSettings.lastFnId;
    if (fnId == null || fnId.isEmpty) return;

    // 探测进行中（如启动预热 / 用户手动全量探测 / 另一次重连）时先不打扰，
    // 置位待发标记，探测结束后由监听器补发，避免本次重连请求被静默吞掉。
    if (FnConnectionProbeService.instance.isProbing.value) {
      _pendingReconnect = true;
      DebugLogService.instance.add('[AutoReconnect] 当前已有探测，标记 pendingReconnect=true');
      if (kDebugMode) {
        debugPrint('[AutoReconnect] Probe in progress, deferring reconnect');
      }
      return;
    }

    if (kDebugMode) {
      debugPrint('[AutoReconnect] Triggering reconnect, reason: $reason');
    }

    // 自动重连整个流程单飞。同一 FNID 的重复触发直接合并；
    // 若账号已切换，保留一个待执行标记，旧任务结束后再处理新账号。
    if (_reconnectInFlight) {
      if (_reconnectFnId != fnId) _pendingReconnect = true;
      return;
    }
    final generation = ++_reconnectGeneration;
    DebugLogService.instance.add('[AutoReconnect] 启动自动重连: generation=$generation, fnId=$fnId');
    _reconnectInFlight = true;
    _reconnectFnId = fnId;
    unawaited(_doReconnect(fnId, generation));
  }

  bool _isCurrentReconnect(String fnId, int generation) =>
      generation == _reconnectGeneration &&
      AuthService.instance.isLoggedIn.value &&
      AppFnConnectionSettings.lastFnId == fnId;

  Future<void> _doReconnect(String fnId, int generation) async {
    final startedAt = DateTime.now();
    DebugLogService.instance.add('[AutoReconnect] 重连任务开始: generation=$generation, fnId=$fnId, cache=${AppFnConnectionSettings.cachedConnection?.url}');
    try {
      // 缓存优先：先快探上次成功连接（probeSmart 内部为
      // kFnCachedProbeConnectTimeout，直连 3s / 中继 10s），可达直接复用，
      // 避免每次断连都全量重探所有候选（尤其最慢的中继）。缓存失效自动
      // 回退完整探测。
      final cache = AppFnConnectionSettings.cachedConnection;
      ConnectionProbeResult? appliedResult;
      final result = await FnConnectionProbeService.instance.probeSmart(
        fnId: fnId,
        cachedUrl: cache?.url,
        cachedIsRelay: cache?.isRelay ?? false,
        cachedIsP2p: AppFnConnectionSettings.lastIsP2p,
        onRouteSelected: (route) async {
          if (!_isCurrentReconnect(fnId, generation)) return;
          // 首条可用链路立即接管连接；后续更高优先级链路成功时再次升级。
          try {
            await _applyProbeResult(
              fnId,
              route,
              shouldApply: () => _isCurrentReconnect(fnId, generation),
            );
            appliedResult = route;
          } catch (e) {
            if (kDebugMode) {
              debugPrint('[AutoReconnect] Failed to apply candidate route: $e');
            }
          }
        },
      );

      if (!_isCurrentReconnect(fnId, generation)) {
        DebugLogService.instance.add('[AutoReconnect] 重连结果已过期，丢弃: generation=$generation');
        return;
      }
      DebugLogService.instance.add('[AutoReconnect] 探测完成: generation=$generation, url=${result.serverUrl}, method=${result.probeMethod}, relay=${result.isRelay}, p2p=${result.isP2p}');

      if (kDebugMode) {
        debugPrint(
          '[AutoReconnect] Reconnect selected: ${result.serverUrl} (${result.probeMethod})',
        );
      }

      // 若缓存命中（或回调未触发）则在这里应用；已由回调应用的最终链路不重复写入。
      if (appliedResult?.serverUrl != result.serverUrl ||
          appliedResult?.isRelay != result.isRelay ||
          appliedResult?.isP2p != result.isP2p) {
        await _applyProbeResult(
          fnId,
          result,
          shouldApply: () => _isCurrentReconnect(fnId, generation),
        );
      }
    } catch (e) {
      DebugLogService.instance.add('[AutoReconnect] 重连任务异常: generation=$generation, error=$e');
      if (_isCurrentReconnect(fnId, generation)) {
        if (kDebugMode) {
          debugPrint('[AutoReconnect] Reconnect failed: $e');
        }
        _scheduleRetryIfDisconnected();
      }
    } finally {
      DebugLogService.instance.add('[AutoReconnect] 重连任务结束: generation=$generation, elapsed=${DateTime.now().difference(startedAt).inMilliseconds}ms, pending=$_pendingReconnect');
      if (_reconnectGeneration == generation &&
          _reconnectFnId == fnId) {
        _reconnectInFlight = false;
        _reconnectFnId = null;
        if (_pendingReconnect) {
          _pendingReconnect = false;
          _triggerReconnect(reason: '账号切换后补发自动重连');
        }
      }
    }
  }

  /// 应用探测结果：更新连接信息、API 客户端 baseUrl / relay 模式，并恢复连接状态。
  Future<void> _applyProbeResult(
    String fnId,
    ConnectionProbeResult result, {
    required bool Function() shouldApply,
  }) async {
    if (!shouldApply()) return;
    DebugLogService.instance.add('[AutoReconnect] 应用探测线路: url=${result.serverUrl}, method=${result.probeMethod}, relay=${result.isRelay}, p2p=${result.isP2p}');
    // 更新连接信息；持久化和内存状态写入前均检查账号是否仍是当前账号。
    await AppFnConnectionSettings.saveProbeResult(
      fnId: fnId,
      url: result.serverUrl,
      method: result.probeMethod,
      isRelay: result.isRelay,
      isP2p: result.isP2p,
      fallbackUrl: result.fallbackUrl,
      fallbackIsRelay: result.fallbackIsRelay,
      shouldApply: shouldApply,
    );
    if (!shouldApply()) return;

    // 如果 baseUrl 变了，更新 API 客户端的 baseUrl
    final currentBase = FeiNiuApiClient.instance.baseUrl;
    if (currentBase != result.serverUrl) {
      await FeiNiuApiClient.instance.setBaseUrl(result.serverUrl);
    }
    if (!shouldApply()) return;

    // 如果是中继模式，确保 relayMode 开启
    if (result.isRelay) {
      FeiNiuApiClient.instance.setRelayMode(true);
      final prefs = await SharedPreferences.getInstance();
      if (!shouldApply()) return;
      await prefs.setBool(
        'feiniu_relay_mode',
        result.isP2p ? result.fallbackIsRelay : true,
      );
    } else {
      FeiNiuApiClient.instance.setRelayMode(false);
      final prefs = await SharedPreferences.getInstance();
      if (!shouldApply()) return;
      await prefs.setBool(
        'feiniu_relay_mode',
        result.isP2p ? result.fallbackIsRelay : false,
      );
    }

    if (!shouldApply()) return;
    // 这里只是完成线路切换，不代表 API 已经连通。等待 API 客户端收到
    // 当前线路的真实响应后，由 _onApiRecovery 确认连接成功。
    // 把探测得到的连接信息回写当前账号，保持账号列表与连接一致
    await AccountStore.instance.syncActiveAccountConnection(
      shouldApply: shouldApply,
    );
  }

  /// 释放资源
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FnConnectionProbeService.instance.isProbing.removeListener(
      _onProbeStateChanged,
    );
    _connectivitySub?.cancel();
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    _reconnectGeneration++;
    _reconnectInFlight = false;
    _reconnectFnId = null;
    _pendingReconnect = false;
    _initialized = false;
  }
}
