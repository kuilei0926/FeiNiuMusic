import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/app/theme/app_visual_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color foreground, Color background) {
  final fg = Color.alphaBlend(foreground, background).computeLuminance();
  final bg = background.computeLuminance();
  final hi = fg > bg ? fg : bg;
  final lo = fg > bg ? bg : fg;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const wcagBody = 4.5;

  for (final (name, tokens) in [
    ('dark', AppTokens.dark),
    ('light', AppTokens.light),
  ]) {
    group('$name 令牌对比度', () {
      final backgrounds = {
        'bgBase': tokens.bgBase,
        'surface': tokens.surface,
        'surfaceHigh': tokens.surfaceHigh,
      };
      final texts = {
        'textPrimary': tokens.textPrimary,
        'textSecondary': tokens.textSecondary,
        'textTertiary': tokens.textTertiary,
      };
      for (final bg in backgrounds.entries) {
        for (final text in texts.entries) {
          test('${text.key} 在 ${bg.key} 上 ≥ 4.5:1', () {
            expect(
              _contrast(text.value, bg.value),
              greaterThanOrEqualTo(wcagBody),
            );
          });
        }
      }

      test('accent 在 bgBase 与 surface 上 ≥ 4.5:1', () {
        expect(_contrast(tokens.accent, tokens.bgBase), greaterThan(wcagBody));
        expect(_contrast(tokens.accent, tokens.surface), greaterThan(wcagBody));
      });

      test('onAccent / onAccentFill 在各自底色上 ≥ 4.5:1', () {
        expect(
          _contrast(tokens.onAccent, tokens.accent),
          greaterThan(wcagBody),
        );
        expect(
          _contrast(tokens.onAccentFill, tokens.accentFill),
          greaterThan(wcagBody),
        );
      });

      test('textDisabled 比 textTertiary 更弱', () {
        expect(tokens.textDisabled.a, lessThan(tokens.textTertiary.a));
      });
    });
  }

  group('主题接线', () {
    ThemeData build(Brightness brightness, {required bool brandAccent}) {
      final source = ColorScheme.fromSeed(
        seedColor: const Color(0xFFE11D48),
        brightness: brightness,
      );
      return buildMiuixMaterialTheme(
        ThemeData(colorScheme: source, useMaterial3: true),
        source,
        brandAccent: brandAccent,
      );
    }

    test('品牌强调色：primary 与扩展都用令牌', () {
      for (final brightness in Brightness.values) {
        final theme = build(brightness, brandAccent: true);
        final expected = AppTokens.of(brightness);
        expect(theme.extension<AppTokens>(), expected);
        expect(theme.colorScheme.primary, expected.accent);
        expect(theme.colorScheme.onPrimary, expected.onAccent);
        expect(theme.scaffoldBackgroundColor, expected.bgBase);
        expect(theme.colorScheme.surface, expected.surface);
        expect(theme.colorScheme.outline, expected.separator);
      }
    });

    test('自定义种子色：强调色跟随配色方案，中性色仍用令牌', () {
      for (final brightness in Brightness.values) {
        final source = ColorScheme.fromSeed(
          seedColor: const Color(0xFFE11D48),
          brightness: brightness,
        );
        final theme = build(brightness, brandAccent: false);
        final tokens = theme.extension<AppTokens>()!;
        expect(theme.colorScheme.primary, source.primary);
        expect(tokens.accent, source.primary);
        expect(tokens.accentFill, source.primary);
        expect(tokens.bgBase, AppTokens.of(brightness).bgBase);
        expect(theme.colorScheme.surface, AppTokens.of(brightness).surface);
      }
    });

    test('onSurface 为不透明色，避免当填充色时透出底色', () {
      for (final brightness in Brightness.values) {
        final theme = build(brightness, brandAccent: true);
        expect(theme.colorScheme.onSurface.a, 1.0);
        expect(theme.colorScheme.onSurfaceVariant.a, 1.0);
      }
    });

    testWidgets('context.tokens 读取主题扩展，缺省时按明暗回退', (tester) async {
      AppTokens? fromTheme;
      AppTokens? fallback;
      await tester.pumpWidget(
        Theme(
          data: build(Brightness.dark, brandAccent: true),
          child: Builder(
            builder: (context) {
              fromTheme = context.tokens;
              return Theme(
                data: ThemeData(brightness: Brightness.light),
                child: Builder(
                  builder: (context) {
                    fallback = context.tokens;
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
      expect(fromTheme, AppTokens.dark);
      expect(fallback, AppTokens.light);
    });
  });

  test('lerp 两端返回端点值', () {
    expect(AppTokens.dark.lerp(AppTokens.light, 0), AppTokens.dark);
    expect(AppTokens.dark.lerp(AppTokens.light, 1), AppTokens.light);
  });
}
