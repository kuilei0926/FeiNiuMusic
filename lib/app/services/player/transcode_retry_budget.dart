/// 转码 HLS 播放中途加载失败时的重试额度。
///
/// 弱网下 ExoPlayer 拉播放列表或分片失败会报 `Source error`。歌曲已经正常
/// 播出过，说明设备能解这个音质，此时应按原音质原地重试，而不是降级 mp3
/// （又一次冷启动）或退直连（原始文件更大）。
///
/// 同一首歌最多连续重试 [maxAttempts] 次；从上次重试的位置往后又正常播了
/// [resetAfter] 再出错，重新计数，避免一首长歌只有几次机会。
class TranscodeRetryBudget {
  TranscodeRetryBudget({
    this.maxAttempts = 3,
    this.resetAfter = const Duration(seconds: 30),
  });

  final int maxAttempts;
  final Duration resetAfter;

  String? _songId;
  int _attempts = 0;
  Duration _lastPosition = Duration.zero;

  /// ExoPlayer 加载失败（`ExoPlaybackException.TYPE_SOURCE`）的报错文案。
  /// 解码器失败是 `MediaCodecAudioRenderer error` 等，不会以此开头。
  static bool isSourceError(String message) =>
      message.startsWith('Source error');

  /// 第 [attempt] 次重试前的等待：2s、4s、8s。ExoPlayer 报错前已自己重试过
  /// 几次，立刻重载大概率还连不上。
  static Duration delayFor(int attempt) => Duration(seconds: 1 << attempt);

  /// 申请一次重试，返回这是第几次（从 1 开始）；额度用完返回 null。
  int? take(String songId, Duration position) {
    if (_songId != songId || position >= _lastPosition + resetAfter) {
      _songId = songId;
      _attempts = 0;
    }
    if (_attempts >= maxAttempts) return null;
    _attempts++;
    _lastPosition = position;
    return _attempts;
  }
}
