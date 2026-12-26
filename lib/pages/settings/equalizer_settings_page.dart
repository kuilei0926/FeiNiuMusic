import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../app/services/android_platform_service.dart';
import '../../app/services/player_service.dart';
import '../../app/state/equalizer_settings.dart';
import '../../app/state/loudness_normalization_settings.dart';
import '../../app/theme/app_tokens.dart';
import '../../components/index.dart';
import '../../components/layout/base/miuix_settings_layout.dart';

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
    final availability = await AndroidPlatformService.instance
        .audioEffectAvailability();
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前设备未提供系统均衡器')));
    }
  }

  Future<void> _openMiSound() async {
    final opened = await AndroidPlatformService.instance.openMiSound();
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('未找到小米音效面板')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = AppPageScaffold.scrollableBottomPadding(
      context,
      showMiniPlayer: false,
    );
    return AppPageScaffold(
      settingsLayout: true,
      extendBodyBehindAppBar: true,
      appBar: AppTopBar(
        title: '均衡器',
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      showMiniPlayer: false,
      body: Builder(
        builder: (context) {
          final hyper = SettingsScope.of(context) != null;
          return ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding),
            children: [
              if (Platform.isAndroid && _audioEffectsChecked) ...[
                if (hyper)
                  AppSettingSection(
                    title: '设备音效',
                    children: [
                      MiuixArrowPreference(
                        title: '系统均衡器',
                        enabled: _systemEqualizerAvailable,
                        onClick: _systemEqualizerAvailable
                            ? _openSystemEqualizer
                            : null,
                      ),
                      if (_miSoundAvailable)
                        MiuixArrowPreference(
                          title: '小米音效',
                          onClick: _openMiSound,
                        ),
                    ],
                  )
                else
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
                      trailing: AppSettingSwitch(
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
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AppSettingSection(
                      title: '音效预设',
                      children: [
                        AppSettingDropdown<String>(
                          title: '预设',
                          value: selected,
                          items: {
                            for (final name in EqualizerSettings.presets.keys)
                              name: name,
                            if (selected == '自定义') '自定义': '自定义',
                          },
                          onChanged: EqualizerSettings.applyPreset,
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<List<double>>(
                valueListenable: EqualizerSettings.gains,
                builder: (context, values, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionHeading(
                      '频段增益',
                      () => EqualizerSettings.applyPreset('平直'),
                    ),
                    AppSettingSection(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: Column(
                            children: [
                              if (hyper)
                                _bands(context, values)
                              else
                                SizedBox(
                                  height: 250,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var i = 0; i < values.length; i++)
                                        Expanded(
                                          child: Column(
                                            children: [
                                              Text(
                                                values[i].toStringAsFixed(1),
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.labelSmall,
                                              ),
                                              Expanded(
                                                child: RotatedBox(
                                                  quarterTurns: 3,
                                                  child: Slider(
                                                    value: values[i],
                                                    min: EqualizerSettings
                                                        .minGain,
                                                    max: EqualizerSettings
                                                        .maxGain,
                                                    onChanged: (value) =>
                                                        EqualizerSettings.setGain(
                                                          i,
                                                          value,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                _frequencyLabel(
                                                  EqualizerSettings
                                                      .frequencies[i],
                                                ),
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.labelSmall,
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
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<double>(
                valueListenable: EqualizerSettings.inputGain,
                builder: (context, value, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionHeading(
                      '输入增益',
                      () => EqualizerSettings.setInputGain(0),
                    ),
                    AppSettingSection(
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
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<double>(
                valueListenable: EqualizerSettings.outputGain,
                builder: (context, value, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionHeading(
                      '输出增益',
                      () => EqualizerSettings.setOutputGain(0),
                    ),
                    AppSettingSection(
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
                      trailing: AppSettingSwitch(
                        value: enabled,
                        onChanged: LoudnessNormalizationSettings.setEnabled,
                      ),
                    ),
                  ],
                ),
              ),
              ValueListenableBuilder<double>(
                valueListenable: LoudnessNormalizationSettings.targetLufs,
                builder: (context, value, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionHeading(
                      '目标响度',
                      () => LoudnessNormalizationSettings.setTargetLufs(-16),
                    ),
                    AppSettingSection(
                      children: [
                        AppSettingSlider(
                          title: '目标响度',
                          description: '推荐 -16 LUFS；数值越接近 0，整体播放响度越高',
                          value: value,
                          min: LoudnessNormalizationSettings.minTargetLufs,
                          max: LoudnessNormalizationSettings.maxTargetLufs,
                          divisions: 28,
                          valueText: '${value.toStringAsFixed(1)} LUFS',
                          onChanged:
                              LoudnessNormalizationSettings.setTargetLufs,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ValueListenableBuilder<double>(
                valueListenable: LoudnessNormalizationSettings.peakCeilingDb,
                builder: (context, value, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionHeading(
                      '峰值限制',
                      () => LoudnessNormalizationSettings.setPeakCeilingDb(-1),
                    ),
                    AppSettingSection(
                      children: [
                        AppSettingSlider(
                          title: 'True Peak 上限',
                          description: '限制响度补偿后的峰值，降低削波风险',
                          value: value,
                          min: LoudnessNormalizationSettings.minPeakCeilingDb,
                          max: LoudnessNormalizationSettings.maxPeakCeilingDb,
                          divisions: 18,
                          valueText: '${value.toStringAsFixed(1)} dBTP',
                          onChanged:
                              LoudnessNormalizationSettings.setPeakCeilingDb,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '响度标准化使用单遍动态处理，无需预扫描或完整下载歌曲。部分播放方式暂不支持此功能。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _bands(BuildContext context, List<double> values) {
    final colors = MiuixTheme.of(context).colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final count =
            constraints.maxWidth < MediaQuery.textScalerOf(context).scale(350)
            ? 5
            : 10;
        return Column(
          children: [
            for (int start = 0; start < values.length; start += count) ...[
              if (start > 0) const SizedBox(height: 18),
              SizedBox(
                height: count == 5 ? 174 : 230,
                child: Row(
                  children: [
                    for (int i = start; i < start + count; i++)
                      Expanded(
                        child: Column(
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                values[i].toStringAsFixed(1),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: Semantics(
                                label: '${EqualizerSettings.frequencies[i]} Hz',
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: MiuixSlider(
                                    value: values[i],
                                    min: EqualizerSettings.minGain,
                                    max: EqualizerSettings.maxGain,
                                    height: 20,
                                    onValueChanged: (value) =>
                                        EqualizerSettings.setGain(i, value),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _frequencyLabel(EqualizerSettings.frequencies[i]),
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariantSummary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _sectionHeading(String title, VoidCallback onReset) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 4, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AppType.footnote.copyWith(
                fontWeight: FontWeight.w600,
                color: context.tokens.textSecondary,
              ),
            ),
          ),
          Builder(
            builder: (context) {
              if (SettingsScope.of(context) != null) {
                return MiuixTextButton('重置', onPressed: onReset);
              }
              return TextButton.icon(
                onPressed: onReset,
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('重置'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 36),
                ),
              );
            },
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
