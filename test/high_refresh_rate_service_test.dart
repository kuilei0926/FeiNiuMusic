import 'package:feiniu_music/app/services/high_refresh_rate_service.dart';
import 'package:feiniu_music/app/state/settings_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('flutter_display_mode');
  final service = HighRefreshRateService.instance;
  late bool hasActivity;
  late List<int> applied;
  late int calls;

  Map<String, Object> mode(int id, double rate) => {
    'id': id,
    'width': 1080,
    'height': 2400,
    'refreshRate': rate,
  };

  setUp(() {
    hasActivity = true;
    applied = [];
    calls = 0;
    AppPerformanceSettings.streamlinedMode.value = false;
  });

  void mockChannel(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls++;
      if (!hasActivity) throw PlatformException(code: 'noActivity');
      switch (call.method) {
        case 'getSupportedModes':
          return [mode(1, 60), mode(2, 120)];
        case 'getActiveMode':
          return mode(1, 60);
        case 'setPreferredMode':
          applied.add((call.arguments as Map)['mode'] as int);
      }
      return null;
    });
    addTearDown(() {
      service.resetForTest();
      AppPerformanceSettings.streamlinedMode.value = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });
  }

  testWidgets('no activity at startup does not throw, applied on resume', (
    tester,
  ) async {
    mockChannel(tester);
    hasActivity = false;
    service.start();
    await tester.pump();
    expect(calls, 1);
    expect(applied, isEmpty);
    expect(tester.takeException(), isNull);

    hasActivity = true;
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(applied, [2]);
  });

  testWidgets('applies at startup and again on each resume', (tester) async {
    mockChannel(tester);
    service.start();
    await tester.pump();
    service.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect(applied, [2]);
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(applied, [2, 2]);
  });

  testWidgets('skips when streamlined mode is on', (tester) async {
    mockChannel(tester);
    AppPerformanceSettings.streamlinedMode.value = true;
    service.start();
    await tester.pump();
    expect(calls, 0);
  });
}
