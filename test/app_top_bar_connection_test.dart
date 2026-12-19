import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:feiniu_music/app/services/feiniu/fn_connection_probe_service.dart';
import 'package:feiniu_music/app/state/settings_fn_state.dart';
import 'package:feiniu_music/components/layout/base/app_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('connection type stays connecting while startup probe is running', (
    tester,
  ) async {
    AppFnConnectionSettings.lastFnId = 'test-fnid';
    AppFnConnectionSettings.currentConnectionUrl.value =
        'http://192.168.1.20:5666';
    AppFnConnectionSettings.currentConnectionMethod.value = '内网 IPv4';
    AppFnConnectionSettings.lastIsRelay = false;
    AppFnConnectionSettings.lastIsP2p = false;
    // 模拟重启后恢复了上次线路，但本次启动探测尚未完成。
    AppFnConnectionSettings.serverConnected.value = true;
    FnConnectionProbeService.instance.isProbing.value = true;

    addTearDown(() {
      FnConnectionProbeService.instance.isProbing.value = false;
      AppFnConnectionSettings.serverConnected.value = true;
      AppFnConnectionSettings.lastFnId = null;
      AppFnConnectionSettings.currentConnectionUrl.value = null;
      AppFnConnectionSettings.currentConnectionMethod.value = null;
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          appBar: AppTopBar(showConnectionType: true),
          body: SizedBox.shrink(),
        ),
      ),
    );

    expect(find.text('探测中'), findsOneWidget);
    expect(find.text('正在连接局域网'), findsNothing);
    expect(find.text('探测局域网中'), findsNothing);
    final theme = Theme.of(tester.element(find.text('探测中')));
    expect(
      tester.widget<Text>(find.text('探测中')).style?.color,
      theme.colorScheme.tertiary,
    );

    // 探测阶段结束但连接仍未确认（例如等待自动重试）时，继续显示转圈连接中。
    FnConnectionProbeService.instance.isProbing.value = false;
    AppFnConnectionSettings.serverConnected.value = false;
    await tester.pump();

    expect(find.text('正在连接局域网'), findsOneWidget);
    expect(find.text('未连接'), findsNothing);
    expect(find.text('局域网'), findsNothing);

    // 只有实际连接成功后，才显示已确认的线路。
    AppFnConnectionSettings.serverConnected.value = true;
    await tester.pump();

    expect(find.text('局域网'), findsOneWidget);
    expect(find.text('正在连接局域网'), findsNothing);
  });
}
