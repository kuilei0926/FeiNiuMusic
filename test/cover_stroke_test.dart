import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/components/common/cover_stroke.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ShapeDecoration> pumpStroke(
    WidgetTester tester, {
    required double devicePixelRatio,
    bool circle = false,
  }) async {
    tester.view.devicePixelRatio = devicePixelRatio;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const [AppTokens.dark],
        ),
        home: CoverStroke(
          borderRadius: 8,
          circle: circle,
          child: const SizedBox(width: 48, height: 48),
        ),
      ),
    );
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(CoverStroke),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(box.position, DecorationPosition.foreground);
    return box.decoration as ShapeDecoration;
  }

  testWidgets('描边为 1 个物理像素，颜色取 separator 令牌', (tester) async {
    final decoration = await pumpStroke(tester, devicePixelRatio: 2.75);
    final shape = decoration.shape as RoundedRectangleBorder;
    expect(shape.side.width, closeTo(1 / 2.75, 1e-9));
    expect(shape.side.color, AppTokens.dark.separator);
    expect(shape.side.strokeAlign, BorderSide.strokeAlignInside);
    expect(shape.borderRadius, BorderRadius.circular(8));
  });

  testWidgets('圆形封面用圆形描边', (tester) async {
    final decoration = await pumpStroke(
      tester,
      devicePixelRatio: 3,
      circle: true,
    );
    final shape = decoration.shape as CircleBorder;
    expect(shape.side.width, closeTo(1 / 3, 1e-9));
  });
}
