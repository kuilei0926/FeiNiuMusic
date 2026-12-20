import 'package:flutter_test/flutter_test.dart';
import 'package:feiniu_music/app/services/floating_lyrics_service.dart';

void main() {
  test('关闭悬浮歌词或无当前歌词时不生成 payload', () {
    expect(FloatingLyricsService.buildPayload(
      enabled: false, hasSong: true, currentLine: '歌词', nextLine: '',
    ), isNull);
    expect(FloatingLyricsService.buildPayload(
      enabled: true, hasSong: true, currentLine: ' ', nextLine: '',
    ), isNull);
  });

  test('只传递当前行和下一行歌词，不包含标题或进度条数据', () {
    final payload = FloatingLyricsService.buildPayload(
      enabled: true, hasSong: true, currentLine: ' 当前歌词 ', nextLine: ' 下一行 ',
    );
    expect(payload?['currentLine'], '当前歌词');
    expect(payload?['nextLine'], '下一行');
    expect(payload?.containsKey('progress'), isFalse);
    expect(payload?['words'], isEmpty);
    expect(payload?['positionMs'], 0);
    expect(payload?.containsKey('title'), isFalse);
  });

  test('逐字歌词时间与播放进度会传递给原生悬浮窗', () {
    final words = <Map<String, Object?>>[
      {'text': '飞', 'startMs': 1000, 'endMs': 1200},
      {'text': '翔', 'startMs': 1200, 'endMs': 1500},
    ];
    final payload = FloatingLyricsService.buildPayload(
      enabled: true,
      hasSong: true,
      currentLine: '飞翔',
      nextLine: '',
      words: words,
      positionMs: 1300,
    );
    expect(payload?['words'], words);
    expect(payload?['positionMs'], 1300);
  });
}
