import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/state/settings_state.dart';
import 'package:feiniu_music/app/state/song_state.dart';
import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/components/layout/bottom_island/bottom_island_host.dart';
import 'package:feiniu_music/components/layout/bottom_island/bottom_island_layout.dart';
import 'package:feiniu_music/components/layout/bottom_island/bottom_chrome_scope.dart';
import 'package:feiniu_music/components/layout/bottom_island/mini_player_tint.dart';
import 'package:feiniu_music/app/utils/primary_shell_scope.dart';
import 'package:feiniu_music/components/layout/base/app_page_scaffold.dart';
import 'package:feiniu_music/components/player/mini_player/mini_player_bar.dart';

const _song = SongEntity(
  id: 'view-song',
  title: '一首很长很长的测试歌曲标题',
  artist: '测试歌手',
);

ThemeData _theme(Brightness brightness) =>
    ThemeData(brightness: brightness, extensions: [AppTokens.of(brightness)]);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppGlassSettings.liquidGlassEnabled.value = false;
    AppBackgroundSettings.panelBlurEnabled.value = false;
  });

  Widget scene({
    required BottomIslandLayout layout,
    Brightness brightness = Brightness.dark,
    SongEntity? song = _song,
    int selectedIndex = 0,
    double width = 390,
    double scale = 1,
    VoidCallback? onBackground,
    ValueChanged<int>? onSelected,
    VoidCallback? onOpen,
    VoidCallback? onPlay,
    VoidCallback? onNext,
    VoidCallback? onQueue,
  }) => MaterialApp(
    theme: _theme(brightness),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 900),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onBackground,
                child: const SizedBox.expand(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: BottomIslandView(
                layout: layout,
                song: song,
                selectedIndex: selectedIndex,
                artwork: const ColoredBox(color: Color(0xFF336699)),
                onSelected: onSelected,
                onOpen: onOpen,
                onPlay: onPlay,
                onNext: onNext,
                onQueue: onQueue,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  for (final width in [320.0, 360.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('fits $width at text $scale in both themes', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final selected = <int>[];
        for (final brightness in Brightness.values) {
          final layout = BottomIslandLayout.resolve(
            width: width,
            textScale: scale,
            bottomInset: 34,
          );
          await tester.pumpWidget(
            scene(
              layout: layout,
              brightness: brightness,
              width: width,
              scale: scale,
              onSelected: selected.add,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          final box = tester.getRect(find.byType(BottomIslandView));
          expect(box.height, closeTo(layout.occupiedHeight, .01));
          for (final index in layout.navigationIndices) {
            final tab = find.byKey(ValueKey('island-tab-$index'));
            final size = tester.getSize(tab);
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
            await tester.tap(tab);
            expect(selected.last, index);
          }
          for (final key in ['island-play-pause', 'island-next']) {
            final size = tester.getSize(find.byKey(ValueKey(key)));
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
          }
        }
      });
    }
  }

  testWidgets('each control does one thing; gaps pass taps through', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var background = 0;
    var opened = 0;
    var played = 0;
    var next = 0;
    var queue = 0;
    var tab = -1;
    final layout = BottomIslandLayout.resolve(width: 390);
    await tester.pumpWidget(
      scene(
        layout: layout,
        onBackground: () => background++,
        onOpen: () => opened++,
        onPlay: () => played++,
        onNext: () => next++,
        onQueue: () => queue++,
        onSelected: (value) => tab = value,
      ),
    );
    final rect = tester.getRect(find.byType(BottomIslandView));
    // 左右外边距、两块胶囊之间的缝隙都不拦截点击。
    await tester.tapAt(Offset(6, rect.top + 20));
    await tester.tapAt(
      Offset(
        195,
        rect.top + layout.playerHeight + BottomIslandLayout.stackGap / 2,
      ),
    );
    expect(background, 2);

    await tester.tap(find.text(_song.title));
    expect(opened, 1);
    await tester.longPress(find.text(_song.title));
    expect(queue, 1);
    await tester.tap(find.byKey(const ValueKey('island-play-pause')));
    expect(played, 1);
    await tester.tap(find.byKey(const ValueKey('island-next')));
    expect(next, 1);
    await tester.tap(find.byKey(const ValueKey('island-tab-3')));
    expect(tab, 3);
    expect(opened, 1);
    expect(background, 2);
  });

  testWidgets('nothing playing shows a quiet placeholder with inert controls', (
    tester,
  ) async {
    var opened = 0;
    var played = 0;
    await tester.pumpWidget(
      scene(
        layout: BottomIslandLayout.resolve(width: 390),
        song: null,
        onOpen: () => opened++,
        onPlay: () => played++,
      ),
    );
    expect(find.text('未在播放'), findsOneWidget);
    await tester.tap(find.text('未在播放'));
    await tester.tap(find.byKey(const ValueKey('island-play-pause')));
    expect(opened, 0);
    expect(played, 0);
  });

  testWidgets('selected tab is primary and filled; others are quiet outlines', (
    tester,
  ) async {
    await tester.pumpWidget(
      scene(layout: BottomIslandLayout.resolve(width: 390), selectedIndex: 2),
    );
    expect(
      tester.widget<Text>(find.text('歌曲')).style?.color,
      AppTokens.dark.textPrimary,
    );
    expect(
      tester.widget<Text>(find.text('首页')).style?.color,
      AppTokens.dark.textTertiary,
    );
    expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
  });

  testWidgets('card takes its colour from the cover', (tester) async {
    const cover = Color(0xFF1B6F8F);
    await tester.pumpWidget(
      MaterialApp(
        theme: _theme(Brightness.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: BottomIslandView(
              layout: BottomIslandLayout.resolve(width: 390),
              song: _song,
              coverColor: cover,
              artwork: const SizedBox(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final fill = (card.decoration! as BoxDecoration).color;
    expect(
      fill,
      miniPlayerColors(
        cover,
        Brightness.dark,
        fallbackFill: AppTokens.dark.surfaceHigh,
        foreground: AppTokens.dark.textPrimary,
      ).fill,
    );
  });

  testWidgets('progress line fills its share of the straight edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: _theme(Brightness.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: BottomIslandView(
              layout: BottomIslandLayout.resolve(width: 390),
              song: _song,
              artwork: const SizedBox(),
              progress: 0.25,
            ),
          ),
        ),
      ),
    );
    final fill = tester.getSize(
      find.byKey(const ValueKey('island-progress-fill')),
    );
    final card = tester.getSize(find.byType(AnimatedContainer));
    expect(fill.height, 2);
    expect(fill.width, closeTo((card.width - 2 * AppRadius.md) * 0.25, 1));
  });

  testWidgets('idle island schedules no frames (no continuous animation)', (
    tester,
  ) async {
    await tester.pumpWidget(
      scene(layout: BottomIslandLayout.resolve(width: 390)),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('shrinking chrome keeps the larger envelope then releases it', (
    tester,
  ) async {
    final full = BottomIslandLayout.resolve(width: 390);
    final navOnly = BottomIslandLayout.resolve(width: 390, showPlayer: false);
    Widget frame(BottomIslandLayout layout) => MaterialApp(
      home: BottomChromeFrame(
        layout: layout,
        child: Builder(
          builder: (context) =>
              Text('${BottomChromeScope.occupiedHeightOf(context)}'),
        ),
      ),
    );
    await tester.pumpWidget(frame(full));
    await tester.pumpWidget(frame(navOnly));
    expect(find.text('${full.occupiedHeight}'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 301));
    expect(find.text('${navOnly.occupiedHeight}'), findsOneWidget);
  });

  testWidgets(
    'safe area consumed by the page is subtracted from shared padding',
    (tester) async {
      AppLayoutSettings.resetForTest();
      final layout = BottomIslandLayout.resolve(width: 390, bottomInset: 34);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 800),
              padding: EdgeInsets.only(bottom: 34),
            ),
            child: BottomChromeFrame(
              layout: layout,
              child: SafeArea(
                child: Builder(
                  builder: (context) => Text(
                    '${AppPageScaffold.scrollableBottomPadding(context, hasBottomNav: true)}',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('${layout.occupiedHeight - 34 + 24}'), findsOneWidget);
    },
  );

  testWidgets(
    'prewarmed pages never render an extra island or suppress the shared owner',
    (tester) async {
      AppLayoutSettings.resetForTest();
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.dark),
          home: PrimaryShellMarker(
            child: Stack(
              children: [
                IndexedStack(
                  index: 0,
                  children: [
                    AppPageScaffold(
                      body: const Text('active'),
                      bottomNavIndex: 0,
                      onBottomNavTap: (_) {},
                    ),
                    AppPageScaffold(
                      body: const Text('hidden'),
                      bottomNavIndex: 1,
                      onBottomNavTap: (_) {},
                      showMiniPlayer: false,
                    ),
                  ],
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: BottomIslandHost(),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byType(BottomIslandHost, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(MiniPlayerBar, skipOffstage: false), findsNothing);
      expect(find.byKey(const ValueKey('bottom-island')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
