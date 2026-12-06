import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/player_service.dart';
import 'package:feiniu_music/app/state/song_state.dart';
import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/components/common/record_stack.dart';
import 'package:feiniu_music/components/list/library_detail_header.dart';
import 'package:feiniu_music/components/player/sleeve_artwork.dart';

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

  testWidgets('header is a left-aligned object with its label underneath', (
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
    expect(art.left, AppSpace.page);
    expect(title.left, AppSpace.page);
    expect(title.top, greaterThan(art.bottom));
    expect(find.text('12首 · 2019'), findsOneWidget);
    // 空副标题不占一行。
    expect(find.byType(Text), findsNWidgets(2));
  });

  testWidgets('the record comes out only while this album is playing', (
    tester,
  ) async {
    final player = PlayerService.instance;
    final record = find.byKey(const ValueKey('sleeve-record'));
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
    final tucked = tester.getTopLeft(record).dx;

    player.currentSong.value = _elsewhere;
    player.isPlaying.value = true;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(record).dx, tucked);

    player.currentSong.value = _inAlbum;
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(record).dx - tucked,
      closeTo(SleeveArtwork.peekOf(100), .01),
    );

    player.isPlaying.value = false;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(record).dx, tucked);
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
