import 'package:feiniu_music/components/layout/bottom_island/mini_player_tint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

void main() {
  const fallback = Color(0xFF2C2C2E);
  const foreground = Color(0xEBFFFFFF);

  MiniPlayerColors colors(Color? cover, Brightness brightness) =>
      miniPlayerColors(
        cover,
        brightness,
        fallbackFill: fallback,
        foreground: foreground,
      );

  test('no cover colour falls back to the neutral fill', () {
    final c = colors(null, Brightness.dark);
    expect(c.fill, fallback);
    expect(c.progress, foreground);
  });

  test('loud covers are calmed to a fixed tone with capped chroma', () {
    for (final cover in const [
      Color(0xFFFFEB3B), // 高饱和黄
      Color(0xFFFF1744), // 高饱和红
      Color(0xFF00E5FF), // 高饱和青
    ]) {
      final dark = Hct.fromInt(colors(cover, Brightness.dark).fill.toARGB32());
      expect(dark.tone, closeTo(24, 1));
      expect(dark.chroma, lessThanOrEqualTo(31));
      final light = Hct.fromInt(
        colors(cover, Brightness.light).fill.toARGB32(),
      );
      expect(light.tone, closeTo(92, 1));
      expect(light.chroma, lessThanOrEqualTo(17));
    }
  });

  test('hue follows the cover', () {
    const cover = Color(0xFF1B6F8F);
    final source = Hct.fromInt(cover.toARGB32()).hue;
    final fill = Hct.fromInt(colors(cover, Brightness.dark).fill.toARGB32());
    expect((fill.hue - source).abs(), lessThan(6));
  });

  test('light mode draws progress in a deep shade of the hue, not black', () {
    final line = Hct.fromInt(
      colors(const Color(0xFF1B6F8F), Brightness.light).progress.toARGB32(),
    );
    expect(line.tone, closeTo(40, 1));
    expect(line.chroma, greaterThan(10));
  });
}
