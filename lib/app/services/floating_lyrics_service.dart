import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics/lyrics_service.dart';
import 'player_service.dart';

class FloatingLyricsSettings {
  static const _enabledKey = 'floating_lyrics_enabled';
  static const defaultTextColor = 0xFFFFFFFF;
  static const defaultHighlightColor = 0xFF59F7E7;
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

/// Android 原生悬浮歌词桥接。歌词与播放状态仍由 Flutter 播放器统一维护，
/// 原生层只负责绘制 TYPE_APPLICATION_OVERLAY，避免创建第二套歌词解析器。
class FloatingLyricsService {
  static const MethodChannel _channel = MethodChannel('com.feiniu.music/floating_lyrics');
  static bool _started = false;
  static String? _lastCurrent;
  static String? _lastNext;
  static double? _lastProgress;

  static bool get supported => Platform.isAndroid;

  static Future<void> start() async {
    if (!supported || _started) return;
    await FloatingLyricsSettings.ensureLoaded();
    _started = true;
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
    required double progress,
  }) {
    if (!enabled || !hasSong || currentLine.trim().isEmpty) return null;
    return {
      'currentLine': currentLine.trim(),
      'nextLine': nextLine.trim(),
      'progress': progress.clamp(0.0, 1.0),
      'textColor': FloatingLyricsSettings.defaultTextColor,
      'highlightColor': FloatingLyricsSettings.defaultHighlightColor,
      'fontSize': FloatingLyricsSettings.defaultFontSize,
    };
  }

  static double _lineProgress() {
    final lyrics = LyricsService.instance;
    final model = lyrics.controller.lyricNotifier.value;
    final index = lyrics.controller.activeIndexNotifiter.value;
    if (model == null || index < 0 || index >= model.lines.length) return 0;
    final line = model.lines[index];
    final next = index + 1 < model.lines.length ? model.lines[index + 1] : null;
    final end = line.end ?? next?.start ?? line.start + const Duration(seconds: 3);
    final position = PlayerService.instance.position.value;
    if (position <= line.start) return 0;
    if (position >= end) return 1;
    final words = line.words;
    if (words == null || words.isEmpty) {
      final total = (end - line.start).inMilliseconds;
      return total <= 0 ? 0 : ((position - line.start).inMilliseconds / total).clamp(0.0, 1.0);
    }
    final totalUnits = words.fold<int>(0, (sum, word) => sum + word.text.runes.length);
    if (totalUnits == 0) return 0;
    var completed = 0.0;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final wordEnd = word.end ?? (i + 1 < words.length ? words[i + 1].start : end);
      final units = word.text.runes.length;
      if (position >= wordEnd) {
        completed += units;
      } else if (position > word.start) {
        final duration = (wordEnd - word.start).inMilliseconds;
        if (duration > 0) completed += units * ((position - word.start).inMilliseconds / duration).clamp(0.0, 1.0);
        break;
      } else {
        break;
      }
    }
    return (completed / totalUnits).clamp(0.0, 1.0);
  }

  static void _sync() {
    if (!_started) return;
    final lyrics = LyricsService.instance;
    final lines = lyrics.controller.lyricNotifier.value?.lines ?? const [];
    final index = lyrics.controller.activeIndexNotifiter.value;
    final current = lyrics.currentLineText.value?.trim() ?? '';
    final next = index >= 0 && index + 1 < lines.length ? lines[index + 1].text.trim() : '';
    final payload = buildPayload(
      enabled: FloatingLyricsSettings.enabled.value && PlayerService.instance.isPlaying.value,
      hasSong: PlayerService.instance.currentSong.value != null,
      currentLine: current,
      nextLine: next,
      progress: _lineProgress(),
    );
    if (payload == null) {
      if (_lastCurrent != null) hide();
      _lastCurrent = null;
      _lastNext = null;
      _lastProgress = null;
      return;
    }
    final progress = payload['progress'] as double;
    final changed = _lastCurrent != payload['currentLine'] ||
        _lastNext != payload['nextLine'] ||
        _lastProgress == null ||
        (progress - _lastProgress!).abs() >= 0.025;
    if (!changed) return;
    _lastCurrent = payload['currentLine'] as String;
    _lastNext = payload['nextLine'] as String;
    _lastProgress = progress;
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
    _lastProgress = null;
  }
}
