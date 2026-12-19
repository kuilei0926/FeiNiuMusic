import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../state/settings_fn_state.dart';
import 'p2p_runtime.dart';

/// One protocol engine on all platforms; only its host bridge differs.
class P2pConnectService {
  static const int maxAutomaticAttemptsPerFnId = 3;
  static const int maxReconnectAttemptsAfterConnect = 5;

  P2pConnectService({P2pRuntime? runtime})
    : _runtime = runtime ?? P2pRuntime.create();
  static final instance = P2pConnectService();
  final P2pRuntime _runtime;
  final ValueNotifier<String> state = ValueNotifier('stopped');
  final ValueNotifier<P2pRuntimeStatus> diagnostics = ValueNotifier(
    const P2pRuntimeStatus(),
  );
  Future<String>? _connecting;
  Future<P2pRuntimeStatus?>? _refreshing;
  String? _fnId;
  String? _url;
  int _generation = 0;
  bool _preserveDiagnostics = false;
  final Map<String, int> _automaticFailures = {};

  Future<bool> isSupported() async => !kIsWeb && await _runtime.isSupported();
  bool ownsUrl(String value) {
    final current = _url;
    if (current == null) return false;
    final currentUri = Uri.tryParse(current);
    final valueUri = Uri.tryParse(value);
    return currentUri != null &&
        valueUri != null &&
        currentUri.scheme == valueUri.scheme &&
        currentUri.host == valueUri.host &&
        currentUri.port == valueUri.port;
  }

  String? get connectedFnId => _fnId;
  // The local listener may be ready before NAT punching completes. Never expose
  // its proxy URL until the runtime confirms an established peer connection.
  String? get localUrl =>
      state.value == 'connected' && diagnostics.value.connected ? _url : null;
  int automaticAttemptsRemaining(String fnId) =>
      (maxAutomaticAttemptsPerFnId - (_automaticFailures[fnId] ?? 0))
          .clamp(0, maxAutomaticAttemptsPerFnId)
          .toInt();

  Future<String> connect(String fnId, {bool force = false}) {
    if (_fnId == fnId) {
      if (_connecting != null) return _connecting!;
      if (_url != null) return Future.value(_url!);
    }
    if (force) {
      _automaticFailures.remove(fnId);
    } else if (automaticAttemptsRemaining(fnId) == 0) {
      return Future.error(StateError('P2P 自动探测已暂停；手动探测可重新尝试'));
    }
    final generation = ++_generation;
    _preserveDiagnostics = false;
    _fnId = fnId;
    _url = null;
    state.value = 'connecting';
    diagnostics.value = const P2pRuntimeStatus(stage: 'connecting');
    final future = _start(fnId, generation);
    _connecting = future;
    return future;
  }

  Future<String> _start(String fnId, int generation) async {
    try {
      await _runtime.stop();
      if (generation != _generation) throw StateError('P2P 连接已取消');
      if (!await isSupported()) throw UnsupportedError('当前平台未包含 P2P 核心');
      if (generation != _generation) throw StateError('P2P 连接已取消');
      await AppFnConnectionSettings.ensureLoaded();
      final url = await _runtime.start(
        fnId,
        allowLanAccess: AppFnConnectionSettings.p2pAllowLanAccess.value,
      );
      if (generation != _generation) throw StateError('P2P 连接已取消');

      // Starting the local HTTP listener is not equivalent to a successful
      // peer connection. Wait for an explicit connected status before exposing
      // the proxy URL to the rest of the app.
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      P2pRuntimeStatus? status;
      while (DateTime.now().isBefore(deadline)) {
        if (generation != _generation) {
          throw StateError('P2P 连接已取消');
        }
        status = await _runtime.status();
        if (generation != _generation) {
          throw StateError('P2P 连接已取消');
        }
        if (status != null) {
          diagnostics.value = status;
          if (status.stage == 'failed') {
            throw P2pStartException(
              status.error ?? 'P2P 直连建立失败',
              status: status,
            );
          }
          if (status.connected) break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (status?.connected != true) {
        throw P2pStartException(
          status?.error ?? 'P2P 直连建立超时',
          status: status ?? diagnostics.value,
        );
      }
      _url = url;
      state.value = 'connected';
      return url;
    } catch (error) {
      if (generation == _generation) {
        _recordAutomaticFailure(fnId);
        _fnId = null;
        _url = null;
        _preserveDiagnostics = true;
        state.value = 'failed';
        final message = error is P2pStartException
            ? error.message
            : error.toString().replaceFirst('Bad state: ', '');
        diagnostics.value = error is P2pStartException && error.status != null
            ? error.status!.copyWith(
                connected: false,
                stage: 'failed',
                error: message,
              )
            : P2pRuntimeStatus(stage: 'failed', error: message);
        await _runtime.stop();
      }
      rethrow;
    } finally {
      if (generation == _generation) _connecting = null;
    }
  }

  Future<P2pRuntimeStatus?> refreshStatus({bool force = false}) async {
    final refreshing = _refreshing;
    if (refreshing != null) {
      if (!force) return refreshing;
      await refreshing;
    }
    final future = _readStatus();
    _refreshing = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshing, future)) _refreshing = null;
    }
  }

  Future<P2pRuntimeStatus?> _readStatus() async {
    final generation = _generation;
    try {
      final status = await _runtime.status();
      if (generation != _generation || _preserveDiagnostics) return status;
      if (status == null) return null;
      diagnostics.value = status;
      if (status.stage == 'failed') {
        state.value = 'failed';
        _url = null;
        _preserveDiagnostics = true;
      } else if (status.connected) {
        state.value = 'connected';
      } else if (status.stage == 'reconnecting') {
        state.value = 'reconnecting';
      } else if (const {
        'connecting',
        'visit/info',
        'assisted_addrs_fallback',
        'assisted_addrs_unavailable',
        'stun',
        'quic',
        'login',
        'nat_hole_resp',
        'hole_ok',
        'peer_quic',
        'peer_http',
      }.contains(status.stage)) {
        state.value = 'connecting';
      }
      return status;
    } catch (error) {
      if (generation != _generation || _preserveDiagnostics) return null;
      diagnostics.value = diagnostics.value.copyWith(
        error: error.toString().replaceFirst('Bad state: ', ''),
      );
      return null;
    }
  }

  void _recordAutomaticFailure(String fnId) {
    _automaticFailures[fnId] = ((_automaticFailures[fnId] ?? 0) + 1)
        .clamp(0, maxAutomaticAttemptsPerFnId)
        .toInt();
  }

  Future<void> stop({
    bool preserveDiagnostics = false,
    String? failureMessage,
  }) async {
    final generation = ++_generation;
    _preserveDiagnostics = preserveDiagnostics;
    final failedFnId = _fnId;
    final wasFailed =
        state.value == 'failed' || diagnostics.value.stage == 'failed';
    if (!wasFailed && failureMessage != null && failedFnId != null) {
      _recordAutomaticFailure(failedFnId);
    }
    _fnId = null;
    _url = null;
    _connecting = null;
    _refreshing = null;
    state.value = 'stopped';
    final previousDiagnostics = diagnostics.value;
    try {
      await _runtime.stop();
    } catch (e) {
      if (kDebugMode) debugPrint('[P2P] Stop failed: $e');
    }
    if (generation != _generation) return;
    diagnostics.value = preserveDiagnostics
        ? previousDiagnostics.copyWith(
            connected: false,
            error: wasFailed ? previousDiagnostics.error : failureMessage,
            events:
                !wasFailed &&
                    failureMessage != null &&
                    failureMessage.isNotEmpty
                ? [
                    ...previousDiagnostics.events,
                    P2pRuntimeEvent(
                      at: DateTime.now().toUtc().toIso8601String(),
                      stage: 'failed',
                      message: failureMessage,
                    ),
                  ]
                : null,
            stage:
                wasFailed ||
                    (failureMessage?.isNotEmpty ?? false) ||
                    previousDiagnostics.stage == 'failed' ||
                    (previousDiagnostics.error?.isNotEmpty ?? false)
                ? 'failed'
                : 'stopped',
          )
        : const P2pRuntimeStatus();
  }
}
