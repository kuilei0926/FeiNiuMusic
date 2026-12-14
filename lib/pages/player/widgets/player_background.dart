import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:signals_flutter/signals_flutter.dart' hide computed;

import '../../../app/services/feiniu/api_client.dart';
import '../../../app/state/settings_performance_state.dart';
import '../../../app/state/song_state.dart';
import '../../../app/utils/route_visibility.dart';

@visibleForTesting
int dynamicGradientFramesPerSecond(TargetPlatform platform) {
  return switch (platform) {
    TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => 8,
    _ => 15,
  };
}

// 桌面端纹理边长：固定小纹理省显存；切歌时交叉淡化，两张常驻。
@visibleForTesting
const int dynamicGradientTextureDimension = 640;

@visibleForTesting
const int dynamicGradientMaxResidentTextures = 2;

@visibleForTesting
const Duration dynamicGradientColorTransitionDuration = Duration(
  milliseconds: 1500,
);

class PlayerBackgroundSettings {
  static const String _prefsPlaybackThemeMode = 'setting_playback_theme_mode';
  static const String _prefsDynamicGradientEnabled = 'dynamic_gradient_enabled';
  static const String _prefsSaturation = 'gradient_saturation';
  static const String _prefsHueShift = 'gradient_hue_shift';
  static const String _prefsRoundCover = 'player_round_cover';
  static const String _prefsRotateCover = 'player_rotate_cover';
  static const String _prefsRotatingRoundCover = 'player_rotating_round_cover';
  static const _prefsImagePath = 'player_background_image_path';
  static const _prefsImageMask = 'player_background_image_mask';
  static const _prefsImageBlur = 'player_background_image_blur';

  static final imagePath = ValueNotifier<String?>(null);
  static final imageMaskOpacity = ValueNotifier<double>(0.4);
  static final imageBlurSigma = ValueNotifier<double>(0);

  static final ValueNotifier<ThemeMode> playbackThemeMode = ValueNotifier(
    ThemeMode.system,
  );
  static final ValueNotifier<bool> dynamicGradientEnabled = ValueNotifier(true);
  static final ValueNotifier<double> saturation = ValueNotifier(1.2);

  /// 默认色相偏移：小角度做同色系渐变，避免混入近互补色显得杂乱。
  static const double defaultHueShift = 30.0;

  static final ValueNotifier<double> hueShift = ValueNotifier(defaultHueShift);
  /// 默认样式的黑胶封套开关，与旋转封面样式的圆形裁切独立。
  static final ValueNotifier<bool> roundCover = ValueNotifier(true);
  static final ValueNotifier<bool> rotatingRoundCover = ValueNotifier(true);
  static final ValueNotifier<bool> rotateCover = ValueNotifier(true);

  /// 生效的动态流光：流畅模式下关闭，播放页回退为静态底色
  /// （全屏逐帧重绘在弱 GPU 上开销最大）。
  static bool get effectiveDynamicGradient =>
      dynamicGradientEnabled.value &&
      !AppPerformanceSettings.streamlinedMode.value;

  /// 生效的封面旋转：流畅模式下关闭，避免播放时持续逐帧刷新。
  static bool get effectiveRotateCover =>
      rotateCover.value && !AppPerformanceSettings.streamlinedMode.value;

  static Future<void>? _loading;

  static ThemeMode _modeFromString(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static String _modeToString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  static Future<void> ensureLoaded() => _loading ??= _doLoad();

  static Future<void> _doLoad() async {
    final prefs = await SharedPreferences.getInstance();
    imagePath.value = prefs.getString(_prefsImagePath);
    imageMaskOpacity.value = (prefs.getDouble(_prefsImageMask) ?? 0.4).clamp(
      0.0,
      1.0,
    );
    imageBlurSigma.value = (prefs.getDouble(_prefsImageBlur) ?? 0).clamp(
      0.0,
      32.0,
    );
    playbackThemeMode.value = _modeFromString(
      prefs.getString(_prefsPlaybackThemeMode),
    );
    dynamicGradientEnabled.value =
        prefs.getBool(_prefsDynamicGradientEnabled) ?? true;
    saturation.value = prefs.getDouble(_prefsSaturation) ?? 1.2;
    hueShift.value = prefs.getDouble(_prefsHueShift) ?? defaultHueShift;
    // 默认黑胶唱片样式并旋转。
    roundCover.value = prefs.getBool(_prefsRoundCover) ?? true;
    rotatingRoundCover.value =
        prefs.getBool(_prefsRotatingRoundCover) ?? true;
    rotateCover.value = prefs.getBool(_prefsRotateCover) ?? true;
  }

  static Future<void> setImagePath(String? path) async {
    final prefs = await SharedPreferences.getInstance();
    final next = path == null || path.trim().isEmpty ? null : path;
    if (next == null) {
      await prefs.remove(_prefsImagePath);
    } else {
      await prefs.setString(_prefsImagePath, next);
    }
    imagePath.value = next;
  }

  static Future<void> setImageMaskOpacity(double value) async {
    final next = value.isFinite ? value.clamp(0.0, 1.0) : 0.4;
    imageMaskOpacity.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefsImageMask, next);
  }

  static Future<void> setImageBlurSigma(double value) async {
    final next = value.isFinite ? value.clamp(0.0, 32.0) : 0.0;
    imageBlurSigma.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefsImageBlur, next);
  }

  @visibleForTesting
  static void resetForTest() {
    _loading = null;
    playbackThemeMode.value = ThemeMode.system;
    dynamicGradientEnabled.value = true;
    saturation.value = 1.2;
    hueShift.value = defaultHueShift;
    roundCover.value = true;
    rotatingRoundCover.value = true;
    rotateCover.value = true;
    imagePath.value = null;
    imageMaskOpacity.value = 0.4;
    imageBlurSigma.value = 0;
  }

  static Future<void> setPlaybackThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsPlaybackThemeMode, _modeToString(mode));
    playbackThemeMode.value = mode;
  }

  static Future<void> setDynamicGradientEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsDynamicGradientEnabled, enabled);
    dynamicGradientEnabled.value = enabled;
  }

  static Future<void> setSaturation(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefsSaturation, value);
    saturation.value = value;
  }

  static Future<void> setHueShift(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefsHueShift, value);
    hueShift.value = value;
  }

  static Future<void> setRoundCover(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsRoundCover, value);
    roundCover.value = value;
  }

  static Future<void> setRotatingRoundCover(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsRotatingRoundCover, value);
    rotatingRoundCover.value = value;
  }

  static Future<void> setRotateCover(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsRotateCover, value);
    rotateCover.value = value;
  }
}

class PlayerBackground extends StatefulWidget {
  final Signal<SongEntity?> songSignal;

  /// When set, the aurora/fallback base color is derived from this color instead
  /// of the current song's cover. Used by the 流光 settings preview so it follows
  /// the sample cover shown there rather than whatever song is playing.
  final Color? dominantColor;
  final bool useCustomImage;

  const PlayerBackground({
    super.key,
    required this.songSignal,
    this.dominantColor,
    this.useCustomImage = true,
  });

  @override
  State<PlayerBackground> createState() => _PlayerBackgroundState();
}

class PlayerTheme extends StatelessWidget {
  final Widget child;

  const PlayerTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        PlayerBackgroundSettings.playbackThemeMode,
        PlayerCoverColor.instance.color,
      ]),
      builder: (context, _) {
        final mode = PlayerBackgroundSettings.playbackThemeMode.value;
        final brightness = playerBrightnessForMode(context, mode);
        final coverColor = PlayerCoverColor.instance.color.value;
        final base = Theme.of(context);
        if (coverColor == null && base.brightness == brightness) {
          return child;
        }
        // 以封面主色为种子：控件强调色与封面/流光背景同色系。
        final scheme = _playerSchemeFor(
          coverColor ?? base.colorScheme.primary,
          brightness,
        );
        return Theme(
          data: base.copyWith(
            brightness: brightness,
            colorScheme: scheme,
            iconTheme: base.iconTheme.copyWith(color: scheme.onSurface),
            textTheme: base.textTheme.apply(
              bodyColor: scheme.onSurface,
              displayColor: scheme.onSurface,
            ),
          ),
          child: child,
        );
      },
    );
  }
}

ColorScheme? _cachedPlayerScheme;
Color? _cachedPlayerSchemeSeed;
Brightness? _cachedPlayerSchemeBrightness;

ColorScheme _playerSchemeFor(Color seed, Brightness brightness) {
  final cached = _cachedPlayerScheme;
  if (cached != null &&
      _cachedPlayerSchemeSeed == seed &&
      _cachedPlayerSchemeBrightness == brightness) {
    return cached;
  }
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  _cachedPlayerScheme = scheme;
  _cachedPlayerSchemeSeed = seed;
  _cachedPlayerSchemeBrightness = brightness;
  return scheme;
}

/// 当前播放歌曲封面的主色，播放页背景、播放页主题与封面阴影共用。
///
/// 由 [PlayerBackground] 按当前歌曲的 coverId 驱动；切歌取色期间保留上一首
/// 的颜色，新颜色到达后背景再平滑过渡，避免先闪回主题色再跳到新色。
class PlayerCoverColor {
  PlayerCoverColor._();

  static final PlayerCoverColor instance = PlayerCoverColor._();

  static const int _cacheLimit = 128;

  final ValueNotifier<Color?> color = ValueNotifier(null);
  final Map<String, Color> _cache = {};
  final Map<String, Future<Color?>> _inflight = {};
  String? _coverId;

  /// 切换跟踪的封面。会同步通知监听者，不要在 build 阶段直接调用。
  Future<void> track(String? coverId) async {
    if (_coverId == coverId) return;
    _coverId = coverId;
    if (coverId == null || coverId.isEmpty) {
      color.value = null;
      return;
    }
    final cached = _cache[coverId];
    if (cached != null) {
      color.value = cached;
      return;
    }
    final next = await (_inflight[coverId] ??= _computeCoverColor(coverId));
    _inflight.remove(coverId);
    if (next != null) {
      if (_cache.length >= _cacheLimit) {
        // Insertion-ordered map: evict the oldest entry to bound memory.
        _cache.remove(_cache.keys.first);
      }
      _cache[coverId] = next;
    }
    if (_coverId != coverId) return;
    color.value = next;
  }

  @visibleForTesting
  void resetForTest() {
    _coverId = null;
    _cache.clear();
    _inflight.clear();
    color.value = null;
  }

  Future<Color?> _computeCoverColor(String coverId) async {
    final dio = Dio();
    try {
      final api = FeiNiuApiClient.instance;
      // 仅用于取主色调的下采样（非显示），刻意用小图节省带宽与解码；
      // 不参与封面显示的缓存复用。
      final url = api.coverUrl(coverId, size: 64);
      final response = await dio.get(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: api.authHeaders(),
        ),
      );
      final bytes = response.data as Uint8List;
      return await dominantImageColor(bytes);
    } catch (error) {
      if (kDebugMode) debugPrint('Cover color extraction failed: $error');
      return null;
    } finally {
      dio.close(force: true);
    }
  }
}

class _PlayerBackgroundState extends State<PlayerBackground> {
  String? _trackedCoverId;

  @override
  void initState() {
    super.initState();
    PlayerBackgroundSettings.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Watch.builder(
      builder: (context) {
        final song = widget.songSignal.value;
        return AnimatedBuilder(
          animation: Listenable.merge([
            PlayerCoverColor.instance.color,
            PlayerBackgroundSettings.playbackThemeMode,
            PlayerBackgroundSettings.dynamicGradientEnabled,
            AppPerformanceSettings.streamlinedMode,
            PlayerBackgroundSettings.saturation,
            PlayerBackgroundSettings.hueShift,
            PlayerBackgroundSettings.imagePath,
            PlayerBackgroundSettings.imageMaskOpacity,
            PlayerBackgroundSettings.imageBlurSigma,
          ]),
          builder: (context, _) {
            final customPath = widget.useCustomImage
                ? PlayerBackgroundSettings.imagePath.value
                : null;
            if (customPath == null || customPath.trim().isEmpty) {
              _handleCoverChange(song?.coverId);
            }
            final playbackMode =
                PlayerBackgroundSettings.playbackThemeMode.value;
            final dynamicEnabled =
                PlayerBackgroundSettings.effectiveDynamicGradient;
            final saturation = PlayerBackgroundSettings.saturation.value;
            final hueShift = PlayerBackgroundSettings.hueShift.value;
            final preferLight = _preferLightBackground(context, playbackMode);
            final surface = _tintSurface(scheme.surface, preferLight);
            final dominant =
                widget.dominantColor ??
                PlayerCoverColor.instance.color.value ??
                scheme.primary;
            final baseColor = _adjustBackground(dominant, preferLight);
            final Widget fallback = dynamicEnabled
                ? _DynamicGradientBackground(
                    baseColor: baseColor,
                    saturation: saturation,
                    hueShift: hueShift,
                  )
                : _FallbackBackground(
                    color: Color.lerp(surface, baseColor, 0.58) ?? surface,
                  );
            if (customPath == null || customPath.trim().isEmpty) {
              return fallback;
            }
            return _PlayerImageBackground(
              path: customPath,
              maskColor: preferLight ? Colors.white : Colors.black,
              maskOpacity: PlayerBackgroundSettings.imageMaskOpacity.value,
              // 流畅模式：自定义播放页背景图不做全屏模糊。
              blurSigma: AppPerformanceSettings.streamlinedMode.value
                  ? 0
                  : PlayerBackgroundSettings.imageBlurSigma.value,
              fallback: fallback,
            );
          },
        );
      },
    );
  }

  void _handleCoverChange(String? coverId) {
    // When a fixed dominant color is supplied (e.g. the 流光 preview), the song
    // cover never drives the background, so skip the file probe entirely.
    if (widget.dominantColor != null) return;
    if (_trackedCoverId == coverId) return;
    _trackedCoverId = coverId;
    // track() 会同步通知监听者（含祖先的 PlayerTheme），build 阶段不能直接调。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      PlayerCoverColor.instance.track(coverId);
    });
  }
}

/// Dominant color of decoded image [bytes], downscaled for speed.
/// Shared by the live cover probe and the asset-based preview probe.
Future<Color?> dominantImageColor(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: 48,
    targetHeight: 48,
  );
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      final list = data.buffer.asUint8List();
      final pixels = <int>[];
      for (var i = 0; i + 3 < list.length; i += 4) {
        if (list[i + 3] < 10) continue;
        pixels.add(
          0xFF000000 | (list[i] << 16) | (list[i + 1] << 8) | list[i + 2],
        );
      }
      return await dominantColorFromPixels(pixels);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// 从 ARGB 像素中挑选最有代表性的颜色。
///
/// 先量化成少量色块，再按「占比 + 色彩饱满度」打分（Material You 同款
/// 算法），多色封面不会被平均成灰/泥色；黑白/低饱和封面没有合格色块时，
/// 退回平均色。
@visibleForTesting
Future<Color?> dominantColorFromPixels(List<int> argbPixels) async {
  if (argbPixels.isEmpty) return null;
  var r = 0;
  var g = 0;
  var b = 0;
  for (final argb in argbPixels) {
    r += (argb >> 16) & 0xFF;
    g += (argb >> 8) & 0xFF;
    b += argb & 0xFF;
  }
  final n = argbPixels.length;
  final average = 0xFF000000 | ((r ~/ n) << 16) | ((g ~/ n) << 8) | (b ~/ n);
  final quantized = await QuantizerCelebi().quantize(argbPixels, 64);
  final ranked = Score.score(
    quantized.colorToCount,
    desired: 1,
    fallbackColorARGB: average,
  );
  return Color(ranked.isEmpty ? average : ranked.first);
}

/// Dominant color of a bundled asset image, for previews that want the aurora to
/// follow a sample cover instead of the currently playing song.
Future<Color?> dominantColorFromAsset(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    return await dominantImageColor(data.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

class _PlayerImageBackground extends StatelessWidget {
  final String path;
  final Color maskColor;
  final double maskOpacity;
  final double blurSigma;
  final Widget fallback;

  const _PlayerImageBackground({
    required this.path,
    required this.maskColor,
    required this.maskOpacity,
    required this.blurSigma,
    required this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(1, 2560);
    Widget image = Image.file(
      File(path),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: width,
      errorBuilder: (context, error, stack) {
        if (kDebugMode) debugPrint('Player background image failed: $error');
        return fallback;
      },
    );
    if (blurSigma > 0) {
      image = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: image,
      );
    }
    return ClipRect(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: maskColor, child: image),
            ColoredBox(color: maskColor.withValues(alpha: maskOpacity)),
          ],
        ),
      ),
    );
  }
}

bool _preferLightBackground(BuildContext context, ThemeMode mode) {
  return playerBrightnessForMode(context, mode) == Brightness.light;
}

Brightness playerBrightnessForMode(BuildContext context, ThemeMode mode) {
  if (mode == ThemeMode.system) {
    return Theme.of(context).brightness;
  }
  return mode == ThemeMode.light ? Brightness.light : Brightness.dark;
}

Color _adjustBackground(Color color, bool preferLightBackground) {
  final hsl = HSLColor.fromColor(color);
  var lightness = hsl.lightness;
  if (preferLightBackground) {
    if (lightness < 0.78) {
      lightness = 0.78;
    }
    if (lightness > 0.92) {
      lightness = 0.92;
    }
  } else {
    if (lightness > 0.32) {
      lightness = 0.32;
    }
    if (lightness < 0.18) {
      lightness = 0.18;
    }
  }
  return hsl.withLightness(lightness).toColor();
}

Color _tintSurface(Color surface, bool preferLight) {
  return Color.lerp(surface, preferLight ? Colors.white : Colors.black, 0.18)!;
}

class _FallbackBackground extends StatelessWidget {
  final Color color;

  const _FallbackBackground({required this.color});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color,
            Color.lerp(color, scheme.surfaceContainer, 0.22) ?? color,
            Color.lerp(color, scheme.surface, 0.12) ?? color,
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
    );
  }
}

// 桌面端固定小纹理省显存；移动端全屏矢量绘制画质好。
class _DynamicGradientBackground extends StatelessWidget {
  final Color baseColor;
  final double saturation;
  final double hueShift;

  const _DynamicGradientBackground({
    required this.baseColor,
    required this.saturation,
    required this.hueShift,
  });

  @override
  Widget build(BuildContext context) {
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => _TextureGradientBackground(
        baseColor: baseColor,
        saturation: saturation,
        hueShift: hueShift,
      ),
      _ => _VectorGradientBackground(
        baseColor: baseColor,
        saturation: saturation,
        hueShift: hueShift,
      ),
    };
  }
}

/// 桌面端：固定 640px 纹理 + Transform 复用，避免全屏逐帧重绘占内存。
class _TextureGradientBackground extends StatefulWidget {
  final Color baseColor;
  final double saturation;
  final double hueShift;

  const _TextureGradientBackground({
    required this.baseColor,
    required this.saturation,
    required this.hueShift,
  });

  @override
  State<_TextureGradientBackground> createState() =>
      _TextureGradientBackgroundState();
}

class _TextureGradientBackgroundState extends State<_TextureGradientBackground>
    with TickerProviderStateMixin, AppRouteVisibilityMixin {
  static const Duration _animationDuration = Duration(seconds: 22);

  late final AnimationController _controller;
  late final AnimationController _colorTransitionController;
  ui.Image? _texture;
  ui.Image? _previousTexture;
  bool? _textureIsDark;
  int _textureGeneration = 0;

  @override
  AnimationController get visibilityController => _controller;

  @override
  Iterable<AnimationController> get additionalVisibilityControllers => [
    _colorTransitionController,
  ];

  @override
  void initState() {
    super.initState();
    // One slow loop drives all blob drift; long period keeps it calm/premium.
    _controller = AnimationController(vsync: this, duration: _animationDuration)
      ..repeat();
    _colorTransitionController =
        AnimationController(
          vsync: this,
          duration: dynamicGradientColorTransitionDuration,
          value: 1,
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) {
            _disposePreviousTexture();
          }
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_textureIsDark != isDark) {
      _textureIsDark = isDark;
      _regenerateTexture(isDark, animateTransition: _texture != null);
    }
  }

  @override
  void didUpdateWidget(covariant _TextureGradientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.baseColor != widget.baseColor ||
        oldWidget.saturation != widget.saturation ||
        oldWidget.hueShift != widget.hueShift) {
      final baseColorChanged = oldWidget.baseColor != widget.baseColor;
      _regenerateTexture(
        _textureIsDark ?? Theme.of(context).brightness == Brightness.dark,
        animateTransition: baseColorChanged,
      );
    }
  }

  Future<void> _regenerateTexture(
    bool isDark, {
    bool animateTransition = false,
  }) async {
    final generation = ++_textureGeneration;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final size = Size.square(dynamicGradientTextureDimension.toDouble());
    _AuroraPainter(
      t: 0.18,
      base: widget.baseColor,
      saturation: widget.saturation,
      hueShift: widget.hueShift,
      isDark: isDark,
    ).paint(canvas, size);
    final picture = recorder.endRecording();
    late final ui.Image image;
    try {
      image = await picture.toImage(
        dynamicGradientTextureDimension,
        dynamicGradientTextureDimension,
      );
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Failed to create player background texture: $error');
      }
      return;
    } finally {
      picture.dispose();
    }
    if (!mounted || generation != _textureGeneration) {
      image.dispose();
      return;
    }
    final current = _texture;
    if (animateTransition && current != null) {
      final superseded = _previousTexture;
      setState(() {
        _previousTexture = current;
        _texture = image;
      });
      _colorTransitionController.forward(from: 0);
      if (superseded != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => superseded.dispose(),
        );
      }
    } else {
      final previous = _previousTexture;
      _previousTexture = null;
      setState(() => _texture = image);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        previous?.dispose();
        current?.dispose();
      });
    }
  }

  void _disposePreviousTexture() {
    final previous = _previousTexture;
    if (previous == null) return;
    if (mounted) {
      setState(() => _previousTexture = null);
    } else {
      _previousTexture = null;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  @override
  void resumeVisibilityAnimation() {
    _controller.repeat();
    if (_colorTransitionController.value < 1) {
      _colorTransitionController.forward();
    }
  }

  @override
  void dispose() {
    _textureGeneration++;
    _previousTexture?.dispose();
    _texture?.dispose();
    _colorTransitionController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texture = _texture;
    if (texture == null) {
      return ColoredBox(color: widget.baseColor);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        return ClipRect(
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _controller,
              _colorTransitionController,
            ]),
            builder: (context, child) {
              final t = _controller.value;
              final angle = 0.025 * math.sin(2 * math.pi * t);
              final offset = Offset(
                constraints.maxWidth * 0.025 * math.sin(2 * math.pi * t),
                constraints.maxHeight * 0.025 * math.cos(2 * math.pi * t),
              );
              return Transform.translate(
                offset: offset,
                child: Transform.rotate(
                  angle: angle,
                  child: Transform.scale(
                    scale: 1.12,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_previousTexture != null)
                          _textureWidget(_previousTexture!),
                        Opacity(
                          opacity: _previousTexture == null
                              ? 1
                              : _colorTransitionController.value,
                          child: _textureWidget(texture),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _textureWidget(ui.Image image) {
    return RepaintBoundary(
      child: RawImage(
        image: image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
      ),
    );
  }
}

/// 移动端：全屏矢量绘制，屏幕小、开销低、画质最好。
class _VectorGradientBackground extends StatefulWidget {
  final Color baseColor;
  final double saturation;
  final double hueShift;

  const _VectorGradientBackground({
    required this.baseColor,
    required this.saturation,
    required this.hueShift,
  });

  @override
  State<_VectorGradientBackground> createState() =>
      _VectorGradientBackgroundState();
}

class _VectorGradientBackgroundState extends State<_VectorGradientBackground>
    with TickerProviderStateMixin, AppRouteVisibilityMixin {
  static const Duration _animationDuration = Duration(seconds: 22);

  late AnimationController _controller;
  late final AnimationController _colorTransitionController;
  late final int _phaseSteps;
  late Color _fromColor;

  @override
  AnimationController get visibilityController => _controller;

  @override
  Iterable<AnimationController> get additionalVisibilityControllers => [
    _colorTransitionController,
  ];

  @override
  void initState() {
    super.initState();
    _fromColor = widget.baseColor;
    _phaseSteps =
        _animationDuration.inSeconds *
        dynamicGradientFramesPerSecond(defaultTargetPlatform);
    // One slow loop drives all blob drift; long period keeps it calm/premium.
    _controller = AnimationController(vsync: this, duration: _animationDuration)
      ..repeat();
    // 切歌换色：从当前显示的颜色平滑过渡到新封面色，而不是瞬间跳变。
    _colorTransitionController = AnimationController(
      vsync: this,
      duration: dynamicGradientColorTransitionDuration,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant _VectorGradientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.baseColor != widget.baseColor) {
      _fromColor = _currentBaseColor(oldWidget.baseColor);
      _colorTransitionController.forward(from: 0);
    }
  }

  Color _currentBaseColor(Color target) {
    final progress = Curves.easeInOut.transform(
      _colorTransitionController.value,
    );
    return Color.lerp(_fromColor, target, progress) ?? target;
  }

  @override
  void resumeVisibilityAnimation() {
    _controller.repeat();
    if (_colorTransitionController.value < 1) {
      _colorTransitionController.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _colorTransitionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: Listenable.merge([_controller, _colorTransitionController]),
      builder: (context, _) {
        final t =
            (_controller.value * _phaseSteps).floorToDouble() / _phaseSteps;
        return CustomPaint(
          size: Size.infinite,
          painter: _AuroraPainter(
            t: t,
            base: _currentBaseColor(widget.baseColor),
            saturation: widget.saturation,
            hueShift: widget.hueShift,
            isDark: isDark,
          ),
        );
      },
    );
  }
}

/// Soft flowing "aurora" of drifting radial color blobs over a base gradient.
/// Replaces the old flat sliding linear gradient.
class _AuroraPainter extends CustomPainter {
  final double t;
  final Color base;
  final double saturation;
  final double hueShift;
  final bool isDark;

  _AuroraPainter({
    required this.t,
    required this.base,
    required this.saturation,
    required this.hueShift,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final hsl = HSLColor.fromColor(base);
    final s = (hsl.saturation * saturation).clamp(0.18, 1.0);

    // Base gradient fill.
    final bgTop = hsl.withSaturation(s).toColor();
    final bgBottom = hsl
        .withSaturation((s * 0.85).clamp(0.0, 1.0))
        .withLightness(
          (hsl.lightness + (isDark ? -0.04 : 0.03)).clamp(0.0, 1.0),
        )
        .toColor();
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [
          bgTop,
          bgBottom,
        ]),
    );

    final colors = _palette(hsl, s);
    final blobAlpha = isDark ? 0.50 : 0.34;
    for (var i = 0; i < colors.length; i++) {
      final center = _blobCenter(i, size);
      final radius =
          size.shortestSide *
          (0.62 + 0.10 * math.sin(2 * math.pi * t + i * 1.3));
      final c = colors[i];
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            c.withValues(alpha: blobAlpha),
            c.withValues(alpha: blobAlpha * 0.45),
            c.withValues(alpha: 0.0),
          ],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawCircle(center, radius, paint);
    }
  }

  Offset _blobCenter(int i, Size size) {
    final phase = i * 1.7;
    final fx = 0.55 + i * 0.13;
    final fy = 0.70 + i * 0.11;
    final cx =
        size.width * (0.5 + 0.40 * math.sin(2 * math.pi * t * fx + phase));
    final cy =
        size.height *
        (0.45 + 0.38 * math.cos(2 * math.pi * t * fy + phase * 1.3));
    return Offset(cx, cy);
  }

  List<Color> _palette(HSLColor hsl, double s) {
    final sat = s.clamp(0.28, 1.0);
    Color mk(double deltaHue, double deltaLight) {
      return HSLColor.fromAHSL(
        1.0,
        (hsl.hue + deltaHue) % 360,
        sat,
        (hsl.lightness + deltaLight).clamp(isDark ? 0.18 : 0.62, 0.96),
      ).toColor();
    }

    final shift = hueShift.clamp(0.0, 180.0);
    return [
      mk(0, isDark ? 0.06 : 0.0),
      mk(shift, isDark ? 0.0 : 0.04),
      mk(-shift, isDark ? 0.10 : -0.02),
      mk(shift * 1.7, isDark ? 0.03 : 0.02),
    ];
  }

  @override
  bool shouldRepaint(_AuroraPainter old) {
    return old.t != t ||
        old.base != base ||
        old.saturation != saturation ||
        old.hueShift != hueShift ||
        old.isDark != isDark;
  }
}
