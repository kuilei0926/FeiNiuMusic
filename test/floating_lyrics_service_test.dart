import 'package:flutter_test/flutter_test.dart';
import 'package:feiniu_music/app/services/floating_lyrics_service.dart';

void main() {
  test('关闭悬浮歌词或无当前歌词时不生成 payload', () {
    expect(FloatingLyricsService.buildPayload(
      enabled: false, hasSong: true, currentLine: '歌词', nextLine: '', progress: 0.2,
    ), isNull);
    expect(FloatingLyricsService.buildPayload(
      enabled: true, hasSong: true, currentLine: ' ', nextLine: '', progress: 0.2,
    ), isNull);
  });

  test('生成当前行、下一行和归一化进度', () {
    final payload = FloatingLyricsService.buildPayload(
      enabled: true, hasSong: true, currentLine: ' 当前歌词 ', nextLine: ' 下一行 ', progress: 1.4,
    );
    expect(payload?['currentLine'], '当前歌词');
    expect(payload?['nextLine'], '下一行');
    expect(payload?['progress'], 1.0);
  });
}
