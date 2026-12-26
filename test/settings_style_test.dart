import 'package:feiniu_music/app/state/settings_layout_state.dart';
import 'package:feiniu_music/app/state/settings_style.dart';
import 'package:feiniu_music/app/state/equalizer_settings.dart';
import 'package:feiniu_music/pages/settings/equalizer_settings_page.dart';
import 'package:feiniu_music/app/state/settings_transcode_state.dart';
import 'package:feiniu_music/pages/settings/transcode_settings_page.dart';
import 'package:feiniu_music/pages/settings/player_controls_settings_page.dart';
import 'package:feiniu_music/components/dialog/app_dialog.dart';
import 'package:feiniu_music/components/dialog/settings_choice_sheet.dart';
import 'package:feiniu_music/pages/settings/settings_page.dart';
import 'package:feiniu_music/pages/settings/app_appearance_settings_page.dart';
import 'package:feiniu_music/pages/settings/settings_style_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStyle.ensureLoaded();
  });

  test('风格与列表偏好跨启动保留', () async {
    expect(SettingsStyle.enabled, isFalse);
    await SettingsStyle.update(StyleOption.miuix, true);
    await SettingsStyle.update(StyleOption.icons, false);
    SettingsStyle.options.value = {};
    await SettingsStyle.ensureLoaded();
    expect(SettingsStyle.enabled, isTrue);
    expect(SettingsStyle.options.value, isNot(contains(StyleOption.icons)));
  });

  testWidgets('切换风格并返回原布局', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AppAppearanceSettingsPage()),
    );
    await tester.pumpAndSettle();
    expect(find.text('HyperOS 风格设置'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('界面风格'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(StyleOption.miuix.label));
    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassTopAppBar), findsOneWidget);
    await tester.tap(find.text('HyperOS 风格设置'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsStylePage), findsOneWidget);
    expect(find.text('可折叠大标题'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('界面风格'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Material'));

    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassTopAppBar), findsNothing);
    expect(SettingsStyle.enabled, isFalse);
  });

  testWidgets('播放器控制的普通开关和可排序开关均跟随 MIUIX 配色', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await SettingsStyle.update(StyleOption.miuix, true);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.red),
    );
    await tester.pumpWidget(
      MaterialApp(theme: theme, home: const PlayerControlsSettingsPage()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNothing);
    final switches = find.byType(MiuixSwitch);
    expect(switches.evaluate().length, greaterThan(2));
    for (final element in switches.evaluate()) {
      expect(MiuixTheme.of(element).colors.primary, lightColorScheme().primary);
    }
    await SettingsStyle.update(StyleOption.accent, true);
    await tester.pumpAndSettle();
    expect(
      MiuixTheme.of(tester.element(switches.first)).colors.primary,
      theme.colorScheme.primary,
    );
    await SettingsStyle.update(StyleOption.miuix, false);
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsWidgets);
  });

  testWidgets('导航方式下拉可切换且返回时不修改', (tester) async {
    await SettingsStyle.update(StyleOption.miuix, true);
    final previous = AppLayoutSettings.navigationStyle.value;
    addTearDown(() => AppLayoutSettings.setNavigationStyle(previous));
    await tester.pumpWidget(
      const MaterialApp(home: AppAppearanceSettingsPage()),
    );
    await tester.pumpAndSettle();
    final drawer = previous == AppNavigationStyle.drawer;
    await tester.tap(find.text('导航方式'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(AppLayoutSettings.navigationStyle.value, previous);
    await tester.tap(find.text('导航方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(drawer ? '底部导航' : '侧边栏').last);
    await tester.pumpAndSettle();
    expect(
      AppLayoutSettings.navigationStyle.value,
      drawer ? AppNavigationStyle.bottomBar : AppNavigationStyle.drawer,
    );
  });

  testWidgets('转码格式下拉菜单可取消并连续切换', (tester) async {
    AppTranscodeSettings.resetForTest();
    await AppTranscodeSettings.ensureLoaded();
    await AppTranscodeSettings.setEnabled(true);
    await SettingsStyle.update(StyleOption.miuix, true);
    await tester.pumpWidget(const MaterialApp(home: TranscodeSettingsPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('转码格式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('转码格式'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<TranscodeFormat>), findsNothing);
    for (final format in [
      TranscodeFormat.mp3,
      TranscodeFormat.opus,
      TranscodeFormat.mp3,
    ]) {
      await tester.tap(find.text('转码格式'));
      await tester.pumpAndSettle();
      final target = find.descendant(
        of: find.byType(PopupMenuItem<TranscodeFormat>),
        matching: find.text(format.name.toUpperCase()),
      );
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(AppTranscodeSettings.format.value, format);
    }
    await SettingsStyle.update(StyleOption.miuix, false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('转码格式'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<TranscodeFormat>), findsNWidgets(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('均衡器预设与十段滑杆', (tester) async {
    tester.view.physicalSize = const Size(360, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await SettingsStyle.update(StyleOption.miuix, true);
    await tester.pumpWidget(const MaterialApp(home: EqualizerSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(
      find.byType(MiuixSlider).evaluate().length,
      greaterThanOrEqualTo(10),
    );
    await tester.tap(find.text('预设'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('摇滚'));
    await tester.pumpAndSettle();
    expect(EqualizerSettings.preset.value, '摇滚');
    await tester.tap(find.text('重置').first);
    await tester.pumpAndSettle();
    expect(EqualizerSettings.preset.value, '平直');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('设置搜索过滤入口', (tester) async {
    await SettingsStyle.update(StyleOption.miuix, true);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '缓存');
    await tester.pumpAndSettle();
    expect(find.text('缓存管理'), findsOneWidget);
    expect(find.text('账号管理'), findsNothing);
  });

  testWidgets('玻璃底部菜单返回所选项', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('原页面'))),
    );
    final response = SettingsChoiceSheet.show<int>(
      tester.element(find.text('原页面')),
      title: '份数',
      selected: 1,
      items: const {1: '一份', 2: '两份'},
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('两份'));
    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassBottomSheet), findsNothing);
    expect(await response, 2);
  });

  testWidgets('确认与取消只关闭当前弹窗', (tester) async {
    await SettingsStyle.update(StyleOption.miuix, true);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('原页面'))),
    );
    for (final result in [true, false]) {
      final response = AppDialog.showConfirm(
        tester.element(find.text('原页面')),
        title: '测试',
        content: '操作确认',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(result ? '确定' : '取消'));
      await tester.pumpAndSettle();
      expect(find.byType(MiuixGlassDialog), findsNothing);
      expect(await response, result);
      expect(find.text('原页面'), findsOneWidget);
    }
  });
}
