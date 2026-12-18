import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局响度标准化配置，使用 FFmpeg loudnorm 单遍动态模式。
class LoudnessNormalizationSettings {
  static const String _prefsKey = 'player_loudness_normalization_config';
  static const double minTargetLufs = -24;
  static const double maxTargetLufs = -10;
  static const double minPeakCeilingDb = -9;
  static const double maxPeakCeilingDb = 0;

  static final ValueNotifier<bool> enabled = ValueNotifier(false);
  static final ValueNotifier<double> targetLufs = ValueNotifier(-16);
  static final ValueNotifier<double> peakCeilingDb = ValueNotifier(-1);

  static Future<void>? _loading;
  static Timer? _saveTimer;

  static Future<void> ensureLoaded() => _loading ??= _doLoad();

  static Future<void> _doLoad() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      enabled.value = data['enabled'] == true;
      targetLufs.value = ((data['targetLufs'] as num?)?.toDouble() ?? -16)
          .clamp(minTargetLufs, maxTargetLufs)
          .toDouble();
      peakCeilingDb.value =
          ((data['peakCeilingDb'] as num?)?.toDouble() ?? -1)
              .clamp(minPeakCeilingDb, maxPeakCeilingDb)
              .toDouble();
    } catch (_) {
      // 配置损坏时保留默认值，不影响播放器启动。
    }
  }

  static Future<void> _save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode({
      'enabled': enabled.value,
      'targetLufs': targetLufs.value,
      'peakCeilingDb': peakCeilingDb.value,
    }));
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    await _save();
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () {
      _saveTimer = null;
      unawaited(_save());
    });
  }

  static Future<void> setTargetLufs(double value) async {
    targetLufs.value =
        value.clamp(minTargetLufs, maxTargetLufs).toDouble();
    _scheduleSave();
  }

  static Future<void> setPeakCeilingDb(double value) async {
    peakCeilingDb.value =
        value.clamp(minPeakCeilingDb, maxPeakCeilingDb).toDouble();
    _scheduleSave();
  }

  @visibleForTesting
  static void resetForTest() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _loading = null;
    enabled.value = false;
    targetLufs.value = -16;
    peakCeilingDb.value = -1;
  }
}
