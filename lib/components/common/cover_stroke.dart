import 'package:flutter/material.dart';

import '../../app/theme/app_tokens.dart';

/// 封面上方的 1 物理像素内描边。
///
/// 纯黑封面在暗色底上、纯白封面在浅色底上都会丢失边界；盖一层
/// separator 色的细线即可让封面轮廓始终清晰，且不改变封面尺寸。
class CoverStroke extends StatelessWidget {
  const CoverStroke({
    super.key,
    required this.borderRadius,
    required this.child,
    this.circle = false,
  });

  final double borderRadius;
  final Widget child;

  /// 圆形封面（歌手头像、唱片）。
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final side = BorderSide(
      color: context.tokens.separator,
      width: context.hairline,
      strokeAlign: BorderSide.strokeAlignInside,
    );
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: circle
          ? ShapeDecoration(shape: CircleBorder(side: side))
          : ShapeDecoration(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(borderRadius),
                side: side,
              ),
            ),
      child: child,
    );
  }
}
