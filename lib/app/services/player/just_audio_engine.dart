import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'player_engine.dart';

/// [PlayerEngine] 的 just_audio（ExoPlayer / MediaCodec）实现。
///
/// 薄封装：持有唯一的 just_audio [AudioPlayer]，把所有方法与流归一化转发。
///
/// `useProxyForRequestHeaders: false` 让 HLS/音频源的请求头（Cookie）由
/// Android ExoPlayer 原生发送（DefaultHttpDataSource），而不是走 just_audio
/// 的 Dart 本地代理（代理不解析 `#EXT-X-MAP`，且会用 Dart HttpClient 连 NAS
/// IPv6 导致不可达）。
class JustAudioEngine implements PlayerEngine {
  static const MethodChannel _audioDiagnosticsChannel =
      MethodChannel('com.feiniu.music/audio_diagnostics');
  static const double _equalizerTransitionVolume = 0.001;
  static const int _equalizerTransitionSteps = 8;
  static const Duration _equalizerTransitionStepDelay =
      Duration(milliseconds: 10);
  static const Duration _equalizerAudioDrainDelay =
      Duration(milliseconds: 100);
  static const Duration _equalizerEffectSettleDelay =
      Duration(milliseconds: 60);

  /// ExoPlayer 默认只往前缓冲 50s：弱网下网络卡住超过 50s 就会「加载中」。
  /// 转码歌（服务端转得比播放快）改成尽量把整首拉进内存，后面网络再抖也不卡。
  ///
  /// 时间上限放到 10 分钟（≈整首），真正的上限由字节数兜住
  /// （size 优先于 time）：16 MiB ≈ opus 192k 11 分钟 / mp3 320k 7 分钟 /
  /// FLAC 直连约 2 分钟，1GB 内存的投影也吃得消。min == max 让缓冲持续补满，
  /// 而不是耗到 min 以下才一口气再拉。
  static const AudioLoadConfiguration _loadConfiguration =
      AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          minBufferDuration: Duration(minutes: 10),
          maxBufferDuration: Duration(minutes: 10),
          targetBufferBytes: 16 * 1024 * 1024,
          prioritizeTimeOverSizeThresholds: false,
        ),
      );

  JustAudioEngine()
    : _equalizer = AndroidEqualizer(),
      _outputGain = AndroidLoudnessEnhancer() {
    _player = AudioPlayer(
      useProxyForRequestHeaders: false,
      audioLoadConfiguration: _loadConfiguration,
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizer, _outputGain],
      ),
    );
  }

  late final AudioPlayer _player;
  final AndroidEqualizer _equalizer;
  final AndroidLoudnessEnhancer _outputGain;
  double _appVolume = 1.0;
  double _outputGainDb = 0.0;
  bool _equalizerKeptFlatWhilePlaying = false;

  Stream<int?> get androidAudioSessionIds => _player.androidAudioSessionIdStream;

  Future<int?> currentAudioSessionId() async {
    try {
      return await _player.androidAudioSessionIdStream
          .where((sessionId) => sessionId != null)
          .first
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    }
  }

  Future<void> _logAudioDiagnostics(String stage) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final snapshot = <String, Object?>{
      'stage': stage,
      'playing': _player.playing,
      'playerVolume': _player.volume,
      'equalizerEnabled': _equalizer.enabled,
      'loudnessEnhancerEnabled': _outputGain.enabled,
      'loudnessEnhancerTargetGainDb': _outputGain.targetGain,
      'outputGainDb': _outputGainDb,
      'appVolume': _appVolume,
    };
    try {
      final sessionId = await currentAudioSessionId();
      final native = await _audioDiagnosticsChannel.invokeMapMethod<String, dynamic>(
        'getAudioDiagnostics',
        {'audioSessionId': sessionId ?? 0},
      );
      debugPrint(
        '[JustAudioEngine][AudioDiagnostics] ${jsonEncode({
          ...snapshot,
          'audioSessionId': sessionId,
          'native': native,
        })}',
      );
    } catch (error) {
      debugPrint(
        '[JustAudioEngine][AudioDiagnostics] ${jsonEncode({
          ...snapshot,
          'stage': stage,
          'diagnosticsError': error.toString(),
        })}',
      );
    }
  }

  @override
  EngineKind get kind => EngineKind.justAudio;

  @override
  Future<void> init() async {
    // ExoPlayer 无需额外初始化；原生流由 PlayerService 订阅本引擎的转发流。
  }

  @override
  Future<void> dispose() => _player.dispose();

  @override
  Future<void> loadQueue({
    required List<EngineItem> items,
    required int index,
    Duration? initialPosition,
    bool preload = false,
  }) {
    final sources = items
        .cast<JustAudioItem>()
        .map((e) => e.source)
        .toList(growable: false);
    return _player.setAudioSources(
      sources,
      initialIndex: index,
      initialPosition: initialPosition,
      preload: preload,
    );
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> seekToNext() => _player.seekToNext();

  @override
  Future<void> seekToPrevious() => _player.seekToPrevious();

  @override
  Future<void> skipToIndex(int index) =>
      _player.seek(Duration.zero, index: index);

  @override
  Future<void> setLoopMode(EngineLoopMode mode) {
    final loop = switch (mode) {
      EngineLoopMode.single => LoopMode.one,
      EngineLoopMode.all => LoopMode.all,
      EngineLoopMode.none => LoopMode.off,
    };
    return _player.setLoopMode(loop);
  }

  @override
  Future<void> setVolume(double volume) {
    _appVolume = volume.clamp(0.0, 1.0).toDouble();
    return _applyOutputVolume();
  }

  double _targetPlayerVolume() {
    // 负输出增益通过播放器最终音量衰减实现；正增益由 Android
    // LoudnessEnhancer 处理，避免被 AudioPlayer 的 0..1 音量范围截断。
    final attenuationDb = math.min(_outputGainDb, 0.0);
    final gain = math.pow(10.0, attenuationDb / 20.0).toDouble();
    return (_appVolume * gain).clamp(0.0, 1.0).toDouble();
  }

  Future<void> _applyOutputVolume() =>
      _player.setVolume(_targetPlayerVolume());

  Future<void> _fadePlayerVolume(double from, double to) async {
    if (from == to) return;
    for (var step = 1; step <= _equalizerTransitionSteps; step++) {
      final progress = step / _equalizerTransitionSteps;
      await _player.setVolume(from + (to - from) * progress);
      await Future<void>.delayed(_equalizerTransitionStepDelay);
    }
  }

  @override
  Future<void> setEqualizer({
    required bool enabled,
    required List<double> gainsDb,
    required double inputGainDb,
    required double outputGainDb,
    required bool loudnessNormalizationEnabled,
    required double targetLufs,
    required double peakCeilingDb,
  }) async {
    // just_audio 不支持 FFmpeg loudnorm。服务器转码 HLS 必须继续由 just_audio
    // 播放；响度标准化在此引擎上旁路，不得为了滤镜切换引擎或破坏转码会话。
    if (loudnessNormalizationEnabled) {
      debugPrint(
        '[JustAudioEngine] loudness normalization is unavailable on just_audio; '
        'keep the current source and transcode route',
      );
    }
    // Android 原生均衡器由当前引擎直接处理，不需要重载音源。
    if (defaultTargetPlatform != TargetPlatform.android ||
        _player.audioSource == null) {
      return;
    }
    try {
      if (!enabled) {
        // 保留关闭前的实际播放器音量（可能已包含负输出增益衰减）。
        // 不能调用 _applyOutputVolume() 恢复基础音量，否则关闭音效时会突然变大。
        final volume = _player.volume;
        final shouldFade = _player.playing && volume > 0;
        // 保持非零音量以避开部分设备的硬静音，同时把信号压到足够低。
        final transitionVolume =
            math.min(volume, _equalizerTransitionVolume);
        final keepEqualizerFlat = shouldFade && _equalizer.enabled;
        unawaited(_logAudioDiagnostics('eq_disable_start'));
        try {
          if (shouldFade) {
            await _fadePlayerVolume(volume, transitionVolume);
            // 先让已排入 AudioTrack 的正常音量音频播完，再切换原生 DSP。
            await Future<void>.delayed(_equalizerAudioDrainDelay);
          }
          unawaited(
            _logAudioDiagnostics('eq_disable_low_volume_before_flatten'),
          );
          if (keepEqualizerFlat) {
            // 小米扬声器路径对运行中关闭 AudioEffect 敏感；保持效果器开启，
            // 只把频段归零，避免触发系统音频链路重建。
            final parameters = await _equalizer.parameters;
            for (final band in parameters.bands) {
              await band.setGain(0.0);
            }
            _equalizerKeptFlatWhilePlaying = true;
          } else {
            if (_equalizer.enabled) {
              await _equalizer.setEnabled(false);
            }
            _equalizerKeptFlatWhilePlaying = false;
          }
          if (_outputGain.enabled) {
            if (shouldFade) {
              // 正增益归零但保持效果器状态，避免同一路径再次切换 DSP。
              await _outputGain.setTargetGain(0.0);
            } else {
              await _outputGain.setEnabled(false);
            }
          }
          _outputGainDb = 0.0;
          unawaited(_logAudioDiagnostics('eq_disable_after_flatten'));
          if (shouldFade) {
            // 等待音效状态和输出缓冲稳定后再恢复音量。
            await Future<void>.delayed(_equalizerEffectSettleDelay);
          }
        } finally {
          // 即使原生音效关闭失败，也恢复原来的有效音量，避免播放器静音。
          if (shouldFade) {
            final restoreFromVolume = _player.volume;
            await _fadePlayerVolume(restoreFromVolume, volume);
          }
          unawaited(_logAudioDiagnostics('eq_disable_restored'));
        }
        return;
      }
      final shouldFadeIn = _equalizerKeptFlatWhilePlaying &&
          _player.playing &&
          _player.volume > 0;
      final volume = _player.volume;
      final transitionVolume = math.min(volume, _equalizerTransitionVolume);
      if (shouldFadeIn) {
        await _fadePlayerVolume(volume, transitionVolume);
        await Future<void>.delayed(_equalizerAudioDrainDelay);
      }
      try {
        final parameters = await _equalizer.parameters;
        const frequencies = [
          31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
        ];
        for (final band in parameters.bands) {
          var nearest = 0;
          var distance = double.infinity;
          for (var i = 0; i < frequencies.length; i++) {
            final currentDistance =
                (band.centerFrequency - frequencies[i]).abs();
            if (currentDistance < distance) {
              distance = currentDistance;
              nearest = i;
            }
          }
          final requested = nearest < gainsDb.length ? gainsDb[nearest] : 0.0;
          // Android 原生 Equalizer 没有独立前级节点，只能将输入增益叠加到
          // 各频段并受系统频段范围限制；media_kit 使用真正的前级音量滤镜。
          final gain = (requested + inputGainDb)
              .clamp(parameters.minDecibels, parameters.maxDecibels)
              .toDouble();
          // 拖动单个频段时只写入实际变化的 band，避免每次都向原生
          // AudioEffect 连续发送全部频段参数，造成播放链路短暂中断。
          if ((band.gain - gain).abs() >= 0.01) {
            await band.setGain(gain);
          }
        }
        if (!_equalizer.enabled) {
          await _equalizer.setEnabled(true);
        }

        // 输出增益独立于 EQ 频段：正增益由 LoudnessEnhancer 提升，
        // 负增益由播放器最终音量衰减，不会改变 EQ 曲线。
        final previousAttenuationDb = math.min(_outputGainDb, 0.0);
        final nextOutputGainDb = outputGainDb.clamp(-12.0, 12.0).toDouble();
        final nextEnhancerGain = nextOutputGainDb.clamp(0.0, 12.0);
        if ((_outputGain.targetGain - nextEnhancerGain).abs() >= 0.01) {
          await _outputGain.setTargetGain(nextEnhancerGain);
        }
        if (nextOutputGainDb > 0.0) {
          if (!_outputGain.enabled) {
            await _outputGain.setEnabled(true);
          }
        } else if (_outputGain.enabled && !_player.playing) {
          await _outputGain.setEnabled(false);
        }
        _outputGainDb = nextOutputGainDb;
        _equalizerKeptFlatWhilePlaying = false;
        // 只有输出负增益衰减确实变化时才更新播放器音量；
        // EQ 频段滑块变化不应反复调用 setVolume。
        if ((previousAttenuationDb - math.min(_outputGainDb, 0.0)).abs() >=
            0.01) {
          await _applyOutputVolume();
        }
      } finally {
        if (shouldFadeIn) {
          await Future<void>.delayed(_equalizerEffectSettleDelay);
          await _fadePlayerVolume(_player.volume, _targetPlayerVolume());
        }
      }
    } catch (error) {
      debugPrint('[JustAudioEngine] equalizer apply failed: $error');
    }
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> insertItem(int index, EngineItem item) =>
      _player.insertAudioSource(index, (item as JustAudioItem).source);

  @override
  Future<void> insertItems(int index, List<EngineItem> items) {
    final sources = items
        .cast<JustAudioItem>()
        .map((e) => e.source)
        .toList(growable: false);
    return _player.insertAudioSources(index, sources);
  }

  @override
  Future<void> removeItem(int index) => _player.removeAudioSourceAt(index);

  @override
  Future<void> moveItem(int from, int to) => _player.moveAudioSource(from, to);

  @override
  Duration get position => _player.position;

  @override
  int? get currentIndex => _player.currentIndex;

  @override
  int get sequenceLength => _player.sequence.length;

  @override
  bool get hasLoadedSource => _player.audioSource != null;

  @override
  bool get playing => _player.playing;

  @override
  EngineProcessingState get processingState =>
      switch (_player.processingState) {
        ProcessingState.idle => EngineProcessingState.idle,
        ProcessingState.loading => EngineProcessingState.loading,
        ProcessingState.ready => EngineProcessingState.ready,
        ProcessingState.buffering => EngineProcessingState.buffering,
        ProcessingState.completed => EngineProcessingState.completed,
      };

  @override
  EngineLoopMode get loopMode => switch (_player.loopMode) {
    LoopMode.off => EngineLoopMode.none,
    LoopMode.one => EngineLoopMode.single,
    LoopMode.all => EngineLoopMode.all,
  };

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<Duration> get bufferedPositionStream => _player.bufferedPositionStream;

  @override
  Stream<EnginePlaybackState> get playbackStateStream =>
      _player.playerStateStream.map(
        (s) => EnginePlaybackState(
          playing: s.playing,
          processingState: switch (s.processingState) {
            ProcessingState.idle => EngineProcessingState.idle,
            ProcessingState.loading => EngineProcessingState.loading,
            ProcessingState.ready => EngineProcessingState.ready,
            ProcessingState.buffering => EngineProcessingState.buffering,
            ProcessingState.completed => EngineProcessingState.completed,
          },
        ),
      );

  @override
  Stream<EngineError> get errorStream => _player.errorStream.map(
    (e) => EngineError(message: e.message ?? '', index: e.index),
  );

  @override
  Stream<int?> get currentIndexStream => _player.currentIndexStream;
}
