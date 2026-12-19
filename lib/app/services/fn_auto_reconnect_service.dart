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

  /// Connectivity 流的首次事件是当前状态快照，不代表网络刚刚恢复。
  bool _hasReceivedInitialConnectivityEvent = false;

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

  void _logReconnectTiming(String message) {
    DebugLogService.instance.add(
      '[ReconnectTiming][${DateTime.now().toIso8601String()}] $message',
    );
  }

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

    // 订阅建立后收到的首次事件是当前网络状态快照，不应触发启动后的重复探测。
    if (!_hasReceivedInitialConnectivityEvent) {
      _hasReceivedInitialConnectivityEvent = true;
      DebugLogService.instance.add(
        '[Network] 已记录首次网络状态快照，不触发自动重连: $results',
      );
      return;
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
    if (AppFnConnectionSettings.serverConnected.value || _reconnectInFlight) {
      return;
    }
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryInterval, _onRetryTick);
  }

  void _onRetryTick() {
    _retryTimer = null;
    DebugLogService.instance.add('[AutoReconnect] 周期重试触发: connected=${AppFnConnectionSettings.serverConnected.value}, inFlight=$_reconnectInFlight');
    if (AppFnConnectionSettings.serverConnected.value) return;

    // 自动重连自己的探测尚未结束时，不再制造 pending 请求。
    // 当前任务结束后会根据最终结果决定是否重新安排周期重试。
    if (_reconnectInFlight) {
      DebugLogService.instance.add('[AutoReconnect] 跳过周期重试：自动重连任务仍在进行');
      return;
    }

    _triggerReconnect(reason: '连接断开自动重试');
    if (!_reconnectInFlight) {
      _scheduleRetryIfDisconnected();
    }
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

    // 自动重连任务已经在处理当前 FNID 时，后续周期重试、API 失败等
    // 重复触发直接合并，不要把它们记入 pending，否则探测结束会立刻再探测。
    if (_reconnectInFlight) {
      if (_reconnectFnId != fnId) {
        _pendingReconnect = true;
        DebugLogService.instance.add('[AutoReconnect] 账号已切换，保留一次待处理重连: fnId=$fnId');
      } else {
        DebugLogService.instance.add('[AutoReconnect] 合并重复重连请求：当前 FNID 已有任务');
      }
      return;
    }

    // 只有外部探测（如启动预热）占用探测器时才暂存一次重连请求。
    if (FnConnectionProbeService.instance.isProbing.value) {
      _pendingReconnect = true;
      DebugLogService.instance.add('[AutoReconnect] 外部探测进行中，暂存一次重连请求');
      if (kDebugMode) {
        debugPrint('[AutoReconnect] Probe in progress, deferring reconnect');
      }
      return;
    }

    if (kDebugMode) {
      debugPrint('[AutoReconnect] Triggering reconnect, reason: $reason');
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
    _logReconnectTiming(
      '重连任务开始: generation=$generation, fnId=$fnId, '
      'cache=${AppFnConnectionSettings.cachedConnection?.url}',
    );
    DebugLogService.instance.add('[AutoReconnect] 重连任务开始: generation=$generation, fnId=$fnId, cache=${AppFnConnectionSettings.cachedConnection?.url}');
    try {
      // 缓存优先：先快探上次成功连接（probeSmart 内部为
      // kFnCachedProbeConnectTimeout，直连 3s / 中继 10s），可达直接复用，
      // 避免每次断连都全量重探所有候选（尤其最慢的中继）。缓存失效自动
      // 回退完整探测。
      final cache = AppFnConnectionSettings.cachedConnection;
      ConnectionProbeResult? appliedResult;
      String? lastUpgradeUrl;
      _logReconnectTiming('调用 probeSmart 开始: generation=$generation, baseUrl=${FeiNiuApiClient.instance.baseUrl}, probing=${FnConnectionProbeService.instance.isProbing.value}');
      final result = await FnConnectionProbeService.instance.probeSmart(
        fnId: fnId,
        cachedUrl: cache?.url,
        cachedIsRelay: cache?.isRelay ?? false,
        cachedIsP2p: AppFnConnectionSettings.lastIsP2p,
        onRouteSelected: (route) async {
          final callbackStartedAt = DateTime.now();
          _logReconnectTiming(
            '线路应用回调进入: generation=$generation, url=${route.serverUrl}',
          );
          if (!_isCurrentReconnect(fnId, generation)) {
            _logReconnectTiming('线路应用回调丢弃过期结果: generation=$generation, url=${route.serverUrl}');
            return;
          }
          // 缓存线路先立即恢复连接；前台探测在这里结束，不等待升级扫描。
          try {
            await _applyProbeResult(
              fnId,
              route,
              shouldApply: () => _isCurrentReconnect(fnId, generation),
            );
            appliedResult = route;
            _logReconnectTiming(
              '线路应用回调完成: generation=$generation, url=${route.serverUrl}, '
              'elapsed=${DateTime.now().difference(callbackStartedAt).inMilliseconds}ms',
            );
          } catch (e) {
            _logReconnectTiming(
              '线路应用回调异常: generation=$generation, url=${route.serverUrl}, '
              'elapsed=${DateTime.now().difference(callbackStartedAt).inMilliseconds}ms, error=$e',
            );
            if (kDebugMode) {
              debugPrint('[AutoReconnect] Failed to apply cached route: $e');
            }
          }
        },
        onUpgradeRouteSelected: (route) async {
          // 后台升级期间若连接已被其他流程切换，丢弃旧扫描结果，
          // 防止迟到的候选覆盖更新后的连接。
          final currentBaseUrl = FeiNiuApiClient.instance.baseUrl;
          if (!_isCurrentReconnect(fnId, generation) ||
              (currentBaseUrl != cache?.url &&
                  currentBaseUrl != lastUpgradeUrl)) {
            DebugLogService.instance.add(
              '[AutoReconnect] 丢弃过期后台升级线路: url=${route.serverUrl}, current=$currentBaseUrl',
            );
            return;
          }
          try {
            await _applyProbeResult(
              fnId,
              route,
              shouldApply: () =>
                  _isCurrentReconnect(fnId, generation) &&
                  (FeiNiuApiClient.instance.baseUrl == currentBaseUrl ||
                      FeiNiuApiClient.instance.baseUrl == route.serverUrl),
            );
            lastUpgradeUrl = route.serverUrl;
            appliedResult = route;
            DebugLogService.instance.add(
              '[AutoReconnect] 后台升级线路已无感切换: url=${route.serverUrl}',
            );
          } catch (e) {
            DebugLogService.instance.add('[AutoReconnect] 后台升级线路应用失败: $e');
          }
        },
      );

      _logReconnectTiming('probeSmart 已返回: generation=$generation, selected=${result.serverUrl}, baseUrl=${FeiNiuApiClient.instance.baseUrl}, probing=${FnConnectionProbeService.instance.isProbing.value}');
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
      if (appliedResult == null) {
        await _applyProbeResult(
          fnId,
          result,
          shouldApply: () => _isCurrentReconnect(fnId, generation),
        );
      }

      // 已登录探测会携带 token 请求 /track/list，探测成功即代表当前线路
      // 已通过真实鉴权 API 校验，无需再等普通 API 请求碰巧成功才停止重试。
      if (_isCurrentReconnect(fnId, generation) &&
          FeiNiuApiClient.instance.token.isNotEmpty) {
        DebugLogService.instance.add(
          '[AutoReconnect] 探测鉴权成功，确认连接恢复: url=${result.serverUrl}',
        );
        _consecutiveFailures = 0;
        _pendingReconnect = false;
        AppFnConnectionSettings.serverConnected.value = true;
        _retryTimer?.cancel();
        _retryTimer = null;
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
      _logReconnectTiming('自动重连 finally 进入: generation=$generation, probing=${FnConnectionProbeService.instance.isProbing.value}, baseUrl=${FeiNiuApiClient.instance.baseUrl}, elapsed=${DateTime.now().difference(startedAt).inMilliseconds}ms');
      DebugLogService.instance.add('[AutoReconnect] 重连任务结束: generation=$generation, elapsed=${DateTime.now().difference(startedAt).inMilliseconds}ms, pending=$_pendingReconnect');
      if (_reconnectGeneration == generation &&
          _reconnectFnId == fnId) {
        _reconnectInFlight = false;
        _reconnectFnId = null;
        if (_pendingReconnect) {
          _pendingReconnect = false;
          _triggerReconnect(reason: '账号切换后补发自动重连');
        } else if (!AppFnConnectionSettings.serverConnected.value) {
          // 仅在当前任务结束后重新安排下一轮，探测执行期间不并行计时。
          _scheduleRetryIfDisconnected();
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
    final applyStartedAt = DateTime.now();
    _logReconnectTiming(
      '应用线路开始: url=${result.serverUrl}, method=${result.probeMethod}',
    );
    DebugLogService.instance.add('[AutoReconnect] 应用探测线路: url=${result.serverUrl}, method=${result.probeMethod}, relay=${result.isRelay}, p2p=${result.isP2p}');
    // 更新连接信息；持久化和内存状态写入前均检查账号是否仍是当前账号。
    final saveStartedAt = DateTime.now();
    _logReconnectTiming('保存线路状态开始: oldUrl=${AppFnConnectionSettings.currentConnectionUrl.value}, oldMethod=${AppFnConnectionSettings.currentConnectionMethod.value}, oldP2p=${AppFnConnectionSettings.lastIsP2p}, newUrl=${result.serverUrl}, newP2p=${result.isP2p}');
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
    _logReconnectTiming(
      '线路信息保存完成: url=${result.serverUrl}, '
      'saveElapsed=${DateTime.now().difference(saveStartedAt).inMilliseconds}ms',
    );
    if (!shouldApply()) return;

    // 如果 baseUrl 变了，更新 API 客户端的 baseUrl
    final currentBase = FeiNiuApiClient.instance.baseUrl;
    if (currentBase != result.serverUrl) {
      _logReconnectTiming('API baseUrl 切换开始: old=$currentBase, new=${result.serverUrl}');
      await FeiNiuApiClient.instance.setBaseUrl(result.serverUrl);
      _logReconnectTiming('API baseUrl 切换完成: current=${FeiNiuApiClient.instance.baseUrl}');
    } else {
      _logReconnectTiming('API baseUrl 无需切换: current=$currentBase');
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
    // API baseUrl 和 relayMode 均切换完成后，通知线路状态 UI。
    _logReconnectTiming('通知前台线路状态刷新: url=${AppFnConnectionSettings.currentConnectionUrl.value}, method=${AppFnConnectionSettings.currentConnectionMethod.value}, p2p=${AppFnConnectionSettings.lastIsP2p}, probing=${FnConnectionProbeService.instance.isProbing.value}');
    AppFnConnectionSettings.notifyConnectionStateChanged();
    // 这里只是完成线路切换，不代表 API 已经连通。等待 API 客户端收到
    // 当前线路的真实响应后，由 _onApiRecovery 确认连接成功。
    // 把探测得到的连接信息回写当前账号，保持账号列表与连接一致
    final syncStartedAt = DateTime.now();
    await AccountStore.instance.syncActiveAccountConnection(
      shouldApply: shouldApply,
    );
    _logReconnectTiming(
      '线路应用全部完成: url=${result.serverUrl}, '
      'syncElapsed=${DateTime.now().difference(syncStartedAt).inMilliseconds}ms, '
      'totalElapsed=${DateTime.now().difference(applyStartedAt).inMilliseconds}ms',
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
    _hasReceivedInitialConnectivityEvent = false;
    _initialized = false;
  }
}
