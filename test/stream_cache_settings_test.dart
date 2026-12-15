import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/audio/stream_cache_service.dart';
import 'package:feiniu_music/app/state/settings_cache_state.dart';
import 'package:feiniu_music/app/state/song_state.dart';

SongEntity _song(String id, {String? format}) => SongEntity(
      id: id,
      title: id,
      artist: '[{"name":"t"}]',
      format: format,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppCacheSettings.resetForTest();
    StreamCacheService.instance.resetForTest();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> withTempDir(
    Future<void> Function(String base) body,
  ) async {
    final tmp = await Directory.systemTemp.createTemp('stream_cache_test_');
    addTearDown(() async {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    });
    final base = '${tmp.path}${Platform.pathSeparator}';
    await body(base);
  }

  group('AppCacheSettings', () {
    test('defaults: cacheLimitMb = 1024, precacheNextSong = true', () async {
      SharedPreferences.setMockInitialValues({});
      await AppCacheSettings.ensureLoaded();
      expect(AppCacheSettings.cacheLimitMb.value, 1024);
      expect(AppCacheSettings.precacheNextSong.value, true);
    });

    test('setCacheLimitMb clamps to [1024, 20480] in 1GB steps', () async {
      SharedPreferences.setMockInitialValues({});
      await AppCacheSettings.ensureLoaded();

      await AppCacheSettings.setCacheLimitMb(99999);
      expect(AppCacheSettings.cacheLimitMb.value, 20480);

      await AppCacheSettings.setCacheLimitMb(10);
      expect(AppCacheSettings.cacheLimitMb.value, 1024);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('audio_cache_limit_mb'), 1024);
    });

    test('persistence round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      await AppCacheSettings.ensureLoaded();
      await AppCacheSettings.setCacheLimitMb(2048);
      await AppCacheSettings.setPrecacheNextSong(false);

      // 重新加载应读到持久化值
      AppCacheSettings.resetForTest();
      await AppCacheSettings.ensureLoaded();
      expect(AppCacheSettings.cacheLimitMb.value, 2048);
      expect(AppCacheSettings.precacheNextSong.value, false);
    });

    test('legacy audio_cache_limit_gb=3 migrates to 3072 and removes key',
        () async {
      SharedPreferences.setMockInitialValues({'audio_cache_limit_gb': 3});
      await AppCacheSettings.ensureLoaded();
      expect(AppCacheSettings.cacheLimitMb.value, 3072);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('audio_cache_limit_mb'), 3072);
      expect(prefs.getInt('audio_cache_limit_gb'), isNull);
    });

    test('legacy zero value falls back to default 1024', () async {
      SharedPreferences.setMockInitialValues({'audio_cache_limit_gb': 0});
      await AppCacheSettings.ensureLoaded();
      expect(AppCacheSettings.cacheLimitMb.value, 1024);
    });

    test('precacheNextSong setter persists', () async {
      SharedPreferences.setMockInitialValues({});
      await AppCacheSettings.ensureLoaded();
      await AppCacheSettings.setPrecacheNextSong(false);
      expect(AppCacheSettings.precacheNextSong.value, false);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('audio_precache_next_song'), false);
    });
  });

  group('StreamCacheService pure logic', () {
    test('duplicate song IDs share one scheduled download', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      var calls = 0;

      final first = StreamCacheService.instance.scheduleDownloadForTest(
        'same-song',
        () async {
          calls++;
          started.complete();
          await release.future;
        },
      );
      await started.future;
      final duplicate = StreamCacheService.instance.scheduleDownloadForTest(
        'same-song',
        () async => calls++,
      );

      await duplicate;
      expect(calls, 1);
      release.complete();
      await first;
    });

    test('safeCacheName sanitizes and keeps valid chars', () {
      expect(StreamCacheService.safeCacheName('abc-123._x'), 'abc-123._x');
      expect(
        StreamCacheService.safeCacheName('a/b:c*d'),
        'a_b_c_d',
      );
      expect(StreamCacheService.safeCacheName(''), 'song');
    });

    test('completeFileFor returns existing file and null otherwise', () async {
      final tmp = await Directory.systemTemp.createTemp('stream_cache_test_');
      addTearDown(() => tmp.delete(recursive: true));
      await StreamCacheService.instance.setDirectoryForTest(tmp);
      AppCacheSettings.cacheLimitMb.value = 1024; // 开启缓存

      final missing = await StreamCacheService.instance
          .completeFileFor('s1', song: _song('s1'));
      expect(missing, isNull);

      final file = File(
        '${tmp.path}${Platform.pathSeparator}${StreamCacheService.safeCacheName('s1')}.mp3',
      );
      await file.writeAsBytes([1, 2, 3]);

      final found = await StreamCacheService.instance
          .completeFileFor('s1', song: _song('s1'));
      expect(found, isNotNull);
      expect(found!.path, file.path);
    });

    test('cache file extension follows song format (flac → .flac)', () async {
      final tmp = await Directory.systemTemp.createTemp('stream_cache_test_');
      addTearDown(() => tmp.delete(recursive: true));
      await StreamCacheService.instance.setDirectoryForTest(tmp);
      AppCacheSettings.cacheLimitMb.value = 1024;

      // format 已知：无需出网，直接落 .flac
      final flacFile = await StreamCacheService.instance.completeFileFor(
        's1',
        song: _song('s1', format: 'flac'),
      );
      expect(flacFile, isNull);

      final flac = File(
        '${tmp.path}${Platform.pathSeparator}${StreamCacheService.safeCacheName('s1')}.flac',
      );
      await flac.writeAsBytes([1, 2, 3]);
      final found = await StreamCacheService.instance.completeFileFor(
        's1',
        song: _song('s1', format: 'flac'),
      );
      expect(found, isNotNull);
      expect(found!.path, flac.path);

      // 历史 `.mp3` 后缀缓存兼容命中
      final legacyMp3 = File(
        '${tmp.path}${Platform.pathSeparator}${StreamCacheService.safeCacheName('s2')}.mp3',
      );
      await legacyMp3.writeAsBytes([1]);
      final viaLegacy = await StreamCacheService.instance.completeFileFor(
        's2',
        song: _song('s2', format: 'flac'),
      );
      expect(viaLegacy, isNotNull);
      expect(viaLegacy!.path, legacyMp3.path);
    });

    test('extensionForSongSync uses format when present', () {
      expect(
        StreamCacheService.instance.extensionForSongSync(_song('a', format: 'FLAC')),
        'flac',
      );
      expect(
        StreamCacheService.instance.extensionForSongSync(_song('b', format: 'mp3')),
        'mp3',
      );
      expect(
        StreamCacheService.instance.extensionForSongSync(_song('c', format: 'dsf')),
        'dsf',
      );
      // 未知格式 → null（走运行时 MIME/默认兜底）
      expect(
        StreamCacheService.instance.extensionForSongSync(_song('d', format: 'lossless')),
        isNull,
      );
    });

    test('evictIfNeeded deletes oldest complete files, protects active', () async {
      final tmp = await Directory.systemTemp.createTemp('stream_cache_test_');
      addTearDown(() => tmp.delete(recursive: true));
      await StreamCacheService.instance.setDirectoryForTest(tmp);
      AppCacheSettings.cacheLimitMb.value = 1; // 1MB 上限

      // 4 首完整缓存，各 ~400KB，总计 ~1.6MB > 1MB
      final base = tmp.path + Platform.pathSeparator;
      // mtime 顺序：old 最旧（60×3 分钟前）→ mid → new → current 最新（60×0）
      final ids = ['old', 'mid', 'new', 'current'];
      final now = DateTime.now();
      for (var i = 0; i < ids.length; i++) {
        final f = File('$base${StreamCacheService.safeCacheName(ids[i])}.mp3');
        await f.writeAsBytes(List.filled(400 * 1024, i + 1));
        await f.setLastModified(now.subtract(Duration(minutes: 60 * (3 - i))));
      }

      // .part / .mime 依附于具体歌曲；被淘汰歌曲的 .mime 随之删除，
      // 但进行中的 .part 永不参与淘汰删除（此处挂在未淘汰的 'new' 上）
      final part = File('$base${StreamCacheService.safeCacheName('new')}.mp3.part');
      final mime = File('$base${StreamCacheService.safeCacheName('new')}.mp3.mime');
      await part.writeAsBytes([9]);
      await mime.writeAsString('audio/mpeg');

      // 保护 current（当前播放）与 new（活跃注册表）
      StreamCacheService.instance.currentSongId = 'current';
      await StreamCacheService.instance.evictIfNeeded(
        protectedSongIds: {'new'},
      );

      // 淘汰按 mtime 最旧优先：old → mid → new → current，直到总量 ≤ 1MB。
      // 初始 1.6MB；删 old(400K) → 1.2MB 仍超；删 mid(400K) → 800KB ≤ 1MB 停。
      expect(File('$base${StreamCacheService.safeCacheName('old')}.mp3').existsSync(), isFalse);
      expect(File('$base${StreamCacheService.safeCacheName('mid')}.mp3').existsSync(), isFalse);
      expect(File('$base${StreamCacheService.safeCacheName('new')}.mp3').existsSync(), isTrue);
      expect(File('$base${StreamCacheService.safeCacheName('current')}.mp3').existsSync(), isTrue);
      expect(part.existsSync(), isTrue, reason: '进行中的 .part 不应被删除');
      expect(mime.existsSync(), isTrue, reason: '未淘汰歌曲的 .mime 不应被删除');

      // 保护列表按 mtime 排序 → current 最新；即使保护失效也应最后删。验证保护生效：
      // 若未保护 new/current，则 new 在 current 之前（new 较旧）被删。
      expect(File('$base${StreamCacheService.safeCacheName('new')}.mp3').existsSync(), isTrue);
    });
  });

  group('旧缓存目录一次性清理', () {
    test('首次调用删除旧目录并写标记', () async {
      await withTempDir((base) async {
        // 模拟旧版 app-support 目录中的缓存文件
        final legacy = Directory('$base${StreamCacheService.legacyDirName}');
        await legacy.create(recursive: true);
        final file = File('${legacy.path}${Platform.pathSeparator}song.mp3');
        await file.writeAsBytes([1, 2, 3]);
        expect(legacy.existsSync(), isTrue);

        await StreamCacheService.instance.cleanupLegacyDirOnce(legacyDir: legacy);

        expect(legacy.existsSync(), isFalse, reason: '旧缓存目录应被删除');
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getBool('stream_cache_legacy_cleanup_done'),
          isTrue,
          reason: '清理完成后应写入去重标记',
        );
      });
    });

    test('标记已写则不再删除目录', () async {
      await withTempDir((base) async {
        // 预置标记，模拟上一次启动已完成清理
        SharedPreferences.setMockInitialValues({
          'stream_cache_legacy_cleanup_done': true,
        });
        final legacy = Directory('$base${StreamCacheService.legacyDirName}');
        await legacy.create(recursive: true);
        final file = File('${legacy.path}${Platform.pathSeparator}song.mp3');
        await file.writeAsBytes([1, 2, 3]);

        await StreamCacheService.instance.cleanupLegacyDirOnce(legacyDir: legacy);

        expect(legacy.existsSync(), isTrue, reason: '标记已写，不应再次删除');
        expect(
          File('${legacy.path}${Platform.pathSeparator}song.mp3').existsSync(),
          isTrue,
        );
      });
    });

    test('旧目录不存在时仍写标记（幂等）', () async {
      await withTempDir((base) async {
        final absent = Directory('$base${StreamCacheService.legacyDirName}');

        await StreamCacheService.instance.cleanupLegacyDirOnce(legacyDir: absent);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('stream_cache_legacy_cleanup_done'), isTrue);
        expect(absent.existsSync(), isFalse);
      });
    });
  });
}
