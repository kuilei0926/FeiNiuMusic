import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/state/settings_player_style_state.dart';

void main() {
  test('player style preset loads and saves selected preset', () async {
    SharedPreferences.setMockInitialValues({
      'player_style_preset': 'poster',
      'mini_lyrics_enabled': false,
      'mini_lyrics_alignment': 'right',
    });

    await PlayerStyleSettings.ensureLoaded();
    expect(PlayerStyleSettings.stylePreset.value, PlayerStylePreset.poster);
    expect(PlayerStyleSettings.miniLyricsEnabled.value, isFalse);

    await PlayerStyleSettings.setStylePreset(PlayerStylePreset.classic);
    expect(PlayerStyleSettings.stylePreset.value, PlayerStylePreset.classic);
    // 旧版三行歌词的独立对齐值迁移到统一的歌词位置设置。
    expect(PlayerStyleSettings.lyricAlignment.value, 'right');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('player_style_preset'), 'classic');
  });
}
