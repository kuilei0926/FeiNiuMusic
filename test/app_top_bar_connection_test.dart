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

    expect(find.text('连接中'), findsOneWidget);
    expect(find.text('局域网'), findsNothing);

    // 本次启动探测成功并结束后，才显示实际确认的线路。
    FnConnectionProbeService.instance.isProbing.value = false;
    await tester.pump();

    expect(find.text('局域网'), findsOneWidget);
    expect(find.text('连接中'), findsNothing);
  });
}
