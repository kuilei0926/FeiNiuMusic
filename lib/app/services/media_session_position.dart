/// 系统媒体会话的进度由 `updatePosition + (now - updateTime) × speed` 自行外推，
/// 播放中不需要按进度定时推送。只有真实进度偏离外推值（拖动、卡顿缓冲、
/// 切歌回零）超过 [tolerance] 时才需要补发一次 PlaybackState。
bool mediaSessionPositionDrifted({
  required Duration? sentPosition,
  required DateTime? sentAt,
  required bool playing,
  required double speed,
  required Duration position,
  required DateTime now,
  Duration tolerance = const Duration(seconds: 1),
}) {
  if (sentPosition == null || sentAt == null) return true;
  final elapsedMs = playing ? now.difference(sentAt).inMilliseconds : 0;
  final expectedMs = sentPosition.inMilliseconds + elapsedMs * speed;
  return (position.inMilliseconds - expectedMs).abs() >
      tolerance.inMilliseconds;
}
