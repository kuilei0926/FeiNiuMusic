import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../debug_log_service.dart';

import '../../state/settings_fn_state.dart';
import '../p2p/p2p_connect_service.dart';
import 'api_client.dart';
import 'fn_models.dart';

/// 从探测响应中识别「HTTP 被服务器强制跳转 HTTPS」的 3xx 重定向（如 nginx
/// `return 302 https://$host:<httpsPort>$request_uri`）。是则返回跳转目标的
/// HTTPS URL（相对 [Response.requestOptions.uri] 解析，兼容相对/协议相对
/// Location），否则返回 null。
///
/// 该场景下 HTTP 端口「TCP 可达但不可用」：dart:io HttpClient 自动跟随跨
/// 协议/跨端口重定向时会丢弃 `Cookie`（SDK `shouldCopyHeaderOnRedirect` 仅
/// 同 scheme + 同 port 才复制），封面/音频资源请求将不带 `music-token` 被
/// 服务端拒绝。因此探测应把 HTTP 候选判为不可用，让 HTTPS 候选胜出。
String? fnHttpToHttpsRedirectTarget(Response response) {
  final status = response.statusCode ?? 0;
  if (status < 300 || status >= 400) return null;
  final location = response.headers.value('location');
  if (location == null || location.isEmpty) return null;
  final uri = response.requestOptions.uri.resolve(location);
  return uri.isScheme('https') ? uri.toString() : null;
}

/// 探测响应是否为「HTTP 强制跳转 HTTPS」的重定向（见
/// [fnHttpToHttpsRedirectTarget]）。
bool fnRedirectsToHttps(Response response) =>
    fnHttpToHttpsRedirectTarget(response) != null;

/// 从「HTTP 强制跳转 HTTPS」的跳转目标中提取服务器基址（`scheme://host:port`）。
///
/// 探测 URL 是 `<服务器地址> + probePath`，nginx 的 302 Location 会原样携带该
/// 路径（如 `https://host:port/music/api/v1/track/list`）。剥掉 probePath
/// （含其上的 `/music/api/v1` 前缀）与末尾斜杠，恢复基址——否则调用方会把
/// baseUrl 当成带路径的地址，再拼 `/music/api/v1` 后打到双重路径导致 404。
///
/// [authChecked] 为 true 时探测路径是 `/music/api/v1/track/list`，需要精确
/// 剥掉该后缀；未鉴权探测根路径（probePath 为空）时无需剥。
String fnHttpsRedirectBase(String redirectTarget, {required bool authChecked}) {
  final probeSuffix = authChecked ? '/music/api/v1/track/list' : '';
  var base = redirectTarget;
  if (probeSuffix.isNotEmpty && base.endsWith(probeSuffix)) {
    base = base.substring(0, base.length - probeSuffix.length);
  }
  base = base.replaceAll(RegExp(r'/music/api/v1/*$'), '');
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return base;
}

/// 探测响应是否判定候选「可用」。
///
/// [authChecked] 为 true（已登录、探测携带 token）时，候选必须通过鉴权才算
/// 可用：TCP 可达但 token 被拒的地址（HTTP 401/403、5xx，或业务码非 0 如
/// `INVALID TOKEN`）会被排除，避免探测选到「能连上但用不了」的链路（典型：
/// 当前登录凭据绑定 FNID 中继，但候选列表里有 TCP 可达的公网直连 IP——
/// 会因 token 不匹配全量 401）。未鉴权检查（登录前 TCP-only）时一律视为可用。
///
/// 例外：无论是否鉴权，**HTTP 候选若被服务器 302 强制跳转 HTTPS 一律判为
/// 不可用**（见 [fnRedirectsToHttps]）——HTTP 链路跟随重定向会丢 Cookie，
/// 资源请求必然失败，不能让探测选到它。
bool fnProbeResponseUsable(dynamic response, {required bool authChecked}) {
  if (response is! Response) return false;
  if (fnRedirectsToHttps(response)) return false;
  if (!authChecked) return true;
  final status = response.statusCode ?? 0;
  if (status >= 400) return false;
  final data = response.data;
  if (data is Map<String, dynamic>) {
    final code = data['code'];
    if (code is num) return code == 0;
  }
  return true;
}

/// 早停并行探测的返回结果。
///
/// - [best]：优先级最高且已确认可达的候选（[candidates] 已按优先级降序，
///   索引 0 最高）；全部不可达时为 null。
/// - [bestIndex]：[best] 在候选列表中的索引（[best] 为 null 时亦为 null）。
/// - [decided]：返回时已得出探测结论的候选结果。成功时为早停后的部分列表；
///   全部失败时等于全部候选（供调用方构建失败摘要）。
typedef ProbeBestReachableResult = ({
  ProbeCandidateResult? best,
  int? bestIndex,
  List<ProbeCandidateResult> decided,
});

/// 探测单条候选链路的超时。
///
/// 中继/域名候选（relayMode）链路最长（设备 → 5ddd.com CDN → FN 设备转发），
/// TLS 握手 + CDN 往返比直连慢，探测窗口要足够容纳「真可达但慢」的中继，
/// 放宽到 10s。直连 IP 候选 3s（内网/公网直连通常更快，但公网经移动网络跨网/
/// 弱网可达的直连需要一定缓冲，3s 平衡「尽早失败」与「不误判慢速直连」）。
Duration fnProbeTimeout(bool isRelay) =>
    isRelay ? const Duration(seconds: 10) : const Duration(seconds: 3);

/// Bound a P2P attempt so a failed hole punch cannot hold a relay fallback for
/// the Go engine's full startup timeout.
const Duration kFnP2pConnectTimeout = Duration(seconds: 20);

/// 缓存/回前台校验（[FnConnectionProbeService.isAddressReachable]、
/// [FnConnectionProbeService.probeSmart] 与 [_tryCachedAddress]）统一使用 1 秒超时。
/// 缓存线路只做快速有效性确认；超时后交由完整探测流程重新选择线路。
const Duration kFnCachedProbeConnectTimeout = Duration(seconds: 1);

/// 缓存直连与中继验证统一使用 1 秒超时，避免缓存失效时长时间阻塞重连。
Duration cachedProbeTimeout(bool isRelay) => kFnCachedProbeConnectTimeout;

class _ProbeCallbackHolder {
  Future<void> Function(ConnectionProbeResult result)? onRouteSelected;
  Future<void> Function(ConnectionProbeResult result)? onUpgradeRouteSelected;

  _ProbeCallbackHolder({this.onRouteSelected, this.onUpgradeRouteSelected});

  void register({
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
    Future<void> Function(ConnectionProbeResult result)? onUpgradeRouteSelected,
  }) {
    if (onRouteSelected != null) this.onRouteSelected = onRouteSelected;
    if (onUpgradeRouteSelected != null) {
      this.onUpgradeRouteSelected = onUpgradeRouteSelected;
    }
  }

  bool get hasAny => onRouteSelected != null || onUpgradeRouteSelected != null;

  Future<void> dispatchRoute(ConnectionProbeResult result) async {
    await onRouteSelected?.call(result);
  }

  Future<void> dispatchUpgrade(ConnectionProbeResult result) async {
    await (onUpgradeRouteSelected ?? onRouteSelected)?.call(result);
  }
}

/// FN 连接探测服务（单例）
///
/// 核心职责：
/// 1. 调用 FN 接口获取连接参数
/// 2. 按优先级分层探测可用链路（直连 3 秒 / 中继 10 秒超时）
/// 3. 返回首个可用的连接地址
///
/// 探测规则：
/// - 按用户自定义的连接分组顺序选择最高优先级可用链路
/// - HTTPS 端口优先于 HTTP
/// - 公网优先模式探测公网 IPv6 → IPv4 → 中继
/// - 中继优先模式跳过公网直连
/// - 单链路探测超时：直连 IP 3 秒，中继/域名 10 秒（见 [fnProbeTimeout]）
class FnConnectionProbeService {
  FnConnectionProbeService._();

  static final FnConnectionProbeService instance = FnConnectionProbeService._();

  /// FN 接口签名常量
  static const String _authxPrefix = 'NDzZTVxnRKP8Z0jXg1VAMonaG8akvh';
  static const String _apiKey = 'zIGtkc3dqZnJpd29qZXJqa2w7c';

  /// 最近一次 FN 连接参数缓存（按 FNID 隔离）。
  static const String _fnParamsCachePrefix = 'fn_connection_params_cache_';
  static final Map<String, FnConnectionParams> _fnParamsMemoryCache = {};
  static final Map<String, Future<FnConnectionParams?>> _fnParamsRefreshes = {};

  /// 是否正在探测中
  final ValueNotifier<bool> isProbing = ValueNotifier(false);

  /// Manual diagnostics must not be followed by an automatic reconnect pass.
  bool manualProbeInProgress = false;

  /// 过滤掉已禁用分组的连接优先级顺序。
  ///
  /// 所有探测路径（probeSmart / 缓存升级 / 全量分层 / probeAllCandidates）都经
  /// [buildProbeCandidateSpecs] 构造候选，这里统一过滤，保证「禁用的分组不再
  /// 探测」在所有入口生效（启动 / 登录 / 自动重连 / 设置页手动探测）。
  ///
  /// [order] 为空时读 [AppFnConnectionSettings.connectionOrder]。保留顺序与去重。
  static List<ProbeCandidateGroup> effectiveOrder(
    List<ProbeCandidateGroup>? order,
  ) {
    final base = order ?? AppFnConnectionSettings.connectionOrder.value;
    final disabled = AppFnConnectionSettings.disabledGroups.value;
    if (disabled.isEmpty) return List.of(base);
    return [
      for (final g in base)
        if (!disabled.contains(g)) g,
    ];
  }

  /// 当前线路可用时，只保留排在它之前的候选；currentIndex 为 0 时不探测任何线路。
  /// 调用方必须先确认当前线路可用，当前线路不可用时应直接使用完整候选列表。
  @visibleForTesting
  static List<T> higherPriorityCandidates<T>(
    List<T> candidates, {
    required int currentIndex,
  }) =>
      candidates.take(currentIndex).toList();

  /// 当前连接为 P2P 时，保留所有更高优先级分组及 P2P 本身作为兜底。
  @visibleForTesting
  static List<ProbeCandidateGroup> orderThroughCurrentGroup(
    List<ProbeCandidateGroup> order,
    ProbeCandidateGroup currentGroup,
  ) {
    final currentIndex = order.indexOf(currentGroup);
    if (currentIndex < 0) return order;
    return [...order.take(currentIndex), currentGroup];
  }

  /// 只有 P2P 的优先级高于当前可用普通线路时，才允许后台升级。
  @visibleForTesting
  static bool shouldUpgradeToP2p({
    required int p2pIndex,
    required int? currentIndex,
  }) =>
      currentIndex == null || p2pIndex < currentIndex;

  /// 独立 Dio 实例，不与主 API 客户端共享配置
  final Dio _probeDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 3),
      sendTimeout: const Duration(seconds: 3),
      followRedirects: false,
    ),
  );

  CancelToken? _cancelToken;

  /// 在途连接探测（probeSmart 单飞行共用）
  ///
  /// 相同 FNID 的并发调用复用同一探测请求，避免重复探测——例如登录页自动
  /// 静默探测与用户点击登录同时发起时，只探测一次、共享同一结果。
  Future<ConnectionProbeResult>? _inflightProbe;
  String? _inflightProbeFnId;
  _ProbeCallbackHolder? _inflightCallbacks;

  /// 缓存命中后的后台线路升级探测，与前台 isProbing 生命周期完全分离。
  CancelToken? _upgradeCancelToken;

  /// 普通线路探测期间独立运行的 P2P 探测，不占用前台探测 token。
  CancelToken? _p2pProbeCancelToken;
  Future<ProbeCandidateResult>? _p2pProbeFuture;
  bool _upgradeProbeInFlight = false;

  /// 单飞行入口：相同 FNID 的并发探测复用同一在途请求，结果共享，不重复探测。
  ///
  /// 不同 FNID 并发（理论场景：用户在登录页改了 FNID 立即再点）仍走旧的
  /// 「探测进行中」守卫，避免拿到错误 FNID 的探测结果。全量探测
  /// （[probeAllCandidates]）在途时同样拒绝新探测，避免 cancel token 被覆盖。
  Future<ConnectionProbeResult> _joinOrStartProbe({
    required String fnId,
    required Future<ConnectionProbeResult> Function() start,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
    Future<void> Function(ConnectionProbeResult result)? onUpgradeRouteSelected,
  }) {
    final inflight = _inflightProbe;
    if (inflight != null) {
      if (_inflightProbeFnId == fnId) {
        _inflightCallbacks?.register(
          onRouteSelected: onRouteSelected,
          onUpgradeRouteSelected: onUpgradeRouteSelected,
        );
        return inflight; // 复用同一探测，同时补充后续调用的线路应用回调
      }
      throw Exception('探测正在进行中，请等待完成');
    }
    if (isProbing.value) {
      throw Exception('探测正在进行中，请等待完成');
    }
    _inflightCallbacks = _ProbeCallbackHolder(
      onRouteSelected: onRouteSelected,
      onUpgradeRouteSelected: onUpgradeRouteSelected,
    );
    final future = start();
    // 探测完成（成功或失败）后自动清空在途标记，下一次可正常发起
    final tracked = future.whenComplete(_clearInflightProbe);
    _inflightProbe = tracked;
    _inflightProbeFnId = fnId;
    return tracked;
  }

  bool get _hasInflightRouteCallback => _inflightCallbacks?.hasAny ?? false;

  Future<void> _dispatchInflightRouteSelected(ConnectionProbeResult result) async {
    await _inflightCallbacks?.dispatchRoute(result);
  }

  Future<void> _dispatchInflightUpgradeRouteSelected(ConnectionProbeResult result) async {
    await _inflightCallbacks?.dispatchUpgrade(result);
  }

  void _clearInflightProbe() {
    _inflightProbe = null;
    _inflightProbeFnId = null;
    _inflightCallbacks = null;
  }

  @visibleForTesting
  void resetForTest() {
    _inflightProbe = null;
    _inflightProbeFnId = null;
    _inflightCallbacks = null;
    _cancelToken = null;
    _p2pProbeCancelToken?.cancel('测试重置');
    _p2pProbeCancelToken = null;
    _p2pProbeFuture = null;
    _cancelUpgradeProbe('测试重置');
    isProbing.value = false;
  }

  @visibleForTesting
  Future<ConnectionProbeResult> joinOrStartProbeForTest({
    required String fnId,
    required Future<ConnectionProbeResult> Function() start,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
    Future<void> Function(ConnectionProbeResult result)? onUpgradeRouteSelected,
  }) {
    return _joinOrStartProbe(fnId: fnId, start: start,
      onRouteSelected: onRouteSelected,
      onUpgradeRouteSelected: onUpgradeRouteSelected);
  }

  @visibleForTesting
  Future<void> Function(ConnectionProbeResult) captureInflightUpgradeCallbackForTest() =>
      _inflightCallbacks!.dispatchUpgrade;

  /// 记录带绝对时间戳的探测节点，同时输出到 logcat 和应用内调试日志。
  void _logProbeTiming(String message) {
    final line =
        '[FnTiming][${DateTime.now().toIso8601String()}] $message';
    debugPrint(line);
    DebugLogService.instance.add(line);
  }

  /// 将探测诊断同时输出到控制台和应用内调试日志。
  void _logProbeDiagnostic(String message) {
    debugPrint(message);
    DebugLogService.instance.add(message);
  }

  /// 将 P2P 关键诊断同时输出到控制台和应用内调试日志。
  void _logP2pDiagnostic(String message) {
    debugPrint(message);
    DebugLogService.instance.add(message);
  }

  /// 取消缓存命中后的后台升级探测，不影响已经应用的当前线路。
  void _cancelUpgradeProbe(String reason) {
    final token = _upgradeCancelToken;
    if (token == null) return;
    _logP2pDiagnostic('[FnProbe] 取消后台线路升级探测: reason=$reason');
    token.cancel(reason);
    _upgradeCancelToken = null;
    _upgradeProbeInFlight = false;
  }

  /// 后台扫描缓存线路之前的高优先级候选；不占用前台 isProbing 状态。
  void _startHigherPriorityProbe({
    required String fnId,
    required List<ProbeCandidateSpec> candidates,
    required String fallbackUrl,
    required bool fallbackIsRelay,
    required int fallbackIndex,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
  }) {
    if (candidates.isEmpty) {
      _logP2pDiagnostic('[FnProbe] 跳过后台线路升级探测：候选列表为空');
      return;
    }
    if (_upgradeProbeInFlight) {
      _logP2pDiagnostic('[FnProbe] 跳过后台线路升级探测：已有升级任务在运行');
      return;
    }
    final token = CancelToken();
    _upgradeCancelToken = token;
    _upgradeProbeInFlight = true;
    _logP2pDiagnostic(
      '[FnProbe] 后台线路升级探测开始: fnId=$fnId, candidates=${candidates.map((c) => c.description).join(', ')}',
    );
    unawaited(() async {
      final taskStartedAt = DateTime.now();
      final ordinaryCandidates = candidates
          .where((candidate) => candidate.group != ProbeCandidateGroup.p2p)
          .toList();
      final p2pCandidate = candidates
          .where((candidate) => candidate.group == ProbeCandidateGroup.p2p)
          .firstOrNull;
      CancelToken? p2pToken;
      Future<ProbeCandidateResult>? p2pFuture;
      if (p2pCandidate != null) {
        final p2pChildToken = CancelToken();
        p2pToken = p2pChildToken;
        _p2pProbeCancelToken = p2pChildToken;
        token.whenCancel.then((error) {
          if (!p2pChildToken.isCancelled) p2pChildToken.cancel(error);
        });
        _logP2pDiagnostic(
          '[FnProbe] 缓存升级中的 P2P 独立探测启动: priority=${candidates.indexOf(p2pCandidate) + 1}, address=${p2pCandidate.address}',
        );
        p2pFuture = _tryAddressWithDetail(p2pCandidate, p2pChildToken);
        _p2pProbeFuture = p2pFuture;
      } else {
        _logP2pDiagnostic(
          '[FnProbe] 缓存升级未发现 P2P 候选: effectiveOrder=${effectiveOrder(null)}, disabled=${AppFnConnectionSettings.disabledGroups.value}',
        );
      }

      try {
        final result = await _probeBestReachable(
          ordinaryCandidates,
          token,
          onBestChanged: (candidate, index) async {
            if (token.isCancelled) return;
            final route = _connectionResult(candidate, candidates);
            _logProbeDiagnostic(
              '[FnProbe] 后台发现更高优先级普通线路: ${candidate.description}, url=${route.serverUrl}',
            );
            await onRouteSelected?.call(route);
          },
        );
        if (token.isCancelled) return;

        final ordinaryBest = result.best;
        final p2pIndex = p2pCandidate == null
            ? null
            : candidates.indexOf(p2pCandidate);
        final ordinaryBestIndex = result.bestIndex == null
            ? null
            : candidates.indexOf(ordinaryCandidates[result.bestIndex!]);
        // 缓存线路已经验证可用，必须作为当前有效线路参与优先级比较。
        // 普通候选全部失败时不能把 currentIndex 留为 null，否则 P2P 会被
        // 错误地当成「没有当前线路」而无条件升级，覆盖仍然可用的缓存线路。
        final currentIndex = ordinaryBestIndex ?? fallbackIndex;
        final p2pHasHigherPriority = p2pIndex != null &&
            shouldUpgradeToP2p(
              p2pIndex: p2pIndex,
              currentIndex: currentIndex,
            );

        if (p2pFuture != null) {
          if (!p2pHasHigherPriority) {
            // 已有更高优先级普通线路，立即取消并关闭 P2P，不保留后台连接。
            p2pToken?.cancel('已有更高优先级普通线路');
            await P2pConnectService.instance.stop(
              preserveDiagnostics: true,
            );
          }
          try {
            final p2pResult = await p2pFuture;
            if (p2pHasHigherPriority &&
                !token.isCancelled &&
                !(p2pToken?.isCancelled ?? true) &&
                p2pResult.isReachable) {
              final selected = _connectionResult(p2pResult, candidates);
              final route = ConnectionProbeResult(
                serverUrl: selected.serverUrl,
                probeMethod: selected.probeMethod,
                isRelay: selected.isRelay,
                isP2p: true,
                fallbackUrl: fallbackUrl,
                fallbackIsRelay: fallbackIsRelay,
              );
              _logP2pDiagnostic(
                '[FnProbe] 后台 P2P 优先级高于当前普通线路，自动升级: ${route.serverUrl}',
              );
              await onRouteSelected?.call(route);
            }
          } catch (_) {
            // P2P 失败或被取消，不影响已选中的普通线路。
          }
        }

        if (token.isCancelled) return;
        _logProbeDiagnostic(
          '[FnProbe] 后台线路升级探测结束: ordinary=${ordinaryBest?.description ?? '不可用'}, p2p=${p2pCandidate == null ? '未配置' : '已独立处理'}',
        );
      } catch (e) {
        p2pToken?.cancel('后台升级探测取消');
        if (p2pFuture != null) {
          try {
            await p2pFuture;
          } catch (_) {
            // 等待 P2P 资源释放。
          }
        }
        _logP2pDiagnostic('[FnProbe] 后台线路升级探测异常: $e');
      } finally {
        if (identical(_p2pProbeCancelToken, p2pToken)) {
          _p2pProbeCancelToken = null;
          _p2pProbeFuture = null;
        }
        if (identical(_upgradeCancelToken, token)) {
          _upgradeCancelToken = null;
          _upgradeProbeInFlight = false;
        }
        _logProbeDiagnostic(
          '[FnProbe] 后台线路升级探测任务收尾: cancelled=${token.isCancelled}, '
          'elapsed=${DateTime.now().difference(taskStartedAt).inMilliseconds}ms',
        );
      }
    }());
  }

  /// 缓存线路恢复后，在后台获取 FN 候选并扫描更高优先级线路。
  /// FN 参数请求不再阻塞已经验证可用的缓存连接。
  void _startCachedRouteUpgradeProbe({
    required String fnId,
    required String cachedUrl,
    required bool cachedIsRelay,
    required List<ProbeCandidateGroup> order,
    required Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
  }) {
    if (onRouteSelected == null || _upgradeProbeInFlight) return;

    final token = CancelToken();
    _upgradeCancelToken = token;
    _upgradeProbeInFlight = true;
    _logProbeDiagnostic(
      '[FnProbe] 缓存线路已恢复，后台开始获取 FN 候选: url=$cachedUrl',
    );

    unawaited(() async {
      try {
        final paramsStartedAt = DateTime.now();
        _logProbeTiming('缓存恢复后后台 FN 参数请求开始: fnId=$fnId');
        final params = await _getFnConnectionParams(fnId, token);
        _logProbeTiming(
          '缓存恢复后后台 FN 参数请求结束: elapsed=${DateTime.now().difference(paramsStartedAt).inMilliseconds}ms',
        );
        if (token.isCancelled) return;

        final candidates = buildProbeCandidateSpecs(
          fnId: fnId,
          params: params,
          order: order,
        );
        final cachedIndex = candidates.indexWhere(
          (candidate) => candidate.address == cachedUrl,
        );

        if (cachedIndex < 0) {
          // 缓存地址已不在当前 FN 候选中：缓存先恢复以避免阻塞，随后
          // 在后台按完整候选重新选择，避免长期保留陈旧线路。
          _logProbeDiagnostic(
            '[FnProbe] 已恢复的缓存线路不在最新候选列表，后台执行完整探测: url=$cachedUrl',
          );
          final result = await _hierarchicalProbe(
            fnId,
            params,
            cancelToken: token,
            order: order,
            onRouteSelected: onRouteSelected,
          );
          _logProbeDiagnostic(
            '[FnProbe] 缓存地址陈旧后的后台完整探测完成: selected=${result.serverUrl}',
          );
          return;
        }

        final upgradeCandidates = higherPriorityCandidates(
          candidates,
          currentIndex: cachedIndex,
        );
        _logP2pDiagnostic(
          '[FnProbe] 缓存恢复后后台升级候选: cached=$cachedUrl, cachedIndex=$cachedIndex, candidates=${upgradeCandidates.map((c) => c.description).join(', ')}',
        );
        if (token.isCancelled || upgradeCandidates.isEmpty) return;

        // 将任务所有权交给既有升级探测器，继续复用普通线路/P2P 的
        // 并发调度、优先级保护和取消清理逻辑。
        if (identical(_upgradeCancelToken, token)) {
          _upgradeCancelToken = null;
          _upgradeProbeInFlight = false;
        }
        _startHigherPriorityProbe(
          fnId: fnId,
          candidates: upgradeCandidates,
          fallbackUrl: cachedUrl,
          fallbackIsRelay: cachedIsRelay,
          fallbackIndex: cachedIndex,
          onRouteSelected: onRouteSelected,
        );
      } catch (e) {
        if (!token.isCancelled) {
          _logProbeDiagnostic('[FnProbe] 缓存恢复后的后台升级准备失败: $e');
        }
      } finally {
        if (identical(_upgradeCancelToken, token)) {
          _upgradeCancelToken = null;
          _upgradeProbeInFlight = false;
        }
      }
    }());
  }

  /// 取消当前前台探测及其关联的后台升级探测。
  void cancel() {
    _cancelToken?.cancel();
    _p2pProbeCancelToken?.cancel('探测服务取消');
    _p2pProbeCancelToken = null;
    _cancelUpgradeProbe('探测服务取消');
  }

  /// 缓存优先探测（仅升级，不降级）
  ///
  /// - 缓存可达：立即应用缓存线路并结束前台探测；更高优先级候选在后台独立扫描，
  ///   发现可用线路后通过 [onUpgradeRouteSelected] 无感升级。
  /// - 缓存不可达：回退到前台完整分层探测；缓存地址陈旧时在后台完整探测纠正。
  ///
  /// [cachedUrl] - 上次成功连接的 URL（来自 AppFnConnectionSettings）
  /// [cachedIsRelay] - 上次连接是否为中继模式
  /// [fnId] - FNID
  /// [order] - 连接优先级顺序，默认读 [AppFnConnectionSettings.connectionOrder]
  ///
  /// 返回 [ConnectionProbeResult]，包含最终成功的 URL。
  /// 所有链路失败时抛出 [Exception]。
  Future<ConnectionProbeResult> probeSmart({
    required String fnId,
    String? cachedUrl,
    bool cachedIsRelay = false,
    bool cachedIsP2p = false,
    List<ProbeCandidateGroup>? order,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
    Future<void> Function(ConnectionProbeResult result)? onUpgradeRouteSelected,
  }) {
    return _joinOrStartProbe(
      fnId: fnId,
      onRouteSelected: onRouteSelected,
      onUpgradeRouteSelected: onUpgradeRouteSelected,
      start: () {
        final callbacks = _inflightCallbacks!;
        return _probeSmartCore(
          fnId: fnId,
          cachedUrl: cachedUrl,
          cachedIsRelay: cachedIsRelay,
          cachedIsP2p: cachedIsP2p,
          order: order,
          onRouteSelected: callbacks.dispatchRoute,
          onUpgradeRouteSelected: callbacks.dispatchUpgrade,
        );
      },
    );
  }

  /// 缓存优先探测核心实现（被 [probeSmart] 调用，受单飞行守卫）
  Future<ConnectionProbeResult> _probeSmartCore({
    required String fnId,
    String? cachedUrl,
    bool cachedIsRelay = false,
    bool cachedIsP2p = false,
    List<ProbeCandidateGroup>? order,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
    Future<void> Function(ConnectionProbeResult result)? onUpgradeRouteSelected,
  }) async {
    // 探测可能早于设置页初始化触发；先加载持久化优先级，避免误用内存默认顺序。
    await AppFnConnectionSettings.ensureLoaded();
    final effOrder = effectiveOrder(
      order ?? AppFnConnectionSettings.connectionOrder.value,
    );

    final probeStartedAt = DateTime.now();
    DebugLogService.instance.add('[FnProbe] 开始智能探测: fnId=$fnId, cachedUrl=$cachedUrl, cachedRelay=$cachedIsRelay, cachedP2p=$cachedIsP2p, order=$effOrder');
    _cancelUpgradeProbe('新的前台探测开始');
    _p2pProbeCancelToken?.cancel('新的前台探测开始');
    final previousP2pFuture = _p2pProbeFuture;
    if (previousP2pFuture != null) {
      final waitStartedAt = DateTime.now();
      _logProbeTiming('等待旧 P2P 探测清理开始');
      try {
        await previousP2pFuture;
        _logProbeTiming('等待旧 P2P 探测清理结束: elapsed=${DateTime.now().difference(waitStartedAt).inMilliseconds}ms');
      } catch (_) {
        // 取消旧 P2P 只为等待其清理完成，不影响新一轮普通探测。
      }
    }
    _p2pProbeCancelToken = null;
    _p2pProbeFuture = null;
    _logProbeTiming('前台探测状态切换: false -> true, cachedUrl=$cachedUrl, cachedP2p=$cachedIsP2p');
    isProbing.value = true;
    _cancelToken = CancelToken();

    try {
      if (kDebugMode) {
        debugPrint('[FnProbe] Trying cached connection: $cachedUrl');
      }

      // Step 1: 优先验证上次成功的普通缓存线路。
      // 缓存验证只依赖缓存 URL 和鉴权信息，不需要先等待 FN 参数 API。
      // FN 候选参数在缓存恢复后转入后台获取，不阻塞前台连接状态恢复。
      if (!cachedIsP2p && cachedUrl != null && cachedUrl.isNotEmpty) {
        final cacheStartedAt = DateTime.now();
        _logProbeTiming('本轮缓存线路验证开始: url=$cachedUrl');
        final cacheOk = await _tryCachedAddress(
          cachedUrl,
          cachedIsRelay,
          _cancelToken!,
        );
        _logProbeTiming(
          '本轮缓存线路验证结束: url=$cachedUrl, reachable=$cacheOk, '
          'elapsed=${DateTime.now().difference(cacheStartedAt).inMilliseconds}ms',
        );
        DebugLogService.instance.add(
          '[FnProbe] 缓存线路验证结果: url=$cachedUrl, reachable=$cacheOk',
        );

        if (cacheOk) {
          if (_cancelToken!.isCancelled) throw Exception('探测已取消');

          final cachedResult = ConnectionProbeResult(
            serverUrl: cachedUrl,
            probeMethod: '缓存连接',
            isRelay: cachedIsRelay,
            isP2p: false,
          );
          _logProbeTiming('缓存线路结果准备应用: url=$cachedUrl');
          DebugLogService.instance.add(
            '[FnProbe] 缓存线路已确认可用，立即应用，不等待 FN 参数请求: url=$cachedUrl',
          );
          final cacheApplyStartedAt = DateTime.now();
          _logProbeTiming('缓存线路应用开始: url=$cachedUrl');
          await onRouteSelected?.call(cachedResult);
          _logProbeTiming(
            '缓存线路应用结束: url=$cachedUrl, '
            'applyElapsed=${DateTime.now().difference(cacheApplyStartedAt).inMilliseconds}ms',
          );

          _startCachedRouteUpgradeProbe(
            fnId: fnId,
            cachedUrl: cachedUrl,
            cachedIsRelay: cachedIsRelay,
            order: effOrder,
            onRouteSelected: onUpgradeRouteSelected ?? onRouteSelected,
          );
          if (kDebugMode) {
            debugPrint('[FnProbe] Cached connection restored: $cachedUrl');
          }
          return cachedResult;
        }
      } else if (cachedIsP2p) {
        if (kDebugMode) {
          debugPrint('[FnProbe] Cached connection is P2P; rechecking higher-priority routes');
        }
      }

      // 缓存不可用或当前缓存为 P2P 时，才在前台获取 FN 参数并执行完整探测。
      final paramsStartedAt = DateTime.now();
      _logProbeTiming('FN 连接参数请求开始: fnId=$fnId');
      DebugLogService.instance.add('[FnProbe] 正在获取 FN 连接参数');
      final params = await _getFnConnectionParams(fnId, _cancelToken!);
      _logProbeTiming(
        'FN 连接参数请求结束: elapsed=${DateTime.now().difference(paramsStartedAt).inMilliseconds}ms',
      );
      final candidateBuildStartedAt = DateTime.now();
      final candidates = buildProbeCandidateSpecs(
        fnId: fnId,
        params: params,
        order: effOrder,
      );
      _logProbeTiming(
        '候选线路构建结束: count=${candidates.length}, '
        'elapsed=${DateTime.now().difference(candidateBuildStartedAt).inMilliseconds}ms',
      );
      DebugLogService.instance.add(
        '[FnProbe] 候选线路构建完成: ${candidates.map((c) => '${c.description}=${c.address}').join(', ')}',
      );

      // Step 3: 分层探测
      // 当前连接为 P2P 时，只允许探测配置顺序中排在 P2P 之前的线路，
      // 并保留 P2P 本身作为兜底；P2P 之后的低优先级线路不参与本轮升级。
      var probeOrder = effOrder;
      if (cachedIsP2p) {
        final p2pOrderIndex = effOrder.indexOf(ProbeCandidateGroup.p2p);
        if (p2pOrderIndex >= 0) {
          probeOrder = orderThroughCurrentGroup(
            effOrder,
            ProbeCandidateGroup.p2p,
          );
          _logP2pDiagnostic(
            '[FnProbe] 当前连接为 P2P，仅探测更高优先级线路: '
            'effectiveOrder=${effOrder.map((g) => g.name).join(' > ')}, '
            'probeOrder=${probeOrder.map((g) => g.name).join(' > ')}',
          );
        } else {
          // P2P 已从当前有效顺序中禁用，不能把它当作有效缓存线路；
          // 按当前启用的顺序重新选择，避免继续保留已禁用的 P2P。
          _logP2pDiagnostic(
            '[FnProbe] 当前缓存为 P2P，但 P2P 分组已禁用，按当前有效顺序重新探测',
          );
        }
      }
      final hierarchyStartedAt = DateTime.now();
      _logProbeTiming('分层探测调用开始: candidates=${probeOrder.map((g) => g.name).join(' > ')}, cachedP2p=$cachedIsP2p');
      final result = await _hierarchicalProbe(
        fnId,
        params,
        cancelToken: _cancelToken!,
        order: probeOrder,
        onRouteSelected: onRouteSelected,
      );
      _logProbeTiming('分层探测调用结束: selected=${result.serverUrl}, elapsed=${DateTime.now().difference(hierarchyStartedAt).inMilliseconds}ms');

      if (kDebugMode) {
        debugPrint(
          '[FnProbe] Full probe succeeded: ${result.serverUrl} (${result.probeMethod})',
        );
      }
      return result;
    } on DioException catch (e) {
      DebugLogService.instance.add('[FnProbe] 智能探测 Dio 异常: ${e.type}, ${_dioErrorMessage(e)}');
      if (e.type == DioExceptionType.cancel) {
        throw Exception('探测已取消');
      }
      throw Exception('连接探测失败：${_dioErrorMessage(e)}');
    } finally {
      final totalElapsed = DateTime.now().difference(probeStartedAt).inMilliseconds;
      _logProbeTiming('前台探测状态切换: true -> false, elapsed=${totalElapsed}ms');
      DebugLogService.instance.add('[FnProbe] 智能探测结束: elapsed=${totalElapsed}ms');
      isProbing.value = false;
      _cancelToken = null;
      _clearInflightProbe();
    }
  }

  /// 快速验证某个地址是否可达（[kFnCachedProbeConnectTimeout] 快探）。
  ///
  /// 供自动重连的「App 回到前台」一次性校验使用：不触发完整探测，不发
  /// FN API，只探测指定 URL 的连通性。被其他探测占用（isProbing）时返回
  /// null，调用方按"可达"处理跳过本次；不可达返回 false。
  Future<bool?> isAddressReachable(String url, {bool isRelay = false}) async {
    if (isProbing.value) return null;
    isProbing.value = true;
    _cancelToken = CancelToken();
    try {
      return await _tryCachedAddress(url, isRelay, _cancelToken!);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        return null;
      }
      return false;
    } finally {
      isProbing.value = false;
      _cancelToken = null;
    }
  }

  /// 探测单条候选地址，返回「实际应使用的连接地址」：
  ///
  /// - 候选可用（[fnProbeResponseUsable] 通过）→ 原样返回候选；
  /// - 候选为 HTTP 且服务器 302 强制跳转 HTTPS → 返回跳转后的 HTTPS URL
  ///   （端口取自服务器 Location，适配自定义端口/自定义 scheme）；
  /// - 其余失败（连接错误 / 超时 / 被其它探测占用）→ 返回 null。
  ///
  /// 供登录页手动填写服务器地址时使用：用户填 `http://ip:5666`，服务器开启了
  /// 「HTTP 强制跳转 HTTPS」时直接改用 `https://ip:5667` 登录，避免 App 留在
  /// HTTP 后封面/音频因重定向丢 Cookie 全部加载失败。
  Future<String?> probeEffectiveUrl(String url, {bool isRelay = false}) async {
    if (isProbing.value) return null;
    isProbing.value = true;
    _cancelToken = CancelToken();
    try {
      return await _probeEffectiveUrl(url, isRelay, _cancelToken!);
    } finally {
      isProbing.value = false;
      _cancelToken = null;
    }
  }

  Future<String?> _probeEffectiveUrl(
    String url,
    bool isRelay,
    CancelToken cancelToken,
  ) async {
    final start = DateTime.now();
    final token = FeiNiuApiClient.instance.token;
    final authChecked = token.isNotEmpty;
    try {
      final probePath = authChecked ? '/music/api/v1/track/list' : '';
      final response = await _probeDio.getUri(
        Uri.parse(url + probePath),
        cancelToken: cancelToken,
        options: Options(
          connectTimeout: cachedProbeTimeout(isRelay),
          receiveTimeout: const Duration(seconds: 1),
          sendTimeout: const Duration(seconds: 1),
          followRedirects: false,
          validateStatus: (_) => true,
          // 鉴权与中继合并进同一个 Cookie 头，避免拆成两个键互相覆盖丢 mode=relay。
          headers: {
            if (authChecked)
              'Cookie': isRelay
                  ? 'music-token=$token; mode=relay'
                  : 'music-token=$token'
            else if (isRelay)
              'Cookie': 'mode=relay',
          },
        ),
      );
      if (fnProbeResponseUsable(response, authChecked: authChecked)) {
        return url;
      }
      // HTTP 候选被服务器强制跳转 HTTPS → 返回跳转目标，让调用方直接连 HTTPS。
      final redirectTarget = fnHttpToHttpsRedirectTarget(response);
      if (redirectTarget != null) {
        // 探测 URL 是 <服务器地址> + probePath；nginx 的 302 Location 会原样
        // 携带该路径。fnHttpsRedirectBase 剥掉 probePath（含 /music/api/v1
        // 前缀）与末尾斜杠，恢复 scheme://host:port 基址（与 FNID 探测保存的
        // URL 形态一致），否则登录会打到双重路径 → 404 登录失败。
        final base = fnHttpsRedirectBase(
          redirectTarget,
          authChecked: authChecked,
        );
        if (kDebugMode) {
          debugPrint(
            '[FnProbe] $url upgraded to HTTPS ($base) in '
            '${DateTime.now().difference(start).inMilliseconds}ms',
          );
        }
        return base;
      }
      return null;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        return null;
      }
      if (kDebugMode) {
        debugPrint(
          '[FnProbe] Probe effective FAILED $url in '
          '${DateTime.now().difference(start).inMilliseconds}ms: '
          '${_dioErrorMessage(e)}',
        );
      }
      return null;
    }
  }

  /// 直连 IP（非 FNID）HTTP 连接的 HTTPS 保活升级。
  ///
  /// 探测当前活动 baseUrl，服务器「HTTP 强制跳转 HTTPS」时把**内存中的活动
  /// 连接**升级为 HTTPS（[FeiNiuApiClient.setBaseUrl]，不持久化）——账号条目
  /// 与 `feiniu_server_url` 保持用户填写的地址，从而 HTTP/HTTPS 可各自存为
  /// 独立账号、互不覆盖；每次启动（预热）与账号切换时重新升级活动连接。
  /// fire-and-forget，失败静默（登录后仍可用原连接）。
  Future<void> upgradeLiveConnectionToHttpsIfRedirects() async {
    final base = FeiNiuApiClient.instance.baseUrl;
    if (base.isEmpty || base.startsWith('https://')) return;
    final token = FeiNiuApiClient.instance.token;
    if (token.isEmpty) return;
    try {
      final effective = await probeEffectiveUrl(base, isRelay: false);
      if (effective == null || effective == base) return;
      await FeiNiuApiClient.instance.setBaseUrl(effective);
      debugPrint('[FnProbe] Direct-IP HTTP connection upgraded to $effective');
    } catch (_) {
      // 升级失败静默：连接仍走原地址（重定向/错误由既有逻辑兜底）
    }
  }

  /// 快速验证缓存连接是否可达（[cachedProbeTimeout] 快探）
  Future<bool> _tryCachedAddress(
    String url,
    bool isRelay,
    CancelToken cancelToken,
  ) async {
    final start = DateTime.now();
    final cacheType = isRelay ? '缓存中继' : '缓存直连';
    var outcome = '未完成';
    DebugLogService.instance.add('[FnProbe] $cacheType验证开始: url=$url, timeout=${cachedProbeTimeout(isRelay).inMilliseconds}ms');
    final token = FeiNiuApiClient.instance.token;
    final authChecked = token.isNotEmpty;
    try {
      // 已登录时缓存校验也打鉴权接口：TCP 可达但 token 被拒（INVALID TOKEN）
      // 的缓存地址应视为失效回退重探，而不是「Cached connection still valid」。
      final probePath = authChecked ? '/music/api/v1/track/list' : '';
      final response = await _probeDio.getUri(
        Uri.parse(url + probePath),
        cancelToken: cancelToken,
        options: Options(
          connectTimeout: cachedProbeTimeout(isRelay),
          receiveTimeout: const Duration(seconds: 1),
          sendTimeout: const Duration(seconds: 1),
          followRedirects: false,
          validateStatus: (_) => true,
          // 鉴权与中继合并进同一个 Cookie 头，避免拆成两个键互相覆盖丢 mode=relay。
          headers: {
            if (authChecked)
              'Cookie': isRelay
                  ? 'music-token=$token; mode=relay'
                  : 'music-token=$token'
            else if (isRelay)
              'Cookie': 'mode=relay',
          },
        ),
      );
      if (!fnProbeResponseUsable(response, authChecked: authChecked)) {
        outcome = '拒绝(status=${response.statusCode})';
        if (kDebugMode) {
          final redirectTarget = fnHttpToHttpsRedirectTarget(response);
          debugPrint(
            '[FnProbe] $cacheType验证拒绝 $url '
            '(status ${response.statusCode}): '
            '${redirectTarget != null ? '强制跳转 HTTPS ($redirectTarget)' : 'token 未被该地址接受'}',
          );
        }
        return false;
      }
      outcome = '成功(status=${response.statusCode})';
      return true;
    } on DioException catch (e) {
      outcome = e.type == DioExceptionType.cancel
          ? '取消'
          : '失败(${_dioErrorMessage(e)})';
      if (e.type == DioExceptionType.cancel) {
        rethrow;
      }
      if (kDebugMode) {
        debugPrint('[FnProbe] $cacheType验证失败 $url: ${_dioErrorMessage(e)}');
      }
      return false;
    } finally {
      final elapsed = DateTime.now().difference(start).inMilliseconds;
      final message =
          '[FnProbe] $cacheType验证结束: url=$url, result=$outcome, elapsed=${elapsed}ms';
      DebugLogService.instance.add(message);
      if (kDebugMode) debugPrint(message);
    }
  }

  /// 获取 FN 连接参数：优先复用上次成功结果，同时后台刷新缓存。
  /// 首次没有缓存时才等待接口请求，避免每次重连都被 FN API 延迟阻塞。
  Future<FnConnectionParams> _getFnConnectionParams(
    String fnId,
    CancelToken cancelToken,
  ) async {
    var cached = _fnParamsMemoryCache[fnId];
    if (cached == null) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_fnParamsCachePrefix${Uri.encodeComponent(fnId)}');
      if (raw != null && raw.isNotEmpty) {
        try {
          cached = _fnParamsFromCacheJson(
            jsonDecode(raw) as Map<String, dynamic>,
          );
          _fnParamsMemoryCache[fnId] = cached;
        } catch (e) {
          DebugLogService.instance.add('[FnProbe] FN 参数缓存解析失败，丢弃缓存: fnId=$fnId, error=$e');
          await prefs.remove('$_fnParamsCachePrefix${Uri.encodeComponent(fnId)}');
        }
      }
    }

    if (cached != null) {
      _logProbeDiagnostic('[FnProbe] 复用上次 FN 参数缓存: fnId=$fnId');
      // 刷新使用独立令牌，不受当前探测取消影响；刷新失败不影响缓存使用。
      unawaited(_refreshFnConnectionParams(fnId, CancelToken()));
      return cached;
    }

    _logProbeDiagnostic('[FnProbe] FN 参数缓存不存在，执行首次请求: fnId=$fnId');
    final fresh = await _callFnConnectionApi(fnId, cancelToken);
    await _saveFnConnectionParamsCache(fnId, fresh);
    return fresh;
  }

  /// 后台刷新 FN 参数；同一 FNID 同时只允许一个刷新请求。
  Future<FnConnectionParams?> _refreshFnConnectionParams(
    String fnId,
    CancelToken cancelToken,
  ) {
    final existing = _fnParamsRefreshes[fnId];
    if (existing != null) return existing;

    final refresh = () async {
      try {
        final startedAt = DateTime.now();
        _logProbeTiming('FN 参数缓存后台刷新开始: fnId=$fnId');
        final fresh = await _callFnConnectionApi(fnId, cancelToken);
        await _saveFnConnectionParamsCache(fnId, fresh);
        _logProbeTiming(
          'FN 参数缓存后台刷新结束: fnId=$fnId, elapsed=${DateTime.now().difference(startedAt).inMilliseconds}ms',
        );
        return fresh;
      } catch (e) {
        _logProbeDiagnostic('[FnProbe] FN 参数缓存后台刷新失败，继续使用上次结果: fnId=$fnId, error=$e');
        return null;
      } finally {
        _fnParamsRefreshes.remove(fnId);
      }
    }();
    _fnParamsRefreshes[fnId] = refresh;
    return refresh;
  }

  Future<void> _saveFnConnectionParamsCache(
    String fnId,
    FnConnectionParams params,
  ) async {
    _fnParamsMemoryCache[fnId] = params;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_fnParamsCachePrefix${Uri.encodeComponent(fnId)}',
      jsonEncode({
        'ipv4': params.internalIPv4s,
        'publicIpv4': params.publicIPv4s,
        'publicIpv6': params.publicIPv6s,
        'httpsPort': params.httpsPort,
        'httpPort': params.httpPort,
        'fn': params.relayAddresses,
      }),
    );
  }

  static FnConnectionParams _fnParamsFromCacheJson(
    Map<String, dynamic> json,
  ) {
    return FnConnectionParams(
      internalIPv4s: (json['ipv4'] as List<dynamic>? ?? const [])
          .whereType<String>().toList(),
      publicIPv4s: (json['publicIpv4'] as List<dynamic>? ?? const [])
          .whereType<String>().toList(),
      publicIPv6s: (json['publicIpv6'] as List<dynamic>? ?? const [])
          .whereType<String>().toList(),
      httpsPort: json['httpsPort'] as int? ?? 5667,
      httpPort: json['httpPort'] as int? ?? 5666,
      relayAddresses: (json['fn'] as List<dynamic>? ?? const [])
          .whereType<String>().toList(),
    );
  }

  /// 调用 FN 接口获取连接参数
  Future<FnConnectionParams> _callFnConnectionApi(
    String fnId,
    CancelToken cancelToken,
  ) async {
    const apiPath = '/api/v1/fn/con';
    final url = 'https://5ddd.com$apiPath';
    final data = {'fnId': fnId};

    final response = await _probeDio.post(
      url,
      data: data,
      cancelToken: cancelToken,
      options: Options(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        headers: {'authx': _computeAuthx('post', apiPath, data)},
      ),
    );

    final parsed = FnConnectionResponse.fromJson(
      response.data as Map<String, dynamic>,
    );

    if (!parsed.isSuccess || parsed.data == null) {
      throw Exception(parsed.msg.isNotEmpty ? parsed.msg : 'FNID 查询失败，请检查输入');
    }

    return parsed.data!;
  }

  /// 计算 authx 签名请求头
  ///
  /// 注意：url 参数必须传相对路径（如 /api/v1/fn/con），
  /// 服务端签名校验用的是路径部分，不是完整 URL。
  ///
  /// 算法：
  ///   raw = PREFIX + url + nonce + timestamp + md5(参数) + apiKey
  ///   sign = md5(raw)
  ///   authx = nonce=xxx&timestamp=xxx&sign=xxx
  static String _computeAuthx(String method, String url, dynamic data) {
    final c = method == 'get'
        ? _sortAndSerializeQuery(data as Map<String, dynamic>?)
        : jsonEncode(data);
    final nonce = (Random().nextInt(900000) + 100000).toString().padLeft(
      6,
      '0',
    );
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final raw = [
      _authxPrefix,
      url,
      nonce,
      timestamp,
      _md5(c),
      _apiKey,
    ].join('_');
    final sign = _md5(raw);
    return 'nonce=$nonce&timestamp=$timestamp&sign=$sign';
  }

  static String _md5(String input) {
    return crypto.md5.convert(utf8.encode(input)).toString();
  }

  static String _sortAndSerializeQuery(Map<String, dynamic>? params) {
    if (params == null || params.isEmpty) return '';
    final keys = params.keys.toList()..sort();
    return keys
        .map((k) => '$k=${Uri.encodeComponent(params[k].toString())}')
        .join('&');
  }

  /// 探测所有候选链路（用于「FN Connect」设置页完整展示）
  ///
  /// 与 [probe] 不同，此方法会探测*所有*候选地址并返回完整结果列表，
  /// 同时返回优先选中的可用连接：P2P、普通直连、中继。
  ///
  /// 返回一个元组：(所有候选结果列表, 首个成功的 [ConnectionProbeResult] 或 null)
  Future<
    ({
      List<ProbeCandidateResult> candidates,
      ConnectionProbeResult? firstSuccess,
    })
  >
  probeAllCandidates({
    required String fnId,
    List<ProbeCandidateGroup>? order,
    bool forceDisabledGroups = false,
    bool forceP2p = false,
    bool manual = false,
    bool preserveP2pConnection = false,
    FutureOr<void> Function(ProbeCandidateResult result)? onCandidateCompleted,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
  }) async {
    if (isProbing.value) {
      throw Exception('探测正在进行中，请等待完成');
    }

    manualProbeInProgress = manual;
    DebugLogService.instance.add('[FnProbe] 开始全量候选诊断: fnId=$fnId, manual=$manual, forceP2p=$forceP2p, forceDisabledGroups=$forceDisabledGroups');
    isProbing.value = true;
    _cancelToken = CancelToken();

    final p2p = P2pConnectService.instance;
    final p2pWasConnected = p2p.connectedFnId == fnId && p2p.localUrl != null;
    var shouldKeepP2p = p2pWasConnected;
    try {
      final params = await _getFnConnectionParams(fnId, _cancelToken!);
      final probeOrder = forceDisabledGroups
          ? order ?? AppFnConnectionSettings.connectionOrder.value
          : effectiveOrder(
              order ?? AppFnConnectionSettings.connectionOrder.value,
            );
      final candidates = buildProbeCandidateSpecs(
        fnId: fnId,
        params: params,
        order: probeOrder,
      );

      // 并行探测所有候选。每条链路完成后立即更新诊断结果，并在发现更优
      // 可用链路时立即应用；不再等最慢的 P2P/中继超时后才切换连接。
      // bestIndex 按候选优先级单调递减，低优先级先成功可先恢复连接，
      // 更高优先级随后成功时再升级，行为与自动重连保持一致。
      var bestIndex = candidates.length;
      Future<void> selectionQueue = Future<void>.value();
      final results = await Future.wait(
        candidates.asMap().entries.map((entry) async {
          final index = entry.key;
          final candidate = entry.value;
          final result = await _tryAddressWithDetail(
            candidate,
            _cancelToken!,
            forceP2p: forceP2p,
          );
          DebugLogService.instance.add('[FnProbe] 全量诊断候选完成: ${result.description}, reachable=${result.isReachable}, error=${result.error}');
          await onCandidateCompleted?.call(result);

          if (result.isReachable && index < bestIndex) {
            bestIndex = index;
            final route = _connectionResult(result, candidates);
            selectionQueue = selectionQueue.then((_) async {
              if (_cancelToken?.isCancelled ?? true) return;
              await onRouteSelected?.call(route);
            });
          }
          return result;
        }),
      );
      await selectionQueue;

      final selected = selectProbeCandidateAfterTest(
        results: results,
        order: probeOrder,
        currentAddress: AppFnConnectionSettings.currentConnectionUrl.value,
      );
      final fallback =
          results
              .where(
                (result) =>
                    result.isReachable &&
                    result.group != ProbeCandidateGroup.p2p &&
                    result.group != ProbeCandidateGroup.relay,
              )
              .firstOrNull ??
          results
              .where(
                (result) =>
                    result.isReachable &&
                    result.group == ProbeCandidateGroup.relay,
              )
              .firstOrNull;
      final configuredFallback = _p2pFallback(candidates);
      final firstSuccess = selected == null
          ? null
          : ConnectionProbeResult(
              serverUrl: selected.address,
              probeMethod: selected.description,
              isRelay: selected.isRelay,
              isP2p: selected.group == ProbeCandidateGroup.p2p,
              fallbackUrl: fallback?.address ?? configuredFallback?.address,
              fallbackIsRelay:
                  fallback?.isRelay ?? configuredFallback?.relayMode ?? false,
            );
      if (selected?.group == ProbeCandidateGroup.p2p) shouldKeepP2p = true;

      return (candidates: results, firstSuccess: firstSuccess);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        throw Exception('探测已取消');
      }
      throw Exception('连接探测失败：${_dioErrorMessage(e)}');
    } finally {
      if (!shouldKeepP2p && !preserveP2pConnection) {
        await p2p.stop(preserveDiagnostics: true);
      }
      DebugLogService.instance.add('[FnProbe] 全量候选诊断结束');
      manualProbeInProgress = false;
      isProbing.value = false;
      _cancelToken = null;
    }
  }

  /// 并发探测所有候选，按用户优先级取「首个已确认可达」的链路，支持早停。
  ///
  /// [candidates] 须按优先级分组排列；同一 [ProbeCandidateGroup] 内的地址
  /// 和协议属于同一优先级，不以候选索引区分组内优先级。返回
  /// [ProbeBestReachableResult]：
  /// - [ProbeBestReachableResult.best] 为优先级最高且已确认可达的候选；
  ///   全部不可达时为 null。
  /// - [ProbeBestReachableResult.decided] 为返回时已得出结论的候选结果：
  ///   成功时为早停后的部分列表；全部失败时等于全部候选（供调用方构建中文
  ///   失败摘要）。
  ///
  /// 不变量：
  /// 1. 不牺牲优先级：仍有更高优先级组或当前最佳组内候选未出结果时绝不返回；
  ///    同组首个成功立即应用，组内其余候选继续完成，不重复应用。
  /// 2. 不慢于全量等待：返回时刻 ≤ 所有候选探测完成时刻。
  /// 3. 取消优先：任一探测以 cancel 失败（[DioException] 穿透）或 token
  ///    已取消时，立即向上传播，由调用方映射为 `Exception('探测已取消')`。
  Future<ProbeBestReachableResult> _probeBestReachable(
    List<ProbeCandidateSpec> candidates,
    CancelToken cancelToken, {
    Future<ProbeCandidateResult> Function(ProbeCandidateSpec, CancelToken)?
    probe,
    Duration Function(bool isRelay)? timeoutOverride,
    Future<void> Function(ProbeCandidateResult candidate, int index)?
    onBestChanged,
  }) async {
    final probeBatchStartedAt = DateTime.now();
    _logProbeTiming(
      '并发探测批次开始: count=${candidates.length}, candidates=${candidates.map((c) => c.description).join(' | ')}',
    );
    final pickTimeout = timeoutOverride ?? fnProbeTimeout;
    final doProbe =
        probe ??
        (ProbeCandidateSpec c, CancelToken token) =>
            _tryAddressWithDetail(c, token, timeoutOverride: pickTimeout);
    if (candidates.isEmpty) {
      return (best: null, bestIndex: null, decided: <ProbeCandidateResult>[]);
    }

    // 同一分组中的多个地址/协议属于同一优先级。只有在该组所有候选
    // 均已返回后，才允许结束批次；组内首个成功立即应用，但不取消其余地址。
    final groupRanks = <ProbeCandidateGroup, int>{};
    for (var i = 0; i < candidates.length; i++) {
      groupRanks.putIfAbsent(candidates[i].group, () => i);
    }

    final candidateTokens = <int, CancelToken>{};
    final pending = <int, Future<(int, ProbeCandidateResult)>>{};
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      final candidateToken = CancelToken();
      candidateTokens[i] = candidateToken;
      cancelToken.whenCancel.then((error) {
        if (!candidateToken.isCancelled) candidateToken.cancel(error);
      });
      final future = doProbe(candidate, candidateToken);
      final index = i;
      pending[i] = future.then((r) {
        _logProbeTiming(
          '候选结果到达: index=$index, group=${candidate.group.name}, '
          'candidate=${candidate.description}, reachable=${r.isReachable}, '
          'elapsed=${DateTime.now().difference(probeBatchStartedAt).inMilliseconds}ms',
        );
        return (index, r);
      });
    }

    ProbeCandidateResult? best;
    int? bestIndex;
    int? bestGroupRank;
    final decided = <ProbeCandidateResult>[];
    final selectedGroups = <ProbeCandidateGroup>{};
    var callbackChain = Future<void>.value();

    Future<void> flushCallbacks() => callbackChain;

    while (pending.isNotEmpty) {
      final (idx, r) = await Future.any(pending.values);
      pending.remove(idx);
      decided.add(r);

      if (cancelToken.isCancelled) throw Exception('探测已取消');

      final candidate = candidates[idx];
      final group = candidate.group;
      final groupRank = groupRanks[group]!;

      // 每个优先级组只应用一次：组内哪个地址先成功就先用哪个，
      // 同组后续成功只记录结果，不重复触发线路切换。
      if (r.isReachable && selectedGroups.add(group) &&
          (bestGroupRank == null || groupRank < bestGroupRank)) {
        bestGroupRank = groupRank;
        best = r;
        bestIndex = idx;
        _logProbeDiagnostic(
          '[FnProbe] 当前最佳线路更新: group=${group.name}, priority=${groupRank + 1}, ${r.description}',
        );
        final callback = onBestChanged;
        if (callback != null) {
          callbackChain = callbackChain.then((_) async {
            if (cancelToken.isCancelled) return;
            final callbackStartedAt = DateTime.now();
            _logProbeTiming(
              '线路应用回调开始: index=$idx, group=${group.name}, candidate=${r.description}, '
              'elapsedFromBatchStart=${DateTime.now().difference(probeBatchStartedAt).inMilliseconds}ms',
            );
            await callback(r, idx);
            _logProbeTiming(
              '线路应用回调结束: index=$idx, group=${group.name}, candidate=${r.description}, '
              'callbackElapsed=${DateTime.now().difference(callbackStartedAt).inMilliseconds}ms, '
              'elapsedFromBatchStart=${DateTime.now().difference(probeBatchStartedAt).inMilliseconds}ms',
            );
          }).catchError((Object error, StackTrace stackTrace) {
            _logProbeDiagnostic(
              '[FnProbe] 应用候选线路回调失败: ${r.description}, error=$error',
            );
          });
        }
      }

      // 只有当前最佳组及所有更高优先级组均已完成，才能早停。
      // 同组剩余地址必须自然完成；只取消严格低优先级组的请求。
      final bestRank = bestGroupRank;
      if (bestRank != null) {
        final hasPendingSameOrHigher = pending.keys.any((pendingIndex) {
          final pendingRank = groupRanks[candidates[pendingIndex].group]!;
          return pendingRank <= bestRank;
        });
        if (!hasPendingSameOrHigher) {
          if (cancelToken.isCancelled) throw Exception('探测已取消');
          for (final pendingIndex in pending.keys.toList()) {
            candidateTokens[pendingIndex]?.cancel('已确定优先级最高的可用线路');
          }
          await flushCallbacks();
          if (cancelToken.isCancelled) throw Exception('探测已取消');
          _logProbeTiming(
            '并发探测早停返回: bestIndex=$bestIndex, bestGroupRank=$bestRank, '
            'best=${best?.description}, decided=${decided.length}/${candidates.length}, '
            'totalElapsed=${DateTime.now().difference(probeBatchStartedAt).inMilliseconds}ms',
          );
          return (best: best, bestIndex: bestIndex, decided: decided);
        }
      }
    }

    await flushCallbacks();
    if (cancelToken.isCancelled) throw Exception('探测已取消');
    _logProbeTiming(
      '并发探测全部结束: best=${best?.description}, bestIndex=$bestIndex, '
      'decided=${decided.length}/${candidates.length}, '
      'totalElapsed=${DateTime.now().difference(probeBatchStartedAt).inMilliseconds}ms',
    );
    return (best: best, bestIndex: bestIndex, decided: decided);
  }

  /// 测试专用：注入逐候选探测函数，确定性复现「早停 + 优先级」竞态。
  ///
  /// 生产代码走 [_probeBestReachable] 默认的 [_tryAddressWithDetail]。
  @visibleForTesting
  Future<ProbeBestReachableResult> probeBestReachableForTest({
    required List<ProbeCandidateSpec> candidates,
    required CancelToken cancelToken,
    required Future<ProbeCandidateResult> Function(
      ProbeCandidateSpec,
      CancelToken,
    )
    probe,
    Future<void> Function(ProbeCandidateResult candidate, int index)?
    onBestChanged,
  }) {
    return _probeBestReachable(
      candidates,
      cancelToken,
      probe: probe,
      onBestChanged: onBestChanged,
    );
  }

  ConnectionProbeResult _connectionResult(
    ProbeCandidateResult candidate,
    List<ProbeCandidateSpec> candidates,
  ) {
    final fallback = _p2pFallback(candidates);
    return ConnectionProbeResult(
      serverUrl: candidate.address,
      probeMethod: candidate.description,
      isRelay: candidate.isRelay,
      isP2p: candidate.group == ProbeCandidateGroup.p2p,
      fallbackUrl: fallback?.address,
      fallbackIsRelay: fallback?.relayMode ?? false,
    );
  }

  /// 普通线路与 P2P 独立调度：普通线路不等待慢速 P2P 建连。
  ///
  /// 普通线路成功后立即返回；只有 P2P 在用户配置中排在当前普通线路之前，
  /// 才保留 P2P 后台任务并允许升级。普通线路全部失败时才等待 P2P 兜底。
  Future<ConnectionProbeResult> _hierarchicalProbe(
    String fnId,
    FnConnectionParams params, {
    required CancelToken cancelToken,
    required List<ProbeCandidateGroup> order,
    Future<void> Function(ConnectionProbeResult result)? onRouteSelected,
  }) async {
    final candidates = buildProbeCandidateSpecs(
      fnId: fnId,
      params: params,
      order: effectiveOrder(order),
    );
    final ordinaryCandidates = candidates
        .where((candidate) => candidate.group != ProbeCandidateGroup.p2p)
        .toList();
    final p2pCandidate = candidates
        .where((candidate) => candidate.group == ProbeCandidateGroup.p2p)
        .firstOrNull;

    // P2P 使用独立 token，与普通线路的前台探测生命周期隔离。
    CancelToken? p2pToken;
    Future<ProbeCandidateResult>? p2pFuture;
    if (p2pCandidate != null) {
      p2pToken = CancelToken();
      _p2pProbeCancelToken = p2pToken;
      DebugLogService.instance.add(
        '[FnProbe] P2P 独立探测启动: priority=${candidates.indexOf(p2pCandidate) + 1}, 不阻塞普通线路',
      );
      p2pFuture = _tryAddressWithDetail(p2pCandidate, p2pToken);
      _p2pProbeFuture = p2pFuture;
    }

    late final ProbeBestReachableResult ordinaryResult;
    try {
      ordinaryResult = await _probeBestReachable(
        ordinaryCandidates,
        cancelToken,
        onBestChanged: (candidate, index) async {
          final result = _connectionResult(candidate, candidates);
          DebugLogService.instance.add(
            '[FnProbe] 普通线路阶段选中候选: ${candidate.description}, priority=${candidates.indexWhere((spec) => spec.address == candidate.address) + 1}',
          );
          await onRouteSelected?.call(result);
        },
      );
    } catch (_) {
      p2pToken?.cancel('普通线路探测中断');
      if (p2pFuture != null) {
        try {
          await p2pFuture;
        } catch (_) {
          // 等待 P2P 的取消清理结束。
        }
      }
      rethrow;
    }

    if (cancelToken.isCancelled) {
      p2pToken?.cancel('普通探测已取消');
      if (p2pFuture != null) {
        try {
          await p2pFuture;
        } catch (_) {
          // 等待 P2P 的取消清理结束。
        }
      }
      throw Exception('探测已取消');
    }

    final ordinaryBest = ordinaryResult.best;
    if (ordinaryBest != null) {
      final ordinaryOriginalIndex = candidates.indexOf(
        ordinaryCandidates[ordinaryResult.bestIndex!],
      );
      if (p2pFuture != null && p2pToken != null) {
        final p2pOriginalIndex = candidates.indexOf(p2pCandidate!);
        final token = p2pToken;
        if (shouldUpgradeToP2p(
          p2pIndex: p2pOriginalIndex,
          currentIndex: ordinaryOriginalIndex,
        )) {
          // 只有 P2P 排在当前普通线路之前，才允许它成功后升级。
          unawaited(
            p2pFuture
                .then<void>((result) async {
                  if (token.isCancelled || !result.isReachable) return;
                  final route = _connectionResult(result, candidates);
                  DebugLogService.instance.add(
                    '[FnProbe] 更高优先级 P2P 后台探测成功，自动升级当前连接: ${result.description}',
                  );
                  await onRouteSelected?.call(route);
                }, onError: (Object error, StackTrace stackTrace) {
                  DebugLogService.instance.add('[FnProbe] P2P 后台探测结束: $error');
                })
                .whenComplete(() {
                  if (identical(_p2pProbeCancelToken, token)) {
                    _p2pProbeCancelToken = null;
                    _p2pProbeFuture = null;
                  }
                }),
          );
        } else {
          // 当前普通线路优先级更高，立即断开 P2P，不保留空闲连接。
          token.cancel('当前普通线路优先级高于 P2P');
          await P2pConnectService.instance.stop(
            preserveDiagnostics: true,
          );
          try {
            await p2pFuture;
          } catch (_) {
            // 等待 P2P 取消清理完成。
          }
          if (identical(_p2pProbeCancelToken, token)) {
            _p2pProbeCancelToken = null;
            _p2pProbeFuture = null;
          }
        }
      }

      DebugLogService.instance.add(
        '[FnProbe] 普通线路探测完成，立即返回: best=${ordinaryBest.description}, priority=${ordinaryOriginalIndex + 1}',
      );
      return _connectionResult(ordinaryBest, candidates);
    }

    // 普通线路全部失败时，才等待独立 P2P 流程作为兜底。
    ProbeCandidateResult? p2pResult;
    if (p2pFuture != null) {
      DebugLogService.instance.add('[FnProbe] 普通线路全部失败，等待 P2P 兜底结果');
      try {
        p2pResult = await p2pFuture;
      } finally {
        if (identical(_p2pProbeCancelToken, p2pToken)) {
          _p2pProbeCancelToken = null;
          _p2pProbeFuture = null;
        }
      }
      if (cancelToken.isCancelled) {
        await P2pConnectService.instance.stop(preserveDiagnostics: true);
        throw Exception('探测已取消');
      }
      if (p2pResult.isReachable) {
        final result = _connectionResult(p2pResult, candidates);
        await onRouteSelected?.call(result);
        DebugLogService.instance.add('[FnProbe] P2P 兜底成功: ${result.serverUrl}');
        return result;
      }
    }

    final failures = <ProbeCandidateResult>[
      ...ordinaryResult.decided,
      if (p2pResult != null) p2pResult,
    ];
    final reasons = <String>[
      for (final r in failures)
        if (!r.isReachable && r.error != null && r.error!.isNotEmpty)
          r.error!.replaceFirst(RegExp(r'^连接失败：'), ''),
    ];
    final distinct = reasons.toSet().toList();
    final detail = distinct.length <= 2
        ? distinct.join('；')
        : '${distinct.take(2).join('；')} 等 ${distinct.length} 种原因';
    final summary = detail.isNotEmpty
        ? '所有链路均无法连接：$detail。请检查网络、端口或稍后重试。'
        : '所有链路均无法连接，请检查网络或稍后重试。';
    DebugLogService.instance.add('[FnProbe] 普通线路与 P2P 均不可用: $summary');
    throw Exception(summary);
  }

  Future<ProbeCandidateResult> _tryP2pCandidate(
    ProbeCandidateSpec candidate,
    CancelToken cancelToken, {
    required bool force,
  }) async {
    final service = P2pConnectService.instance;
    try {
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      final fnId = candidate.address.substring('fnp2p://'.length);
      _logP2pDiagnostic('[FnProbe] P2P 建连请求开始: fnId=$fnId, force=$force');
      final url = await Future.any([
        service
            .connect(fnId, force: force)
            .timeout(
              kFnP2pConnectTimeout,
              onTimeout: () => throw TimeoutException('P2P 连接超时'),
            ),
        cancelToken.whenCancel.then<String>((error) => throw error),
      ]);
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      _logP2pDiagnostic('[FnProbe] P2P 底层连接已建立: fnId=$fnId, localUrl=$url，开始验证数据通道');
      final result = await _tryAddressWithDetail(
        ProbeCandidateSpec(
          address: url,
          description: candidate.description,
          group: ProbeCandidateGroup.p2p,
        ),
        cancelToken,
      );
      if (!result.isReachable) {
        await service.stop(
          preserveDiagnostics: true,
          failureMessage: result.error ?? 'P2P 数据通道无法连接',
        );
      }
      return result;
    } catch (e) {
      await service.refreshStatus();
      if (cancelToken.isCancelled) {
        await service.stop(preserveDiagnostics: true);
        throw cancelToken.cancelError!;
      }
      final rawMessage = e is StateError ? e.message : e.toString();
      final message = rawMessage.toString().replaceFirst(
        RegExp(r'^P2P:\s*'),
        '',
      );
      _logP2pDiagnostic(
        '[FnProbe] P2P 建连失败: fnId=${candidate.address.substring('fnp2p://'.length)}, error=$message, stage=${service.diagnostics.value.stage}',
      );
      await service.stop(preserveDiagnostics: true, failureMessage: message);
      return ProbeCandidateResult(
        address: candidate.address,
        description: candidate.description,
        group: candidate.group,
        isReachable: false,
        error: 'P2P：$message',
      );
    }
  }

  ProbeCandidateSpec? _p2pFallback(List<ProbeCandidateSpec> candidates) {
    final fallback = candidates
        .where((candidate) => candidate.group != ProbeCandidateGroup.p2p)
        .firstOrNull;
    if (fallback != null) return fallback;
    final p2p = candidates
        .where((candidate) => candidate.group == ProbeCandidateGroup.p2p)
        .firstOrNull;
    if (p2p == null) return null;
    final fnId = p2p.address.substring('fnp2p://'.length);
    final domain = fnId.endsWith('.5ddd.com') ? fnId : '$fnId.5ddd.com';
    return ProbeCandidateSpec(
      address: 'https://$domain',
      description: 'HTTPS ($domain)',
      group: ProbeCandidateGroup.relay,
      relayMode: true,
    );
  }

  /// 探测单条链路并返回探测结果详情
  Future<ProbeCandidateResult> _tryAddressWithDetail(
    ProbeCandidateSpec candidate,
    CancelToken cancelToken, {
    Duration Function(bool isRelay)? timeoutOverride,
    bool forceP2p = false,
  }) async {
    if (candidate.address.startsWith('fnp2p://')) {
      return _tryP2pCandidate(candidate, cancelToken, force: forceP2p);
    }
    // 中继/域名候选链路更长（CDN 转发 + TLS 重建），放宽超时避免误判
    final timeout = (timeoutOverride ?? fnProbeTimeout)(candidate.relayMode);
    final start = DateTime.now();
    _logProbeTiming(
      '候选请求发起: group=${candidate.group.name}, candidate=${candidate.description}, '
      'address=${candidate.address}, timeout=${timeout.inMilliseconds}ms',
    );
    _logProbeDiagnostic('[FnProbe] 候选线路探测开始: ${candidate.description}, address=${candidate.address}, timeout=${timeout.inMilliseconds}ms, relay=${candidate.relayMode}');
    // 已登录时探测携带当前 token：候选须通过鉴权才算「可用」，排除 TCP 可达
    // 但 token 被拒的链路（如与当前登录凭据不匹配的服务器 IP → INVALID TOKEN）。
    final token = FeiNiuApiClient.instance.token;
    final authChecked = token.isNotEmpty;
    try {
      final options = Options(
        connectTimeout: timeout,
        receiveTimeout: timeout,
        sendTimeout: timeout,
        followRedirects: false,
        validateStatus: (_) => true,
        // 注意：中继与鉴权都要走 Cookie，且 relay 必须带上 mode=relay，
        // 不能拆成两个 'Cookie' 键（map 字面量后者覆盖前者）——
        // 否则中继链路鉴权会丢 mode=relay 被服务器误判。
        headers: {
          if (authChecked)
            'Cookie': candidate.relayMode
                ? 'music-token=$token; mode=relay'
                : 'music-token=$token'
          else if (candidate.relayMode)
            'Cookie': 'mode=relay',
        },
      );

      // 已登录：打一个轻量鉴权接口（track/list 不产生副作用）验证 token 是否
      // 被该地址接受；未登录则探测根路径（仅 TCP 可达性）。
      final probePath = authChecked ? '/music/api/v1/track/list' : '';
      final response = await _probeDio.getUri(
        Uri.parse(candidate.address + probePath),
        options: options,
        cancelToken: cancelToken,
      );

      if (!fnProbeResponseUsable(response, authChecked: authChecked)) {
        _logProbeDiagnostic('[FnProbe] 候选线路不可用: ${candidate.description}, status=${response.statusCode}, elapsed=${DateTime.now().difference(start).inMilliseconds}ms');
        // HTTP 被服务器强制跳转 HTTPS：HTTP 链路跟随重定向会丢 Cookie，
        // 资源请求必然失败，给出明确文案（区别于「token 未被接受」）。
        final redirectTarget = fnHttpToHttpsRedirectTarget(response);
        if (kDebugMode) {
          debugPrint(
            '[FnProbe] Probe REJECTED ${candidate.description} in '
            '${DateTime.now().difference(start).inMilliseconds}ms '
            '(status ${response.statusCode}): '
            '${redirectTarget != null ? '强制跳转 HTTPS ($redirectTarget)' : 'token 未被该地址接受'}',
          );
        }
        return ProbeCandidateResult(
          address: candidate.address,
          description: candidate.description,
          group: candidate.group,
          ipLabel: candidate.ipLabel,
          isRelay: candidate.relayMode,
          isReachable: false,
          error: redirectTarget != null
              ? '服务器强制跳转 HTTPS，HTTP 端口不可直连'
              : '连接可用但登录校验失败（token 未被该地址接受）',
        );
      }

      _logProbeDiagnostic('[FnProbe] 候选线路可用: ${candidate.description}, status=${response.statusCode}, elapsed=${DateTime.now().difference(start).inMilliseconds}ms');
      return ProbeCandidateResult(
        address: candidate.address,
        description: candidate.description,
        group: candidate.group,
        ipLabel: candidate.ipLabel,
        isRelay: candidate.relayMode,
        isReachable: true,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        _logProbeDiagnostic('[FnProbe] 候选线路探测被取消: ${candidate.description}');
        rethrow;
      }
      _logProbeDiagnostic('[FnProbe] 候选线路探测失败: ${candidate.description}, elapsed=${DateTime.now().difference(start).inMilliseconds}ms, error=${_dioErrorMessage(e)}');
      if (kDebugMode) {
        debugPrint(
          '[FnProbe] Probe FAILED ${candidate.description} in '
          '${DateTime.now().difference(start).inMilliseconds}ms: '
          '${_dioErrorMessage(e)}',
        );
      }
      return ProbeCandidateResult(
        address: candidate.address,
        description: candidate.description,
        group: candidate.group,
        ipLabel: candidate.ipLabel,
        isRelay: candidate.relayMode,
        isReachable: false,
        error: _dioErrorMessage(e),
      );
    } catch (e) {
      final elapsed = DateTime.now().difference(start).inMilliseconds;
      _logProbeDiagnostic(
        '[FnProbe] 候选线路探测异常: ${candidate.description}, '
        'elapsed=${elapsed}ms, error=$e',
      );
      return ProbeCandidateResult(
        address: candidate.address,
        description: candidate.description,
        group: candidate.group,
        ipLabel: candidate.ipLabel,
        isRelay: candidate.relayMode,
        isReachable: false,
        error: e.toString(),
      );
    }
  }

  /// 把 [DioException] 映射为可读的中文错误描述。
  ///
  /// [target] 可选：探测目标地址（如 `http://192.168.11.200:5666`）。仅在没有
  /// 其它上下文展示地址时才传（如登录页全量失败摘要），设置页候选链路不传——
  /// 该页的标题已含 IP 与端口，再附会重复。
  String _dioErrorMessage(DioException e, {String? target}) {
    final targetPart = (target != null && target.isNotEmpty) ? '（$target）' : '';
    // 底层已解析出具体原因（如「连接被拒绝（端口不通或服务未启动）」
    // 「连接超时（端口无响应）」）时，直接作为完整文案返回，不再前置
    // 「连接失败」「连接超时」等类型词，避免「连接失败：连接被拒绝…」这类重复。
    // badResponse / badCertificate / cancel 属于 HTTP/协议层，走各自专属文案。
    final detail = _extractConnectionDetail(e);
    if (detail.isNotEmpty) {
      switch (e.type) {
        case DioExceptionType.badResponse:
        case DioExceptionType.badCertificate:
        case DioExceptionType.cancel:
          break;
        default:
          return '$targetPart$detail';
      }
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        return '连接超时$targetPart';
      case DioExceptionType.receiveTimeout:
        return '响应超时$targetPart';
      case DioExceptionType.sendTimeout:
        return '发送超时$targetPart';
      case DioExceptionType.connectionError:
        return '连接失败$targetPart';
      case DioExceptionType.badResponse:
        return '服务器返回错误 (${e.response?.statusCode})$targetPart';
      case DioExceptionType.badCertificate:
        return '证书校验失败$targetPart';
      case DioExceptionType.cancel:
        return '请求已取消';
      default:
        return e.message ?? '未知网络错误';
    }
  }

  /// 从 [DioException] 提取底层连接错误的具体原因（端口/拒绝/超时/DNS/TLS）。
  ///
  /// 优先用 [DioException.error]（通常是 [io.SocketException]，其 toString 含
  /// "Connection refused" / errno / address / port），否则回退解析 dio 封装的
  /// [DioException.message]。无更具体信息时返回空串（调用方不追加）。
  String _extractConnectionDetail(DioException e) {
    if (e.error != null) {
      final detail = _describeConnectionError(e.error!);
      if (detail.isNotEmpty) return detail;
    }
    final msg = e.message ?? '';
    if (msg.isNotEmpty) {
      final detail = _describeConnectionError(msg);
      if (detail.isNotEmpty) return detail;
    }
    return '';
  }

  /// 识别单个错误对象/文本描述的具体连接失败原因。
  String _describeConnectionError(Object err) {
    final text = err.toString();
    final lower = text.toLowerCase();
    if (lower.contains('connection refused') ||
        lower.contains('econnrefused') ||
        lower.contains('10061')) {
      return '连接被拒绝（端口不通或服务未启动）';
    }
    if (lower.contains('timed out') || lower.contains('timeout')) {
      return '连接超时（端口无响应）';
    }
    if (lower.contains('network is unreachable') ||
        lower.contains('network unreachable') ||
        lower.contains('ehostunreach') ||
        lower.contains('enetunreach')) {
      return '网络不可达（目标主机不在当前网络）';
    }
    if (lower.contains('host not found') ||
        lower.contains('cannot resolve') ||
        lower.contains('failed to resolve') ||
        lower.contains('name or service not known')) {
      return '无法解析主机（DNS）';
    }
    if (lower.contains('handshake') || lower.contains('certificate')) {
      return 'TLS 握手失败（证书或 HTTPS 端口异常）';
    }
    return '';
  }
}
