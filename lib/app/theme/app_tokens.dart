import 'package:flutter/material.dart';

/// 全局颜色令牌：暗色、浅色各一套，挂在 [ThemeData.extensions] 上。
///
/// 页面与组件通过 `context.tokens` 读取，不再写死色值。文字色带透明度，
/// 叠在任何底色（含玻璃、播放页取色背景）上都保持同一层级关系；
/// 各档对比度见 `docs/ui/ui-refresh-plan.md` 与 `test/app_tokens_test.dart`。
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.bgBase,
    required this.surface,
    required this.surfaceHigh,
    required this.separator,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.accent,
    required this.onAccent,
    required this.accentFill,
    required this.onAccentFill,
    required this.glassTint,
  });

  /// 页面底色。
  final Color bgBase;

  /// 分组卡片、列表区块。
  final Color surface;

  /// 输入框、按压态、弹层。
  final Color surfaceHigh;

  /// 分隔线、封面内描边。
  final Color separator;

  /// 标题、正文。
  final Color textPrimary;

  /// 歌手、副标题。
  final Color textSecondary;

  /// 时长、计数、说明文字（仍满足正文对比度）。
  final Color textTertiary;

  /// 仅用于禁用态与占位，不用于需要阅读的文字。
  final Color textDisabled;

  /// 强调文字、选中图标、当前播放行。
  final Color accent;

  /// 以 [accent] 为底时的前景色。
  final Color onAccent;

  /// 实心按钮底色。
  final Color accentFill;

  /// [accentFill] 上的文字色。
  final Color onAccentFill;

  /// 玻璃着色起始值。
  final Color glassTint;

  static const Color _brandBlue = Color(0xFF2563EB);

  static const AppTokens dark = AppTokens(
    bgBase: Color(0xFF080808),
    surface: Color(0xFF1C1C1E),
    surfaceHigh: Color(0xFF2C2C2E),
    separator: Color.from(alpha: 0.12, red: 1, green: 1, blue: 1),
    textPrimary: Color.from(alpha: 0.92, red: 1, green: 1, blue: 1),
    textSecondary: Color.from(alpha: 0.62, red: 1, green: 1, blue: 1),
    textTertiary: Color.from(alpha: 0.50, red: 1, green: 1, blue: 1),
    textDisabled: Color.from(alpha: 0.30, red: 1, green: 1, blue: 1),
    accent: Color(0xFF4D8DFF),
    onAccent: Color(0xFF001A41),
    accentFill: _brandBlue,
    onAccentFill: Color(0xFFFFFFFF),
    glassTint: Color.from(
      alpha: 0.40,
      red: 0x1C / 255,
      green: 0x1C / 255,
      blue: 0x1E / 255,
    ),
  );

  static const AppTokens light = AppTokens(
    bgBase: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFE5E5EA),
    separator: Color.from(alpha: 0.10, red: 0, green: 0, blue: 0),
    textPrimary: Color.from(alpha: 0.88, red: 0, green: 0, blue: 0),
    textSecondary: Color.from(alpha: 0.66, red: 0, green: 0, blue: 0),
    textTertiary: Color.from(alpha: 0.56, red: 0, green: 0, blue: 0),
    textDisabled: Color.from(alpha: 0.30, red: 0, green: 0, blue: 0),
    accent: _brandBlue,
    onAccent: Color(0xFFFFFFFF),
    accentFill: _brandBlue,
    onAccentFill: Color(0xFFFFFFFF),
    glassTint: Color.from(alpha: 0.55, red: 1, green: 1, blue: 1),
  );

  static AppTokens of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// 用户选了种子色或系统取色时，强调色跟随配色方案，中性色不变。
  AppTokens withSchemeAccent(ColorScheme scheme) {
    return copyWith(
      accent: scheme.primary,
      onAccent: scheme.onPrimary,
      accentFill: scheme.primary,
      onAccentFill: scheme.onPrimary,
    );
  }

  /// [color] 叠在 [bgBase] 上的不透明结果，用于需要实色的场合（如 ColorScheme）。
  Color opaqueOnBase(Color color) => Color.alphaBlend(color, bgBase);

  @override
  AppTokens copyWith({
    Color? bgBase,
    Color? surface,
    Color? surfaceHigh,
    Color? separator,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? textDisabled,
    Color? accent,
    Color? onAccent,
    Color? accentFill,
    Color? onAccentFill,
    Color? glassTint,
  }) {
    return AppTokens(
      bgBase: bgBase ?? this.bgBase,
      surface: surface ?? this.surface,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      separator: separator ?? this.separator,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      textDisabled: textDisabled ?? this.textDisabled,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentFill: accentFill ?? this.accentFill,
      onAccentFill: onAccentFill ?? this.onAccentFill,
      glassTint: glassTint ?? this.glassTint,
    );
  }

  List<Color> get _values => [
    bgBase,
    surface,
    surfaceHigh,
    separator,
    textPrimary,
    textSecondary,
    textTertiary,
    textDisabled,
    accent,
    onAccent,
    accentFill,
    onAccentFill,
    glassTint,
  ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AppTokens) return false;
    final a = _values;
    final b = other._values;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_values);

  @override
  AppTokens lerp(covariant AppTokens? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppTokens(
      bgBase: mix(bgBase, other.bgBase),
      surface: mix(surface, other.surface),
      surfaceHigh: mix(surfaceHigh, other.surfaceHigh),
      separator: mix(separator, other.separator),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textTertiary: mix(textTertiary, other.textTertiary),
      textDisabled: mix(textDisabled, other.textDisabled),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      accentFill: mix(accentFill, other.accentFill),
      onAccentFill: mix(onAccentFill, other.onAccentFill),
      glassTint: mix(glassTint, other.glassTint),
    );
  }
}

extension AppTokensContext on BuildContext {
  /// 当前主题的颜色令牌；主题未挂载扩展时按明暗回退到默认值。
  AppTokens get tokens {
    final theme = Theme.of(this);
    return theme.extension<AppTokens>() ?? AppTokens.of(theme.brightness);
  }

  /// 1 个物理像素的线宽，用于分隔线与描边，任何屏幕上都不会发虚。
  double get hairline => 1 / MediaQuery.devicePixelRatioOf(this);
}

/// 圆角：全站只用这 6 档。
abstract final class AppRadius {
  /// 音质标签、徽标。
  static const double xs = 4;

  /// 列表封面、小按钮。
  static const double sm = 8;

  /// 网格封面、输入框、按钮。
  static const double md = 12;

  /// 卡片、设置分组、播放页封面。
  static const double lg = 16;

  /// 底部面板、对话框。
  static const double xl = 24;

  /// 胶囊、圆钮。
  static const double pill = 999;
}

/// 间距：只用 4 的倍数这 7 档。
abstract final class AppSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  /// 手机页面左右边距。
  static const double page = lg;
}

/// 字号：全站只用这 7 档；中文字距一律为 0。颜色由调用方从令牌取。
abstract final class AppType {
  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  /// 一级页面大标题。
  static const TextStyle largeTitle = TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w700,
  );

  /// 分区标题、播放页歌名。
  static const TextStyle title = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
  );

  /// 顶栏标题、卡片标题。
  static const TextStyle headline = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
  );

  /// 列表主标题。
  static const TextStyle body = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
  );

  /// 次要正文、设置项说明。
  static const TextStyle subhead = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
  );

  /// 列表副标题。
  static const TextStyle footnote = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
  );

  /// 标签、徽标、时长；数字等宽。
  static const TextStyle caption = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w500,
    fontFeatures: tabularFigures,
  );
}
