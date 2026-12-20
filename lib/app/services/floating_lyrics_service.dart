import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics/lyrics_parser.dart';
import 'lyrics/lyrics_service.dart';
import 'player_service.dart';

class FloatingLyricsSettings {
  static const _enabledKey = 'floating_lyrics_enabled';
  static const defaultTextColor = 0xFFFFFFFF;
  static const defaultFontSize = 18.0;

  static final ValueNotifier<bool> enabled = ValueNotifier(false);
  static Future<void>? _loading;

  static Future<void> ensureLoaded() => _loading ??= _load();

  static Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    enabled.value = prefs.getBool(_enabledKey) ?? false;
  }

  static Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    enabled.value = value;
    if (!value) await FloatingLyricsService.hide();
  }
}

/// Android 原生悬浮歌词桥接。歌词与播放状态仍由 Flutter 播放器统一维护。
class FloatingLyricsService {
  static const MethodChannel _channel = MethodChannel('com.feiniu.music/floating_lyrics');
  static bool _started = false;
  static String? _lastCurrent;
  static String? _lastNext;
  static int? _lastPositionMs;

  static bool get supported => Platform.isAndroid;

  static Future<void> start() async {
    if (!supported || _started) return;
    await FloatingLyricsSettings.ensureLoaded();
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'closed') {
        await FloatingLyricsSettings.setEnabled(false);
      }
    });
    for (final notifier in <Listenable>[
      FloatingLyricsSettings.enabled,
      LyricsService.instance.currentLineText,
      LyricsService.instance.controller.activeIndexNotifiter,
      PlayerService.instance.currentSong,
      PlayerService.instance.position,
      PlayerService.instance.isPlaying,
    ]) {
      notifier.addListener(_sync);
    }
    _sync();
  }

  @visibleForTesting
  static Map<String, Object?>? buildPayload({
    required bool enabled,
    required bool hasSong,
    required String currentLine,
    required String nextLine,
    List<Map<String, Object?>> words = const [],
    int positionMs = 0,
  }) {
    if (!enabled || !hasSong || currentLine.trim().isEmpty) return null;
    return {
      'currentLine': currentLine.trim(),
      'nextLine': nextLine.trim(),
      'textColor': FloatingLyricsSettings.defaultTextColor,
      'fontSize': FloatingLyricsSettings.defaultFontSize,
      'words': words,
      'positionMs': positionMs,
    };
  }

  static void _sync() {
    if (!_started) return;
    final lyrics = LyricsService.instance;
    final lines = lyrics.controller.lyricNotifier.value?.lines ?? const [];
    final index = lyrics.controller.activeIndexNotifiter.value;
    final current = lyrics.currentLineText.value?.trim() ?? '';
    final currentLine = index >= 0 && index < lines.length ? lines[index] : null;
    final next = index >= 0 && index + 1 < lines.length ? lines[index + 1].text.trim() : '';
    final position = PlayerService.instance.position.value;
    final positionMs = position.inMilliseconds;
    final lineEnd = currentLine == null
        ? null
        : (currentLine.end ??
              (index + 1 < lines.length
                  ? lines[index + 1].start
                  : PlayerService.instance.duration.value ??
                        currentLine.start + const Duration(seconds: 3)));
    final karaokeWords = currentLine?.words ??
        (currentLine != null && lineEnd != null
            ? LyricsParser.generateKaraokeWords(
                currentLine.text,
                currentLine.start,
                lineEnd,
              )
            : null);
    final words = karaokeWords?.map((word) => <String, Object?>{
      'text': word.text,
      'startMs': word.start.inMilliseconds,
      'endMs': (word.end ?? word.start).inMilliseconds,
    }).where((word) => (word['text'] as String).isNotEmpty).toList() ?? <Map<String, Object?>>[];
    final payload = buildPayload(
      enabled: FloatingLyricsSettings.enabled.value && PlayerService.instance.isPlaying.value,
      hasSong: PlayerService.instance.currentSong.value != null,
      currentLine: current,
      nextLine: next,
      words: words,
      positionMs: positionMs,
    );
    if (payload == null) {
      if (_lastCurrent != null) hide();
      _lastCurrent = null;
      _lastNext = null;
      return;
    }
    if (_lastCurrent == payload['currentLine'] && _lastNext == payload['nextLine'] && _lastPositionMs == positionMs) return;
    _lastCurrent = payload['currentLine'] as String;
    _lastNext = payload['nextLine'] as String;
    _lastPositionMs = positionMs;
    _channel.invokeMethod<void>('update', payload).catchError((_) {});
  }

  static Future<bool> hasOverlayPermission() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasOverlayPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openOverlaySettings() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('openOverlaySettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> hide() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (_) {}
  }

  @visibleForTesting
  static void resetForTest() {
    _started = false;
    _lastCurrent = null;
    _lastNext = null;
    _lastPositionMs = null;
  }
}
