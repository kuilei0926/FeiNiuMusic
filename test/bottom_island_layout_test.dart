import 'package:flutter_test/flutter_test.dart';

import 'package:feiniu_music/components/layout/bottom_island/bottom_island_layout.dart';

void main() {
  test('all five destinations are always shown', () {
    final layout = BottomIslandLayout.resolve(width: 320);
    expect(layout.navigationIndices, [0, 1, 2, 3, 4]);
  });

  test('player stacks above navigation with a fixed gap', () {
    final layout = BottomIslandLayout.resolve(width: 390, bottomInset: 24);
    expect(layout.playerHeight, 56);
    expect(layout.navigationHeight, 52);
    expect(
      layout.contentHeight,
      layout.playerHeight +
          BottomIslandLayout.stackGap +
          layout.navigationHeight,
    );
    expect(layout.occupiedHeight, layout.contentHeight + layout.bottomGap + 24);
  });

  test('without a gesture inset the chrome lifts off the screen edge', () {
    final withInset = BottomIslandLayout.resolve(width: 390, bottomInset: 24);
    final noInset = BottomIslandLayout.resolve(width: 390);
    expect(noInset.bottomGap, greaterThan(withInset.bottomGap));
  });

  test('safe area is consumed once', () {
    final layout = BottomIslandLayout.resolve(
      width: 390,
      bottomInset: 34,
      safeAreaConsumed: true,
    );
    expect(layout.bottomInset, 0);
    expect(layout.occupiedHeight, layout.contentHeight + layout.bottomGap);
  });

  test(
    'drawer mode has only a player; player suppression keeps navigation',
    () {
      final player = BottomIslandLayout.resolve(
        width: 390,
        hasNavigation: false,
      );
      expect(player.navigationIndices, isEmpty);
      expect(player.contentHeight, player.playerHeight);
      final navigation = BottomIslandLayout.resolve(
        width: 390,
        showPlayer: false,
      );
      expect(navigation.navigationIndices, [0, 1, 2, 3, 4]);
      expect(navigation.contentHeight, navigation.navigationHeight);
      expect(navigation.playerVisible, isFalse);
    },
  );

  test('hidden chrome reserves no safe area or overlay gap', () {
    for (final layout in [
      BottomIslandLayout.resolve(width: 390, isVisible: false, bottomInset: 34),
      BottomIslandLayout.resolve(width: 390, isLargeLayout: true),
      BottomIslandLayout.resolve(width: 390, keyboardVisible: true),
      BottomIslandLayout.resolve(
        width: 390,
        hasNavigation: false,
        showPlayer: false,
      ),
    ]) {
      expect(layout.occupiedHeight, 0);
      expect(layout.scrollPadding(), 24);
      expect(layout.playerVisible, isFalse);
      expect(layout.navigationIndices, isEmpty);
    }
  });

  test('explicit keyboard policy can keep chrome visible', () {
    final layout = BottomIslandLayout.resolve(
      width: 390,
      keyboardVisible: true,
      keepVisibleWithKeyboard: true,
    );
    expect(layout.occupiedHeight, greaterThan(0));
  });

  test('large text grows both capsules', () {
    final normal = BottomIslandLayout.resolve(width: 390);
    final large = BottomIslandLayout.resolve(width: 390, textScale: 2);
    expect(large.playerHeight, greaterThan(normal.playerHeight));
    expect(large.navigationHeight, greaterThan(normal.navigationHeight));
  });

  test('invalid geometry is rejected', () {
    expect(
      () => BottomIslandLayout.resolve(width: -1),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => BottomIslandLayout.resolve(width: 390, textScale: 0),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => BottomIslandLayout.resolve(width: 390, bottomInset: double.nan),
      throwsA(isA<ArgumentError>()),
    );
  });
}
