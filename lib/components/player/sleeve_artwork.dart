import 'package:flutter/material.dart';

import 'vinyl_record.dart';

/// 封套与唱片：飞牛音乐的标志。
///
/// 方形封面就是封套，永不裁切；播放时唱片从封套右侧滑出一截，暂停时
/// 收回。唱片标签是一枚封面主色的纯色圆片，不重复封面图案。唱片不转：
/// 纹路是同心圆，转了也看不出，只会每帧重绘。只在播放状态变化时动一次，
/// 静止时不重绘。整体宽度固定为 [widthOf]，滑出/收回不会挤动旁边的文字。
class SleeveArtwork extends StatelessWidget {
  /// 封套边长。
  final double size;
  final bool playing;

  /// 封套内容（方形封面，按 [size] 布局）。
  final Widget cover;

  /// 封面主色：标签的颜色，也给黑胶带一丝同色系暗调。
  final Color? tint;
  final double borderRadius;

  /// 封套额外的投影（大尺寸时用来把封套托离背景）。
  final List<BoxShadow> shadows;

  const SleeveArtwork({
    super.key,
    required this.size,
    required this.playing,
    required this.cover,
    this.tint,
    this.borderRadius = 4,
    this.shadows = const [],
  });

  /// 唱片滑出/收回的节奏；外层跟着唱片一起移动时用同一节奏。
  static const Duration motion = Duration(milliseconds: 560);
  static const Curve motionCurve = Curves.easeOutCubic;

  /// 唱片直径占封套边长的比例：略小于封套，收回时完全藏在封套里。
  static const double discRatio = 0.94;

  /// 唱片滑出的长度占封套边长的比例。
  static const double peekRatio = 0.28;

  /// 唱片滑出的长度。
  static double peekOf(double size) => size * peekRatio;

  /// 组件总宽：封套 + 滑出的唱片。
  static double widthOf(double size) => size + peekOf(size);

  @override
  Widget build(BuildContext context) {
    final peek = peekOf(size);
    final disc = size * discRatio;
    final inset = (size - disc) / 2;
    final radius = BorderRadius.circular(borderRadius);
    final theme = Theme.of(context);
    final shadow = theme.shadowColor;
    final labelColor = tint ?? theme.colorScheme.outline;
    return SizedBox(
      width: size + peek,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedPositioned(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : motion,
            curve: motionCurve,
            left: playing ? inset + peek : inset,
            top: inset,
            width: disc,
            height: disc,
            child: Stack(
              key: const ValueKey('sleeve-record'),
              alignment: Alignment.center,
              children: [
                VinylRecordDisc(
                  size: disc,
                  tint: tint,
                  label: ColoredBox(color: labelColor),
                ),
                VinylRecordGloss(size: disc),
              ],
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: size,
            height: size,
            child: DecoratedBox(
              // 封套压在唱片上的一道侧影，交代前后关系。
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  ...shadows,
                  BoxShadow(
                    color: shadow.withValues(alpha: 0.45),
                    blurRadius: size * 0.08,
                    offset: Offset(size * 0.03, 0),
                  ),
                ],
              ),
              child: ClipRRect(borderRadius: radius, child: cover),
            ),
          ),
        ],
      ),
    );
  }
}
