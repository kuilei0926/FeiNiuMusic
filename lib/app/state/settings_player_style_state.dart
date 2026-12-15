import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_performance_state.dart';

enum PlayerStylePreset {
  classic,
  poster,
  immersive,
  magazine,
  vinyl,
  cassette,
  silk,
  planet,
  pendolo,
  rotating,
}

extension PlayerStylePresetLabel on PlayerStylePreset {
  String get label {
    switch (this) {
      case PlayerStylePreset.classic:
        return '默认';
      case PlayerStylePreset.poster:
        return '海报歌词';
      case PlayerStylePreset.immersive:
        return '星尘';
      case PlayerStylePreset.magazine:
        return '杂志排版';
      case PlayerStylePreset.vinyl:
        return '黑胶唱机';
      case PlayerStylePreset.cassette:
        return '卡带';
      case PlayerStylePreset.silk:
        return '丝绸封面';
      case PlayerStylePreset.planet:
        return '粒子星球';
      case PlayerStylePreset.pendolo:
        return '时针';
      case PlayerStylePreset.rotating:
        return '旋转封面';
    }
  }

  String get description {
    switch (this) {
      case PlayerStylePreset.classic:
        return '沿用当前播放器布局';
      case PlayerStylePreset.poster:
        return '大封面海报与底部控制';
      case PlayerStylePreset.immersive:
        return '沉浸点阵与双语歌词';
      case PlayerStylePreset.magazine:
        return '衬线标题与留白';
      case PlayerStylePreset.vinyl:
        return '旋转唱片与唱臂';
      case PlayerStylePreset.cassette:
        return '卡带双盘芯与封面贴纸';
      case PlayerStylePreset.silk:
        return '起伏的专辑织纹';
      case PlayerStylePreset.planet:
        return '环绕流动的粒子';
      case PlayerStylePreset.pendolo:
        return '机械刻度与弧形歌词';
      case PlayerStylePreset.rotating:
        return '圆形专辑封面随播放缓慢旋转';
    }
  }
}

class PlayerStyleSettings {
  static const String _prefsStylePreset = 'player_style_preset';

  static final ValueNotifier<PlayerStylePreset> stylePreset = ValueNotifier(
    PlayerStylePreset.classic,
  );

  static const String _prefsVinylMotion = 'player_vinyl_motion';
  static const String _prefsCassetteMotion = 'player_cassette_motion';
  static const String _prefsSilkMotion = 'player_silk_motion';
  static const String _prefsPlanetMotion = 'player_planet_motion';
  static const String _prefsClockMotion = 'player_clock_motion';
  static const String _prefsSpectrum = 'player_top_spectrum';
  static const String _prefsTitlePosition = 'player_title_position';
  static const String _prefsLyricPosition = 'player_lyric_position';
  static const String _prefsLyricAlignment = 'player_lyric_alignment';
  static const String _prefsMiniLyricsEnabled = 'mini_lyrics_enabled';

  static final ValueNotifier<bool> vinylMotion = ValueNotifier(true);
  static final ValueNotifier<bool> cassetteMotion = ValueNotifier(true);
  static final ValueNotifier<bool> silkMotion = ValueNotifier(true);
  static final ValueNotifier<bool> planetMotion = ValueNotifier(true);
  static final ValueNotifier<bool> clockMotion = ValueNotifier(true);
  static final ValueNotifier<bool> topSpectrum = ValueNotifier(false);
  static final ValueNotifier<bool> miniLyricsEnabled = ValueNotifier(true);
  static final ValueNotifier<double> titlePosition = ValueNotifier(0.0);
  static final ValueNotifier<String> lyricAlignment = ValueNotifier('left');
  static final ValueNotifier<String> artistAlignment = ValueNotifier('left');

  static final Map<PlayerStylePreset, double> _titlePositions = {};
  static final Map<PlayerStylePreset, String> _lyricAlignments = {};
  static final Map<PlayerStylePreset, String> _artistAlignments = {};

  static String _positionKey(String type, PlayerStylePreset preset) =>
      'player_${type}_position_${_presetToString(preset)}';

  // 默认布局按各样式自身的排版特征初始化，不继承其他样式的手动设置。
  static double _defaultTitlePosition(PlayerStylePreset preset) =>
      switch (preset) {
        PlayerStylePreset.immersive ||
        PlayerStylePreset.vinyl ||
        PlayerStylePreset.cassette ||
        PlayerStylePreset.silk ||
        PlayerStylePreset.planet ||
        PlayerStylePreset.pendolo ||
        PlayerStylePreset.rotating => 0.5,
        _ => 0.0,
      };

  // 各主题按排版特征设置歌词默认对齐方式。
  static String _defaultLyricAlignment(PlayerStylePreset preset) =>
      switch (preset) {
        PlayerStylePreset.immersive ||
        PlayerStylePreset.magazine ||
        PlayerStylePreset.vinyl ||
        PlayerStylePreset.cassette ||
        PlayerStylePreset.silk ||
        PlayerStylePreset.planet ||
        PlayerStylePreset.pendolo ||
        PlayerStylePreset.rotating ||
        PlayerStylePreset.classic => 'center',
        _ => 'left',
      };

  static String _defaultArtistAlignment(PlayerStylePreset preset) =>
      _defaultTitlePosition(preset) == 0.5 ? 'center' : 'left';

  static Future<void> setArtistAlignment(String value) async {
    final normalized = const {'left', 'center', 'right'}.contains(value)
        ? value
        : 'left';
    artistAlignment.value = normalized;
    _artistAlignments[stylePreset.value] = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'player_artist_alignment_${_presetToString(stylePreset.value)}',
      normalized,
    );
  }

  static String _legacyLyricAlignment(double? position, String fallback) {
    if (position == null) return fallback;
    if (position < 0.25) return 'left';
    if (position > 0.75) return 'right';
    return 'center';
  }

  static Future<void> setLyricAlignment(String value) async {
    final normalized = const {'left', 'center', 'right'}.contains(value)
        ? value
        : 'center';
    lyricAlignment.value = normalized;
    _lyricAlignments[stylePreset.value] = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'player_lyric_alignment_${_presetToString(stylePreset.value)}',
      normalized,
    );
    if (stylePreset.value == PlayerStylePreset.classic) {
      await prefs.setString(_prefsLyricAlignment, normalized);
    }
  }

  /// 流畅模式下临时关闭主题动效，不覆盖用户保存的样式偏好。
  static bool motionEnabled(PlayerStylePreset preset) {
    if (AppPerformanceSettings.streamlinedMode.value) return false;
    return switch (preset) {
      PlayerStylePreset.vinyl => vinylMotion.value,
      PlayerStylePreset.cassette => cassetteMotion.value,
      PlayerStylePreset.silk => silkMotion.value,
      PlayerStylePreset.planet => planetMotion.value,
      PlayerStylePreset.pendolo => clockMotion.value,
      _ => true,
    };
  }

  static Future<void> setVinylMotion(bool value) => _setBool(_prefsVinylMotion, vinylMotion, value);
  static Future<void> setCassetteMotion(bool value) => _setBool(_prefsCassetteMotion, cassetteMotion, value);
  static Future<void> setSilkMotion(bool value) => _setBool(_prefsSilkMotion, silkMotion, value);
  static Future<void> setPlanetMotion(bool value) => _setBool(_prefsPlanetMotion, planetMotion, value);
  static Future<void> setClockMotion(bool value) => _setBool(_prefsClockMotion, clockMotion, value);
  static Future<void> setTopSpectrum(bool value) => _setBool(_prefsSpectrum, topSpectrum, value);
  static Future<void> setMiniLyricsEnabled(bool value) =>
      _setBool(_prefsMiniLyricsEnabled, miniLyricsEnabled, value);
  static Future<void> setTitlePosition(double value) async {
    final normalized = value.clamp(0.0, 1.0).toDouble();
    titlePosition.value = normalized;
    _titlePositions[stylePreset.value] = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_positionKey('title', stylePreset.value), normalized);
    // 同时保留默认样式的旧键，兼容旧版本回退读取。
    if (stylePreset.value == PlayerStylePreset.classic) {
      await prefs.setDouble(_prefsTitlePosition, normalized);
    }
  }

  static Future<void> _loadPositionsForPreset(
    SharedPreferences prefs,
    PlayerStylePreset preset,
  ) async {
    final titleFallback = _defaultTitlePosition(preset);
    final legacyTitle = preset == PlayerStylePreset.classic
        ? prefs.getDouble(_prefsTitlePosition) ??
            _legacyPosition(prefs.getString('player_title_alignment'), titleFallback)
        : titleFallback;
    final title = prefs.getDouble(_positionKey('title', preset)) ?? legacyTitle;
    final alignmentKey = 'player_lyric_alignment_${_presetToString(preset)}';
    final legacyLyricPosition = preset == PlayerStylePreset.classic
        ? prefs.getDouble(_prefsLyricPosition)
        : prefs.getDouble(_positionKey('lyric', preset));
    final legacyAlignment = preset == PlayerStylePreset.classic
        ? prefs.getString(_prefsLyricAlignment)
        : null;
    final alignment = prefs.getString(alignmentKey) ??
        legacyAlignment ??
        (preset == PlayerStylePreset.classic
            ? prefs.getString('mini_lyrics_alignment')
            : null) ??
        _legacyLyricAlignment(
          legacyLyricPosition,
          _defaultLyricAlignment(preset),
        );
    final artistAlignment = prefs.getString(
          'player_artist_alignment_${_presetToString(preset)}',
        ) ??
        _defaultArtistAlignment(preset);
    _titlePositions[preset] = title;
    _lyricAlignments[preset] = alignment;
    _artistAlignments[preset] = artistAlignment;
    titlePosition.value = title;
    lyricAlignment.value = alignment;
    PlayerStyleSettings.artistAlignment.value = artistAlignment;
  }

  static Future<void> _setBool(String key, ValueNotifier<bool> notifier, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    notifier.value = value;
  }

  static Future<void> _setDouble(String key, ValueNotifier<double> notifier, double value) async {
    final normalized = value.clamp(0.0, 1.0).toDouble();
    notifier.value = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(key, normalized);
  }

  static double _legacyPosition(String? value, double fallback) =>
      switch (value) {
        'left' => 0.0,
        'center' => 0.5,
        'right' => 1.0,
        _ => fallback,
      };

  static Future<void>? _loading;

  static PlayerStylePreset _presetFromString(String? raw) {
    switch (raw) {
      case 'poster':
        return PlayerStylePreset.poster;
      case 'immersive':
        return PlayerStylePreset.immersive;
      case 'magazine':
        return PlayerStylePreset.magazine;
      case 'vinyl':
        return PlayerStylePreset.vinyl;
      case 'cassette':
        return PlayerStylePreset.cassette;
      case 'silk':
        return PlayerStylePreset.silk;
      case 'planet':
        return PlayerStylePreset.planet;
      case 'pendolo':
        return PlayerStylePreset.pendolo;
      case 'rotating':
        return PlayerStylePreset.rotating;
      default:
        return PlayerStylePreset.classic;
    }
  }

  static String _presetToString(PlayerStylePreset preset) {
    switch (preset) {
      case PlayerStylePreset.classic:
        return 'classic';
      case PlayerStylePreset.poster:
        return 'poster';
      case PlayerStylePreset.immersive:
        return 'immersive';
      case PlayerStylePreset.magazine:
        return 'magazine';
      case PlayerStylePreset.vinyl:
        return 'vinyl';
      case PlayerStylePreset.cassette:
        return 'cassette';
      case PlayerStylePreset.silk:
        return 'silk';
      case PlayerStylePreset.planet:
        return 'planet';
      case PlayerStylePreset.pendolo:
        return 'pendolo';
      case PlayerStylePreset.rotating:
        return 'rotating';
    }
  }

  static Future<void> ensureLoaded() => _loading ??= _doLoad();

  static Future<void> _doLoad() async {
    final prefs = await SharedPreferences.getInstance();
    stylePreset.value = _presetFromString(prefs.getString(_prefsStylePreset));
    vinylMotion.value = prefs.getBool(_prefsVinylMotion) ?? true;
    cassetteMotion.value = prefs.getBool(_prefsCassetteMotion) ?? true;
    silkMotion.value = prefs.getBool(_prefsSilkMotion) ?? true;
    planetMotion.value = prefs.getBool(_prefsPlanetMotion) ?? true;
    clockMotion.value = prefs.getBool(_prefsClockMotion) ?? true;
    topSpectrum.value = prefs.getBool(_prefsSpectrum) ?? false;
    miniLyricsEnabled.value = prefs.getBool(_prefsMiniLyricsEnabled) ?? true;
    // 旧版本的位置配置只迁移到默认样式，其他样式使用独立默认值。
    await _loadPositionsForPreset(prefs, stylePreset.value);
  }

  static Future<void> setStylePreset(PlayerStylePreset preset) async {
    if (preset == stylePreset.value) return;
    await ensureLoaded();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsStylePreset, _presetToString(preset));
    await _loadPositionsForPreset(prefs, preset);
    stylePreset.value = preset;
  }
}
