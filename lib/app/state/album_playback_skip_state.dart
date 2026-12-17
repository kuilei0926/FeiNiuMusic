import 'package:shared_preferences/shared_preferences.dart';

/// 专辑级片头/片尾跳过设置。以 albumGuid 为键，跨播放队列和应用重启持久化。
class AlbumPlaybackSkipConfig {
  final int introSeconds;
  final int outroSeconds;

  const AlbumPlaybackSkipConfig({
    this.introSeconds = 0,
    this.outroSeconds = 0,
  });
}

class AlbumPlaybackSkipSettings {
  static const int maxSeconds = 180;
  static final Map<String, AlbumPlaybackSkipConfig> _cache = {};

  static String _introKey(String albumGuid) => 'album_skip_intro_$albumGuid';
  static String _outroKey(String albumGuid) => 'album_skip_outro_$albumGuid';

  static Future<AlbumPlaybackSkipConfig> get(String albumGuid) async {
    final cached = _cache[albumGuid];
    if (cached != null) return cached;
    final prefs = await SharedPreferences.getInstance();
    final config = AlbumPlaybackSkipConfig(
      introSeconds: (prefs.getInt(_introKey(albumGuid)) ?? 0)
          .clamp(0, maxSeconds).toInt(),
      outroSeconds: (prefs.getInt(_outroKey(albumGuid)) ?? 0)
          .clamp(0, maxSeconds).toInt(),
    );
    _cache[albumGuid] = config;
    return config;
  }

  static Future<void> set(
    String albumGuid, {
    required int introSeconds,
    required int outroSeconds,
  }) async {
    final intro = introSeconds.clamp(0, maxSeconds).toInt();
    final outro = outroSeconds.clamp(0, maxSeconds).toInt();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_introKey(albumGuid), intro);
    await prefs.setInt(_outroKey(albumGuid), outro);
    _cache[albumGuid] = AlbumPlaybackSkipConfig(
      introSeconds: intro,
      outroSeconds: outro,
    );
  }
}
