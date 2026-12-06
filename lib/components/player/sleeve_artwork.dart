import 'package:flutter/material.dart';

import 'vinyl_record.dart';

/// 封套与唱片：飞牛音乐的标志。
///
/// 方形封面就是封套，永不裁切；播放时唱片从封套右侧滑出一截，暂停时
/// 收回。只在播放状态变化时动一次，静止时不重绘。整体宽度固定为
/// [widthOf]，滑出/收回不会挤动旁边的文字。
class SleeveArtwork extends StatelessWidget {
  /// 封套边长。
  final double size;
  final bool playing;

  /// 封套内容（方形封面，按 [size] 布局）。
  final Widget cover;

  /// 唱片中心标签（圆形裁切）；为 null 时只有黑胶。
  final Widget? label;

  /// 封面主色，给黑胶带一丝同色系暗调。
  final Color? tint;
  final double borderRadius;

  const SleeveArtwork({
    super.key,
    required this.size,
    required this.playing,
    required this.cover,
    this.label,
    this.tint,
    this.borderRadius = 4,
  });

  /// 唱片滑出的长度。
  static double peekOf(double size) => size * 0.28;

  /// 组件总宽：封套 + 滑出的唱片。
  static double widthOf(double size) => size + peekOf(size);

  @override
  Widget build(BuildContext context) {
    final peek = peekOf(size);
    final disc = size * 0.94;
    final inset = (size - disc) / 2;
    final radius = BorderRadius.circular(borderRadius);
    final shadow = Theme.of(context).shadowColor;
    return SizedBox(
      width: size + peek,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedPositioned(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 560),
            curve: Curves.easeOutCubic,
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
                  label: label ?? const SizedBox.expand(),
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
