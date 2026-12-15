import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/player_service.dart';
import 'package:feiniu_music/app/state/song_state.dart';
import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/components/common/record_stack.dart';
import 'package:feiniu_music/components/list/library_detail_header.dart';

const _inAlbum = SongEntity(id: 'in-album', title: 'a', artist: 'x');
const _elsewhere = SongEntity(id: 'elsewhere', title: 'b', artist: 'y');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    PlayerService.instance.currentSong.value = null;
    PlayerService.instance.isPlaying.value = false;
  });

  Widget app(Widget child) => MaterialApp(
    theme: ThemeData(extensions: [AppTokens.of(Brightness.light)]),
    home: Scaffold(body: child),
  );

  testWidgets('header artwork and labels are centered', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const LibraryDetailHeader(
          artwork: SizedBox(key: ValueKey('art'), width: 120, height: 120),
          title: '江南醉',
          subtitle: '',
          meta: '12首 · 2019',
        ),
      ),
    );
    final art = tester.getRect(find.byKey(const ValueKey('art')));
    final title = tester.getRect(find.text('江南醉'));
    expect(art.center.dx, tester.view.physicalSize.width / tester.view.devicePixelRatio / 2);
    expect(title.center.dx, tester.view.physicalSize.width / tester.view.devicePixelRatio / 2);
    expect(title.top, greaterThan(art.bottom));
    expect(find.text('12首 · 2019'), findsOneWidget);
    // 空副标题不占一行。
    expect(find.byType(Text), findsNWidgets(2));
  });

  testWidgets('the 3D case starts closed and opens when tapped', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Align(
          alignment: Alignment.topLeft,
          child: PlayingSleeve(
            size: 100,
            songIds: {_inAlbum.id},
            cover: const ColoredBox(color: Color(0xFFEEEEEE)),
          ),
        ),
      ),
    );
    final record = find.byKey(const ValueKey('sleeve-record'));
    expect(record, findsOneWidget);
    expect(
      tester.widget<Opacity>(
        find.ancestor(of: record, matching: find.byType(Opacity)).first,
      ).opacity,
      0,
    );

    await tester.tap(find.byType(PlayingSleeve));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(
      tester.widget<Opacity>(
        find.ancestor(of: record, matching: find.byType(Opacity)).first,
      ).opacity,
      1,
    );
  });

  testWidgets('the 3D case responds to drag gestures', (tester) async {
    await tester.pumpWidget(
      app(
        PlayingSleeve(
          size: 100,
          songIds: const {},
          cover: const ColoredBox(color: Color(0xFFEEEEEE)),
        ),
      ),
    );
    final before = tester.getRect(find.byType(PlayingSleeve));
    await tester.drag(find.byType(PlayingSleeve), const Offset(35, -18));
    await tester.pump();
    final after = tester.getRect(find.byType(PlayingSleeve));
    expect(after.size, before.size);
  });

  test('every record behind the front one shows the same strip', () {
    const size = 120.0;
    double rightEdge(int i) =>
        size * RecordStack.stepRatio * i +
        size * (1 - RecordStack.shrinkRatio * i);
    for (var i = 1; i < RecordStack.depth; i++) {
      expect(
        rightEdge(i) - rightEdge(i - 1),
        closeTo(size * RecordStack.revealRatio, 1e-9),
      );
    }
    expect(
      RecordStack.widthOf(size),
      closeTo(rightEdge(RecordStack.depth - 1), 1e-9),
    );
  });

  testWidgets('a stack without covers is a single quiet placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const Align(
          alignment: Alignment.topLeft,
          child: RecordStack(
            songs: [_inAlbum, _elsewhere],
            size: 56,
            placeholderIcon: Icons.person_rounded,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(
      tester.getSize(find.byType(RecordStack)),
      Size(RecordStack.widthOf(56), 56),
    );
  });
}
