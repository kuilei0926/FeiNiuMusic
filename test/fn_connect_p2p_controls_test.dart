import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/feiniu/fn_connection_probe_service.dart';
import 'package:feiniu_music/app/services/p2p/p2p_connect_service.dart';
import 'package:feiniu_music/app/services/p2p/p2p_runtime.dart';
import 'package:feiniu_music/app/state/settings_fn_state.dart';
import 'package:feiniu_music/pages/settings/fn_connect_settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.feiniu.music/p2p');

  testWidgets('P2P controls follow security and copy all logs without FNID', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    AppFnConnectionSettings.resetForTest();
    await AppFnConnectionSettings.ensureLoaded();
    AppFnConnectionSettings.lastFnId = 'private-device';
    AppFnConnectionSettings.currentConnectionUrl.value = '';
    AppFnConnectionSettings.currentCandidateResults.value = null;
    FnConnectionProbeService.instance.isProbing.value = true;
    final events = List.generate(
      24,
      (i) => P2pRuntimeEvent(
        at: DateTime.utc(2026, 12, 16, 5, 0, i).toIso8601String(),
        stage: 'stun',
        message: 'event-$i',
      ),
    );
    final status = P2pRuntimeStatus(
      connected: true,
      stage: 'connected',
      url: 'http://127.0.0.1:5666',
      events: events,
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    var statusReads = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      statusReads++;
      return jsonEncode({
        'connected': true,
        'stage': 'connected',
        'url': status.url,
        'events': [
          for (final event in events)
            {'at': event.at, 'stage': event.stage, 'message': event.message},
        ],
      });
    });
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    P2pConnectService.instance.diagnostics.value = status;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      FnConnectionProbeService.instance.isProbing.value = false;
      P2pConnectService.instance.diagnostics.value = const P2pRuntimeStatus();
      AppFnConnectionSettings.resetForTest();
    });

    await tester.pumpWidget(const MaterialApp(home: FnConnectSettingsPage()));
    await tester.pump();
    final statusTile = find.ancestor(
      of: find.text('P2P 直连已建立'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(
        of: statusTile,
        matching: find.textContaining('private-device'),
      ),
      findsNothing,
    );
    expect(
      tester.getTopLeft(find.text('连接优先级')).dy,
      lessThan(tester.getTopLeft(find.text('安全')).dy),
    );
    expect(
      tester.getTopLeft(find.text('安全')).dy,
      lessThan(tester.getTopLeft(find.text('P2P 直连')).dy),
    );
    final proxyLink = find.ancestor(
      of: find.text(status.url!),
      matching: find.byType(InkWell),
    );
    expect(proxyLink, findsOneWidget);
    expect(tester.widget<InkWell>(proxyLink).onTap, isNotNull);
    final manual = find.widgetWithText(OutlinedButton, '手动探测 P2P');
    final refresh = find.widgetWithText(OutlinedButton, '刷新状态');
    expect(tester.getSize(manual), tester.getSize(refresh));
    expect(tester.getTopLeft(manual).dy, tester.getTopLeft(refresh).dy);

    await tester.tap(find.byTooltip('复制 P2P 日志'));
    await tester.pump();
    expect(copied, contains('event-0'));
    expect(copied, contains('event-23'));
    expect(copied, contains('STUN 公网映射'));
    expect(copied, contains(events.first.localTimeText));
    expect(copied, contains(events.last.localTimeText));
    expect(copied, isNot(contains(events.first.at)));
    expect(tester.takeException(), isNull);

    final readsBeforeRefresh = statusReads;
    await tester.tap(refresh);
    await tester.pump();
    expect(statusReads, greaterThan(readsBeforeRefresh));
    expect(find.text('状态已更新：P2P 直连已建立'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}
