import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/components/common/playing_bars.dart';
import 'package:feiniu_music/components/list/media_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpTile(
    WidgetTester tester, {
    bool isHighlighted = false,
    bool multiSelect = false,
    VoidCallback? onMore,
    Widget? leading,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const [AppTokens.dark],
        ),
        home: Scaffold(
          body: MediaListTile(
            leading: leading,
            title: '晴天',
            subtitle: '周杰伦',
            selected: false,
            multiSelect: multiSelect,
            isHighlighted: isHighlighted,
            onTap: () {},
            onMore: onMore,
          ),
        ),
      ),
    );
  }

  Color? colorOf(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style?.color;

  testWidgets('普通行：标题 primary、副标题 secondary，行高 60', (tester) async {
    await pumpTile(tester);
    expect(colorOf(tester, '晴天'), AppTokens.dark.textPrimary);
    expect(colorOf(tester, '周杰伦'), AppTokens.dark.textSecondary);
    expect(
      tester.getSize(find.byType(MediaListTile)).height,
      MediaListTile.height,
    );
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
  });

  testWidgets('当前播放行标题用 accent 色', (tester) async {
    await pumpTile(tester, isHighlighted: true);
    expect(colorOf(tester, '晴天'), AppTokens.dark.accent);
  });

  testWidgets('传入 onMore 时显示 ···，点击区域不小于 44', (tester) async {
    var tapped = 0;
    await pumpTile(tester, onMore: () => tapped++);
    final more = find.byIcon(Icons.more_horiz_rounded);
    expect(more, findsOneWidget);
    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    await tester.tap(more);
    expect(tapped, 1);
  });

  testWidgets('多选时隐藏 ···', (tester) async {
    await pumpTile(tester, multiSelect: true, onMore: () {});
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
  });

  testWidgets('NowPlayingCover 在封面上叠频谱条', (tester) async {
    await pumpTile(
      tester,
      isHighlighted: true,
      leading: const NowPlayingCover(
        borderRadius: AppRadius.sm,
        playing: false,
        child: SizedBox.square(dimension: 48),
      ),
    );
    expect(find.byType(PlayingBars), findsOneWidget);
    expect(
      tester.widget<PlayingBars>(find.byType(PlayingBars)).animating,
      isFalse,
    );
  });
}
