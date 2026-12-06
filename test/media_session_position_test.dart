import 'package:feiniu_music/app/services/media_session_position.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 5, 8);

  bool drifted({
    Duration? sent = const Duration(seconds: 10),
    DateTime? sentAt,
    bool playing = true,
    double speed = 1,
    required Duration position,
    required Duration after,
  }) => mediaSessionPositionDrifted(
    sentPosition: sent,
    sentAt: sentAt ?? t0,
    playing: playing,
    speed: speed,
    position: position,
    now: t0.add(after),
  );

  test('首次同步必须发送', () {
    expect(
      mediaSessionPositionDrifted(
        sentPosition: null,
        sentAt: null,
        playing: true,
        speed: 1,
        position: Duration.zero,
        now: t0,
      ),
      isTrue,
    );
  });

  test('正常播放推进与外推一致时不重发', () {
    expect(
      drifted(
        position: const Duration(seconds: 70),
        after: const Duration(seconds: 60),
      ),
      isFalse,
    );
    // 快照最多滞后几百毫秒，仍在容差内。
    expect(
      drifted(
        position: const Duration(milliseconds: 69600),
        after: const Duration(seconds: 60),
      ),
      isFalse,
    );
  });

  test('倍速按 speed 外推', () {
    expect(
      drifted(
        speed: 1.5,
        position: const Duration(seconds: 25),
        after: const Duration(seconds: 10),
      ),
      isFalse,
    );
    expect(
      drifted(
        speed: 1,
        position: const Duration(seconds: 25),
        after: const Duration(seconds: 10),
      ),
      isTrue,
    );
  });

  test('拖动进度或卡顿时重发', () {
    expect(
      drifted(
        position: const Duration(seconds: 90),
        after: const Duration(seconds: 2),
      ),
      isTrue,
    );
    // 缓冲卡住：系统还在外推，实际进度停在原地。
    expect(
      drifted(
        position: const Duration(seconds: 10),
        after: const Duration(seconds: 3),
      ),
      isTrue,
    );
  });

  test('暂停时不外推，暂停中拖动才重发', () {
    expect(
      drifted(
        playing: false,
        position: const Duration(seconds: 10),
        after: const Duration(minutes: 5),
      ),
      isFalse,
    );
    expect(
      drifted(
        playing: false,
        position: const Duration(seconds: 40),
        after: const Duration(minutes: 5),
      ),
      isTrue,
    );
  });
}
