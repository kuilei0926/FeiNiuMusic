import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/p2p/p2p_connect_service.dart';
import 'package:feiniu_music/app/services/p2p/p2p_runtime.dart';
import 'package:feiniu_music/app/state/settings_fn_state.dart';

const _url = 'http://127.0.0.1:5666';
const _connecting = P2pRuntimeStatus(stage: 'nat_hole_resp', url: _url);
const _connected = P2pRuntimeStatus(
  connected: true,
  stage: 'connected',
  url: _url,
);

class _Runtime extends P2pRuntime {
  int startCalls = 0;
  Future<String> Function(bool allowLanAccess) onStart = (_) async => _url;
  Future<P2pRuntimeStatus?> Function() onStatus = () async => _connected;

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<String> start(String fnId, {bool allowLanAccess = false}) {
    startCalls++;
    return onStart(allowLanAccess);
  }

  @override
  Future<P2pRuntimeStatus?> status() => onStatus();

  @override
  Future<void> stop() async {}
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppFnConnectionSettings.resetForTest();
    await AppFnConnectionSettings.ensureLoaded();
  });

  test('passes the saved LAN listener preference to the runtime', () async {
    await AppFnConnectionSettings.setP2pAllowLanAccess(true);
    bool? receivedAllowLanAccess;
    final runtime = _Runtime()
      ..onStart = (allowLanAccess) async {
        receivedAllowLanAccess = allowLanAccess;
        return _url;
      };
    final service = P2pConnectService(runtime: runtime);

    expect(await service.connect('device'), _url);
    expect(receivedAllowLanAccess, isTrue);
    await service.stop();
  });
  test('does not expose the local proxy before the peer is connected', () async {
    final statusRequested = Completer<void>();
    final pendingStatus = Completer<P2pRuntimeStatus?>();
    final runtime = _Runtime()
      ..onStatus = () {
        if (!statusRequested.isCompleted) statusRequested.complete();
        return pendingStatus.future;
      };
    final service = P2pConnectService(runtime: runtime);

    final connection = service.connect('device');
    await statusRequested.future;
    expect(service.localUrl, isNull);
    expect(service.state.value, 'connecting');

    pendingStatus.complete(_connected);
    expect(await connection, _url);
    expect(service.localUrl, _url);
    await service.stop();
  });

  test(
    'failed start keeps its final diagnostics during later refreshes',
    () async {
      final runtime = _Runtime()
        ..onStart = (_) async => throw const P2pStartException(
          'SID receive timed out',
          status: _connecting,
        );
      runtime.onStatus = () async => _connecting;
      final service = P2pConnectService(runtime: runtime);

      await expectLater(
        service.connect('device'),
        throwsA(isA<P2pStartException>()),
      );
      await service.refreshStatus();
      expect(service.diagnostics.value.stage, 'failed');
      expect(service.diagnostics.value.error, 'SID receive timed out');
      expect(service.state.value, 'failed');
      expect(runtime.startCalls, 1);

      runtime.onStart = (_) async => _url;
      runtime.onStatus = () async => _connected;
      // 自动探测达到一次失败上限后，只允许用户主动重试。
      expect(await service.connect('device', force: true), _url);
      expect(service.diagnostics.value.connected, isTrue);
      expect(service.diagnostics.value.error, isNull);
      await service.stop();
    },
  );

  test(
    'timed out attempt stays failed after the native start completes late',
    () async {
      final pending = Completer<String>();
      final started = Completer<void>();
      final runtime = _Runtime()
        ..onStart = (_) {
          started.complete();
          return pending.future;
        }
        ..onStatus = () async => _connecting;
      final service = P2pConnectService(runtime: runtime);
      final connection = service.connect('device');
      final cancelled = expectLater(connection, throwsStateError);
      await started.future;
      await service.refreshStatus();
      await service.stop(preserveDiagnostics: true, failureMessage: 'P2P 连接超时');
      pending.complete(_url);
      await cancelled;
      await service.refreshStatus();

      expect(service.diagnostics.value.stage, 'failed');
      expect(service.diagnostics.value.error, 'P2P 连接超时');
      expect(service.diagnostics.value.connected, isFalse);
      expect(service.localUrl, isNull);
      expect(service.connectedFnId, isNull);
      expect(service.diagnostics.value.events.last.stage, 'failed');
      expect(runtime.startCalls, 1);
    },
  );

  test(
    'status requested before stop cannot restore the old connection',
    () async {
      final runtime = _Runtime();
      final service = P2pConnectService(runtime: runtime);
      await service.connect('device');
      final pending = Completer<P2pRuntimeStatus?>();
      runtime.onStatus = () => pending.future;
      final refresh = service.refreshStatus();
      await service.stop();
      runtime.onStatus = () async =>
          _connected.copyWith(remote: 'new-session', stage: 'connected');
      await service.connect('device');
      pending.complete(_connected);
      await refresh;

      expect(service.diagnostics.value.stage, 'connected');
      expect(service.diagnostics.value.remote, 'new-session');
      expect(service.diagnostics.value.connected, isTrue);
      expect(service.localUrl, _url);
      await service.stop();
    },
  );

  test('automatic P2P probe is limited to one attempt per FNID', () {
    expect(P2pConnectService.maxAutomaticAttemptsPerFnId, 1);
  });

  test(
    'automatic starts pause at the limit and manual probe resets it',
    () async {
      final runtime = _Runtime()
        ..onStart = (_) async => throw Exception('peer unavailable');
      final service = P2pConnectService(runtime: runtime);

      for (var i = 0; i < P2pConnectService.maxAutomaticAttemptsPerFnId; i++) {
        await expectLater(service.connect('device'), throwsException);
      }
      expect(service.automaticAttemptsRemaining('device'), 0);
      expect(runtime.startCalls, P2pConnectService.maxAutomaticAttemptsPerFnId);

      await expectLater(service.connect('device'), throwsStateError);
      expect(runtime.startCalls, P2pConnectService.maxAutomaticAttemptsPerFnId);

      runtime.onStart = (_) async => _url;
      expect(await service.connect('device', force: true), _url);
      expect(
        runtime.startCalls,
        P2pConnectService.maxAutomaticAttemptsPerFnId + 1,
      );
      expect(
        service.automaticAttemptsRemaining('device'),
        P2pConnectService.maxAutomaticAttemptsPerFnId,
      );
    },
  );

  test(
    'a native failure is counted once when the probe stops its tunnel',
    () async {
      final runtime = _Runtime()
        ..onStart = (_) async => throw const P2pStartException(
          'connection timed out',
          status: P2pRuntimeStatus(
            stage: 'failed',
            error: 'connection timed out',
          ),
        );
      final service = P2pConnectService(runtime: runtime);

      await expectLater(
        service.connect('device'),
        throwsA(isA<P2pStartException>()),
      );
      await service.refreshStatus();
      await service.stop(preserveDiagnostics: true, failureMessage: 'P2P 连接超时');

      expect(
        service.automaticAttemptsRemaining('device'),
        P2pConnectService.maxAutomaticAttemptsPerFnId - 1,
      );
      expect(service.diagnostics.value.stage, 'failed');
      expect(service.diagnostics.value.events, isEmpty);

      await service.stop(preserveDiagnostics: true);
      await service.stop(
        preserveDiagnostics: true,
        failureMessage: 'P2P 自动探测已暂停；手动探测可重新尝试',
      );
      expect(
        service.automaticAttemptsRemaining('device'),
        P2pConnectService.maxAutomaticAttemptsPerFnId - 1,
      );
      expect(service.diagnostics.value.error, 'connection timed out');
      expect(service.diagnostics.value.events, isEmpty);
    },
  );
}
