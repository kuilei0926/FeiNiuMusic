import 'package:feiniu_music/app/services/player/playback_network_monitor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isServerReachable', () {
    test('uses the probe result when there is one', () async {
      final connected = ValueNotifier(true);
      final monitor = PlaybackNetworkMonitor(
        probe: () async => false,
        serverConnected: connected,
        onConnectionLost: () {},
      );
      expect(await monitor.isServerReachable(), isFalse);
    });

    test('falls back to the connection state when the probe is busy', () async {
      final connected = ValueNotifier(false);
      final monitor = PlaybackNetworkMonitor(
        probe: () async => null,
        serverConnected: connected,
        onConnectionLost: () {},
      );
      expect(await monitor.isServerReachable(), isFalse);
      connected.value = true;
      expect(await monitor.isServerReachable(), isTrue);
    });

    test('falls back to the connection state when the probe throws', () async {
      final monitor = PlaybackNetworkMonitor(
        probe: () async => throw Exception('boom'),
        serverConnected: ValueNotifier(true),
        onConnectionLost: () {},
      );
      expect(await monitor.isServerReachable(), isTrue);
    });
  });

  group('waitUntilReconnected', () {
    test('reports the loss and returns once the server is back', () async {
      final connected = ValueNotifier(true);
      var lost = 0;
      final monitor = PlaybackNetworkMonitor(
        probe: () async => false,
        serverConnected: connected,
        onConnectionLost: () {
          lost++;
          connected.value = false;
        },
        pollInterval: const Duration(milliseconds: 5),
      );

      final waiting = monitor.waitUntilReconnected(
        timeout: const Duration(seconds: 5),
        isCancelled: () => false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      connected.value = true;

      expect(await waiting, isTrue);
      expect(lost, 1);
    });

    test('stops waiting when cancelled, e.g. the song changed', () async {
      var cancelled = false;
      final monitor = PlaybackNetworkMonitor(
        probe: () async => false,
        serverConnected: ValueNotifier(false),
        onConnectionLost: () {},
        pollInterval: const Duration(milliseconds: 5),
      );

      final waiting = monitor.waitUntilReconnected(
        timeout: const Duration(seconds: 5),
        isCancelled: () => cancelled,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      cancelled = true;

      expect(await waiting, isFalse);
    });

    test('gives up after the timeout', () async {
      final monitor = PlaybackNetworkMonitor(
        probe: () async => false,
        serverConnected: ValueNotifier(false),
        onConnectionLost: () {},
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await monitor.waitUntilReconnected(
        timeout: const Duration(milliseconds: 40),
        isCancelled: () => false,
      );

      expect(result, isFalse);
    });
  });
}
