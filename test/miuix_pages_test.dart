import 'package:feiniu_music/app/state/settings_style.dart';
import 'package:feiniu_music/components/layout/bottom_island/bottom_island_host.dart';
import 'package:feiniu_music/components/layout/bottom_island/bottom_island_layout.dart';
import 'package:feiniu_music/components/list/sort_sheet.dart';
import 'package:feiniu_music/pages/search/search_page.dart';
import 'package:feiniu_music/pages/profile/profile_page.dart';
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

  testWidgets('搜索栏与分类切换', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();
    expect(find.byType(MiuixInputField), findsOneWidget);
    await tester.tap(find.text('搜索范围'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('专辑').last);
    await tester.pumpAndSettle();
    expect(find.text('专辑'), findsOneWidget);
  });

  testWidgets('我的页面使用分组卡片并保留设置按钮', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
    await tester.pump();
    await tester.pump();
    expect(find.byType(MiuixCard), findsWidgets);
    expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
  });

  testWidgets('窄屏底栏保留五个导航入口', (tester) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = BottomIslandLayout.resolve(
      width: 320,
      glassNavigation: true,
      textScale: 1,
      bottomInset: 24,
      showPlayer: false,
    );
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomIslandView(
            layout: layout,
            onSelected: (i) => selected = i,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassNavigationBar), findsOneWidget);
    await tester.tap(find.text('我的').first);
    await tester.pumpAndSettle();
    expect(selected, 4);
  });

  testWidgets('排序字段和顺序独立回调', (tester) async {
    String? key;
    bool? ascending;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SortSheet(
            options: const [
              SortOption(key: 'title', label: '标题', icon: Icons.title),
              SortOption(key: 'date', label: '日期', icon: Icons.calendar_today),
            ],
            currentKey: 'title',
            ascending: true,
            onSelectKey: (v) => key = v,
            onSelectAscending: (v) => ascending = v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('日期'));
    await tester.tap(find.text('排序方向'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('降序').first);
    await tester.pumpAndSettle();
    expect(key, 'date');
    expect(ascending, false);
  });
}
