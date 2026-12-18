import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/services/android_platform_service.dart';
import '../../app/services/player_service.dart';
import '../../app/state/equalizer_settings.dart';
import '../../app/state/loudness_normalization_settings.dart';
import '../../app/theme/app_tokens.dart';
import '../../components/index.dart';

class EqualizerSettingsPage extends StatefulWidget {
  const EqualizerSettingsPage({super.key});

  @override
  State<EqualizerSettingsPage> createState() => _EqualizerSettingsPageState();
}

class _EqualizerSettingsPageState extends State<EqualizerSettingsPage> {
  bool _audioEffectsChecked = false;
  bool _systemEqualizerAvailable = false;
  bool _miSoundAvailable = false;

  @override
  void initState() {
    super.initState();
    EqualizerSettings.ensureLoaded();
    LoudnessNormalizationSettings.ensureLoaded();
    _loadAudioEffectAvailability();
  }

  Future<void> _loadAudioEffectAvailability() async {
    if (!Platform.isAndroid) return;
    final availability =
        await AndroidPlatformService.instance.audioEffectAvailability();
    if (!mounted) return;
    setState(() {
      _systemEqualizerAvailable = availability.systemEqualizer;
      _miSoundAvailable = availability.miSound;
      _audioEffectsChecked = true;
    });
  }

  Future<void> _openSystemEqualizer() async {
    final sessionId = await PlayerService.instance.currentAndroidAudioSessionId;
    final opened = await AndroidPlatformService.instance.openSystemEqualizer(
      audioSessionId: sessionId,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前设备未提供系统均衡器')),
      );
    }
  }

  Future<void> _openMiSound() async {
    final opened = await AndroidPlatformService.instance.openMiSound();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未找到小米音效面板')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = AppPageScaffold.scrollableBottomPadding(
      context,
      showMiniPlayer: false,
    );
    return AppPageScaffold(
      extendBodyBehindAppBar: true,
      appBar: AppTopBar(
        title: '均衡器',
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      showMiniPlayer: false,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding),
        children: [
          if (Platform.isAndroid && _audioEffectsChecked) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _systemEqualizerAvailable
                        ? _openSystemEqualizer
                        : null,
                    icon: const Icon(Icons.equalizer_rounded, size: 18),
                    label: const Text('系统均衡器'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                if (_miSoundAvailable) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openMiSound,
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('MISOUND'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
          ],
          ValueListenableBuilder<bool>(
            valueListenable: EqualizerSettings.enabled,
            builder: (context, enabled, _) => AppSettingSection(
              title: '音效',
              children: [
                AppSettingTile(
                  title: '启用均衡器',
                  subtitle: '全局生效，切换播放引擎时自动同步',
                  trailing: Switch.adaptive(
                    value: enabled,
                    onChanged: EqualizerSettings.setEnabled,
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<String>(
            valueListenable: EqualizerSettings.preset,
            builder: (context, selected, _) {
              final names = [
                ...EqualizerSettings.presets.keys,
                '自定义',
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '预设',
                            style: AppType.footnote.copyWith(
                              fontWeight: FontWeight.w600,
                              color: context.tokens.textSecondary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: EqualizerSettings.reset,
                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: const Text('重置'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 32),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSettingSection(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                        child: Column(
                          children: [
                            for (var start = 0; start < names.length; start += 3)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: start + 3 < names.length ? 8 : 0,
                                ),
                                child: Row(
                                  children: [
                                    for (var i = start;
                                        i < (start + 3).clamp(0, names.length);
                                        i++) ...[
                                      if (i > start) const SizedBox(width: 8),
                                      Expanded(
                                        child: SizedBox(
                                          height: 36,
                                          child: ChoiceChip(
                                            visualDensity: VisualDensity.compact,
                                            materialTapTargetSize:
                                                MaterialTapTargetSize.shrinkWrap,
                                            padding: EdgeInsets.zero,
                                            labelPadding: EdgeInsets.zero,
                                            showCheckmark: false,
                                            label: SizedBox(
                                              height: 36,
                                              child: Center(
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    if (selected == names[i]) ...[
                                                      const Icon(
                                                        Icons.check_rounded,
                                                        size: 15,
                                                      ),
                                                      const SizedBox(width: 4),
                                                    ],
                                                    Text(
                                                      names[i],
                                                      textAlign: TextAlign.center,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            selected: selected == names[i],
                                            onSelected: names[i] == '自定义'
                                                ? null
                                                : (_) => EqualizerSettings.applyPreset(names[i]),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<List<double>>(
            valueListenable: EqualizerSettings.gains,
            builder: (context, values, _) => AppSettingSection(
              title: '频段增益',
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 250,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < values.length; i++)
                              Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      values[i].toStringAsFixed(1),
                                      style: Theme.of(context).textTheme.labelSmall,
                                    ),
                                    Expanded(
                                      child: RotatedBox(
                                        quarterTurns: 3,
                                        child: Slider(
                                          value: values[i],
                                          min: EqualizerSettings.minGain,
                                          max: EqualizerSettings.maxGain,
                                          onChanged: (value) =>
                                              EqualizerSettings.setGain(i, value),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _frequencyLabel(EqualizerSettings.frequencies[i]),
                                      style: Theme.of(context).textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<double>(
            valueListenable: EqualizerSettings.inputGain,
            builder: (context, value, _) => AppSettingSection(
              title: '输入增益',
              children: [
                AppSettingSlider(
                  title: '输入增益',
                  description: '在均衡器处理前调整信号电平；适当降低可为频段提升预留动态余量',
                  value: value,
                  min: EqualizerSettings.minGain,
                  max: EqualizerSettings.maxGain,
                  divisions: 48,
                  valueText: '${value.toStringAsFixed(1)} dB',
                  onChanged: EqualizerSettings.setInputGain,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<double>(
            valueListenable: EqualizerSettings.outputGain,
            builder: (context, value, _) => AppSettingSection(
              title: '输出增益',
              children: [
                AppSettingSlider(
                  title: '输出增益',
                  description: '在均衡器处理后调整最终输出电平，用于补偿 EQ 带来的整体音量变化',
                  value: value,
                  min: EqualizerSettings.minGain,
                  max: EqualizerSettings.maxGain,
                  divisions: 48,
                  valueText: '${value.toStringAsFixed(1)} dB',
                  onChanged: EqualizerSettings.setOutputGain,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<bool>(
            valueListenable: LoudnessNormalizationSettings.enabled,
            builder: (context, enabled, _) => AppSettingSection(
              title: '音量均衡',
              children: [
                AppSettingTile(
                  title: '启用响度标准化',
                  subtitle: '自动调节不同歌曲的播放响度，减少切歌时音量差异',
                  trailing: Switch.adaptive(
                    value: enabled,
                    onChanged: LoudnessNormalizationSettings.setEnabled,
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<double>(
            valueListenable: LoudnessNormalizationSettings.targetLufs,
            builder: (context, value, _) => AppSettingSection(
              title: '目标响度',
              children: [
                AppSettingSlider(
                  title: '目标响度',
                  description: '推荐 -16 LUFS；数值越接近 0，整体播放响度越高',
                  value: value,
                  min: LoudnessNormalizationSettings.minTargetLufs,
                  max: LoudnessNormalizationSettings.maxTargetLufs,
                  divisions: 28,
                  valueText: '${value.toStringAsFixed(1)} LUFS',
                  onChanged: LoudnessNormalizationSettings.setTargetLufs,
                ),
              ],
            ),
          ),
          ValueListenableBuilder<double>(
            valueListenable: LoudnessNormalizationSettings.peakCeilingDb,
            builder: (context, value, _) => AppSettingSection(
              title: '峰值限制',
              children: [
                AppSettingSlider(
                  title: 'True Peak 上限',
                  description: '限制响度补偿后的峰值，降低削波风险',
                  value: value,
                  min: LoudnessNormalizationSettings.minPeakCeilingDb,
                  max: LoudnessNormalizationSettings.maxPeakCeilingDb,
                  divisions: 18,
                  valueText: '${value.toStringAsFixed(1)} dBTP',
                  onChanged: LoudnessNormalizationSettings.setPeakCeilingDb,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '说明：响度标准化使用 FFmpeg loudnorm 单遍动态模式，不需要预扫描或完整下载远程歌曲。移动端开启后统一使用 media_kit，并暂时绕过服务器转码；目标响度和峰值限制会应用于实时播放音频。',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _frequencyLabel(int frequency) {
    if (frequency >= 1000) return '${frequency ~/ 1000}k';
    return '$frequency';
  }
}
