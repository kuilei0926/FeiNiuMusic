import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

/// 迷你播放卡片的配色：[fill] 是卡片底色，[progress] 是进度线颜色。
typedef MiniPlayerColors = ({Color fill, Color progress});

/// 卡片沿用封面主色的色相，压低彩度并固定明度：深色下沉到 tone 24、
/// 浅色提到 tone 92，任何封面上的文字对比度都稳定，也不会出现刺眼的
/// 高饱和色块。浅色下进度线用同色相的深色，而不是纯黑。
MiniPlayerColors miniPlayerColors(
  Color? cover,
  Brightness brightness, {
  required Color fallbackFill,
  required Color foreground,
}) {
  final dark = brightness == Brightness.dark;
  if (cover == null) return (fill: fallbackFill, progress: foreground);
  final hct = Hct.fromInt(cover.toARGB32());
  final fill = Hct.from(
    hct.hue,
    math.min(hct.chroma, dark ? 30.0 : 16.0),
    dark ? 24 : 92,
  );
  if (dark) return (fill: Color(fill.toInt()), progress: foreground);
  final line = Hct.from(hct.hue, math.min(hct.chroma, 40.0), 40);
  return (fill: Color(fill.toInt()), progress: Color(line.toInt()));
}
