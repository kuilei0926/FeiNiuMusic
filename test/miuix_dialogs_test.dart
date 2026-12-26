import 'package:feiniu_music/app/state/settings_style.dart';
import 'package:feiniu_music/app/services/player_service.dart';
import 'package:feiniu_music/pages/player/widgets/player_bottom_panel.dart';
import 'package:feiniu_music/pages/player/widgets/player_portrait_top_bar.dart';
import 'package:feiniu_music/components/dialog/app_dialog.dart';
import 'package:feiniu_music/components/dialog/overlay_choices.dart';
import 'package:feiniu_music/components/dialog/settings_choice_sheet.dart';
import 'package:feiniu_music/components/dialog/load_more_count_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStyle.ensureLoaded();
    await SettingsStyle.update(StyleOption.miuix, true);
  });

  testWidgets('时间滚轮保留跨日边界并支持取消', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('页面'))),
    );
    const initial = TimeOfDay(hour: 23, minute: 59);
    for (final confirm in [true, false]) {
      final result = showScheduleTimePicker(
        tester.element(find.text('页面')),
        initial,
      );
      await tester.pumpAndSettle();
      expect(find.byType(MiuixNumberPicker), findsNWidgets(2));
      await tester.tap(find.text(confirm ? '确定' : '取消'));
      await tester.pumpAndSettle();
      expect(await result, confirm ? initial : null);
    }
  });

  testWidgets('同名账号按副标题识别并返回对应 ID', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('页面'))),
    );
    final result = SettingsChoiceSheet.show<int>(
      tester.element(find.text('页面')),
      title: '已保存账号',
      items: const {1: '用户', 2: '用户'},
      summaries: const {1: '服务器一', 2: '服务器二'},
      selected: 1,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('服务器二'));
    await tester.pumpAndSettle();
    expect(await result, 2);
  });

  testWidgets('播放器主题弹层可切换至自定义', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('页面'))),
    );
    final result = showPlayerStylePicker(
      tester.element(find.text('页面')),
      songSignal: PlayerService.instance.currentSongSignal,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('样式选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义').first);
    await tester.pumpAndSettle();
    expect(find.text('自定义'), findsOneWidget);
    expect(find.text('歌手文字对齐方式'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await result;
  });

  testWidgets('窄屏显示播放队列', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerPlaylistSheet(player: PlayerService.instance),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('播放队列'), findsOneWidget);
  });

  testWidgets('输入数量校验失败保留弹窗，修改后返回数值', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(body: Text('页面')),
      ),
    );
    final result = LoadMoreCountDialog.show(
      tester.element(find.text('页面')),
      currentCount: 10,
      maxTotal: 120,
    );
    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassDialogButton), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), '150');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('最多加载 120 首'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '80');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.byType(LoadMoreCountDialog), findsNothing);
    expect(await result, 80);
  });

  testWidgets('自定义内容与危险操作仅在确认时执行', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('页面'))),
    );
    var count = 0;
    for (final confirm in [false, true]) {
      final result = showDialog<bool>(
        context: tester.element(find.text('页面')),
        builder: (_) => AppDialog(
          title: '确认操作',
          content: const Text('自定义内容'),
          isDestructive: true,
          onConfirm: () => count++,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('自定义内容'), findsOneWidget);
      expect(
        tester
            .widget<MiuixGlassDialogButton>(
              find.byType(MiuixGlassDialogButton).last,
            )
            .role,
        MiuixGlassDialogButtonRole.destructive,
      );
      await tester.tap(find.text(confirm ? '确定' : '取消'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(await result, confirm);
      expect(count, confirm ? 1 : 0);
    }
  });

  testWidgets('独立关闭弹窗风格后回退原按钮', (tester) async {
    await SettingsStyle.update(StyleOption.dialogs, false);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('页面'))),
    );
    final result = LoadMoreCountDialog.show(
      tester.element(find.text('页面')),
      currentCount: 10,
      maxTotal: 120,
    );
    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassDialogButton), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });
}
