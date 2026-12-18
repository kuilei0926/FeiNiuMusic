import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局均衡器配置。所有预设共用同一组 10 段参数，不按歌曲单独保存。
class EqualizerSettings {
  static const String _prefsKey = 'player_equalizer_config';
  static const List<int> frequencies = [
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];
  static const double minGain = -12;
  static const double maxGain = 12;

  static const Map<String, List<double>> presets = {
    '平直': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    '流行': [-1, 2, 4, 3, 0, -1, 1, 2, 2, 1],
    '摇滚': [4, 3, 1, -1, -2, 1, 3, 4, 4, 3],
    '古典': [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
    '爵士': [3, 2, 1, 2, -2, -2, 0, 1, 3, 4],
    '人声': [-3, -2, -1, 2, 4, 4, 2, 1, 0, -1],
    '重低音': [6, 5, 3, 1, 0, -1, -2, -2, -1, 0],
    '舞曲': [5, 4, 2, 0, -2, 1, 2, 3, 4, 4],
    '原声': [2, 1, 0, 1, 2, 2, 1, 2, 3, 2],
  };

  static final ValueNotifier<bool> enabled = ValueNotifier(false);
  static final ValueNotifier<List<double>> gains =
      ValueNotifier(List<double>.filled(10, 0));
  static final ValueNotifier<double> inputGain = ValueNotifier(0);
  static final ValueNotifier<double> outputGain = ValueNotifier(0);
  static final ValueNotifier<String> preset = ValueNotifier('平直');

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
      final values = (data['gains'] as List?)
          ?.map((value) => (value as num).toDouble())
          .toList();
      if (values != null && values.length == frequencies.length) {
        gains.value = values.map(_normalizeGain).toList(growable: false);
      }
      // 兼容旧版 preamp 字段，将其迁移为输入增益。
      inputGain.value = ((data['inputGain'] as num?)?.toDouble() ??
              (data['preamp'] as num?)?.toDouble() ??
              0)
          .clamp(minGain, maxGain).toDouble();
      outputGain.value = ((data['outputGain'] as num?)?.toDouble() ?? 0)
          .clamp(minGain, maxGain).toDouble();
      preset.value = data['preset'] as String? ?? '自定义';
    } catch (_) {
      // 配置损坏时保留默认平直参数，不影响播放器启动。
    }
  }

  static Future<void> _save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode({
      'enabled': enabled.value,
      'gains': gains.value,
      'inputGain': inputGain.value,
      'outputGain': outputGain.value,
      'preset': preset.value,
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

  static Future<void> setGain(int index, double value) async {
    if (index < 0 || index >= frequencies.length) return;
    final next = List<double>.from(gains.value);
    next[index] = _normalizeGain(value);
    gains.value = next;
    preset.value = _matchingPreset(next);
    _scheduleSave();
  }

  static Future<void> setInputGain(double value) async {
    inputGain.value = value.clamp(minGain, maxGain).toDouble();
    _scheduleSave();
  }

  static Future<void> setOutputGain(double value) async {
    outputGain.value = value.clamp(minGain, maxGain).toDouble();
    _scheduleSave();
  }

  static Future<void> applyPreset(String name) async {
    final values = presets[name];
    if (values == null) return;
    gains.value = List<double>.from(values);
    preset.value = name;
    await _save();
  }

  static Future<void> reset() async {
    gains.value = List<double>.filled(frequencies.length, 0);
    inputGain.value = 0;
    outputGain.value = 0;
    preset.value = '平直';
    await _save();
  }

  static double _normalizeGain(double value) =>
      value.clamp(minGain, maxGain).toDouble();

  static String _matchingPreset(List<double> values) {
    for (final entry in presets.entries) {
      var matches = true;
      for (var i = 0; i < values.length; i++) {
        if ((values[i] - entry.value[i]).abs() > 0.01) {
          matches = false;
          break;
        }
      }
      if (matches) return entry.key;
    }
    return '自定义';
  }

  @visibleForTesting
  static void resetForTest() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _loading = null;
    enabled.value = false;
    gains.value = List<double>.filled(frequencies.length, 0);
    inputGain.value = 0;
    outputGain.value = 0;
    preset.value = '平直';
  }
}
