import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:feiniu_music/components/player/sleeve_artwork.dart';

void main() {
  const size = 200.0;
  const tint = Color(0xFF5E8C94);
  final record = find.byKey(const ValueKey('sleeve-record'));

  Widget sleeve({required bool playing}) => MaterialApp(
    home: Center(
      child: SleeveArtwork(
        size: size,
        playing: playing,
        tint: tint,
        cover: const ColoredBox(color: Color(0xFFEEEEEE)),
      ),
    ),
  );

  testWidgets('paused record hides behind the sleeve; playing slides it out', (
    tester,
  ) async {
    await tester.pumpWidget(sleeve(playing: false));
    final box = tester.getRect(find.byType(SleeveArtwork));
    expect(box.width, closeTo(SleeveArtwork.widthOf(size), .01));
    final sleeveRect = Rect.fromLTWH(box.left, box.top, size, size);
    final paused = tester.getRect(record);
    expect(sleeveRect.contains(paused.topLeft), isTrue);
    expect(sleeveRect.contains(paused.bottomRight), isTrue);

    await tester.pumpWidget(sleeve(playing: true));
    await tester.pumpAndSettle();
    final playingRect = tester.getRect(record);
    expect(
      playingRect.left - paused.left,
      closeTo(SleeveArtwork.peekOf(size), .01),
    );
    expect(playingRect.right, closeTo(box.right, size * 0.04));
    expect(tester.getRect(find.byType(SleeveArtwork)), box);
  });

  testWidgets('the label is a plain disc in the cover colour', (tester) async {
    await tester.pumpWidget(sleeve(playing: true));
    final label = find.descendant(
      of: record,
      matching: find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == tint,
      ),
    );
    expect(label, findsOneWidget);
    expect(
      find.descendant(of: record, matching: find.byType(Image)),
      findsNothing,
    );
  });
}
