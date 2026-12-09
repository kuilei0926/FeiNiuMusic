import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/audio/stream_cache_service.dart';
import 'package:feiniu_music/app/services/player_service.dart';
import 'package:feiniu_music/app/state/settings_cache_state.dart';

const _incompletePlaylist = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-TARGETDURATION:6
#EXT-X-MAP:URI="init.mp4"
#EXTINF:6.000,
seg0.m4s
#EXTINF:6.000,
seg1.m4s
''';

const _completePlaylist =
    '''
$_incompletePlaylist#EXT-X-ENDLIST
''';

void main() {
  // 不初始化 TestWidgetsFlutterBinding：它会把 HttpClient 换成一律返回 400 的
  // 假实现，回填测试需要真的请求本地 HttpServer。
  group('isTranscodeBufferedToEnd', () {
    const total = Duration(minutes: 4);

    test('缓冲进度落后结尾超过允许误差时未到结尾', () {
      expect(
        isTranscodeBufferedToEnd(
          total - transcodeBufferedEndSlack - const Duration(seconds: 1),
          total,
        ),
        isFalse,
      );
    });

    test('缓冲到允许误差以内即视为到结尾', () {
      expect(
        isTranscodeBufferedToEnd(total - transcodeBufferedEndSlack, total),
        isTrue,
      );
      expect(isTranscodeBufferedToEnd(total, total), isTrue);
    });

    test('曲目时长未知时不判定到结尾', () {
      expect(isTranscodeBufferedToEnd(total, null), isFalse);
      expect(isTranscodeBufferedToEnd(total, Duration.zero), isFalse);
    });
  });

  group('transcodePlaylistCovers', () {
    test('带 ENDLIST 的列表视为完整', () {
      expect(
        StreamCacheService.transcodePlaylistCovers(
          _completePlaylist,
          const Duration(minutes: 10),
        ),
        isTrue,
      );
    });

    test('无 ENDLIST 时按分片时长合计判断', () {
      expect(
        StreamCacheService.transcodePlaylistCovers(
          _incompletePlaylist,
          const Duration(seconds: 12),
        ),
        isTrue,
      );
      expect(
        StreamCacheService.transcodePlaylistCovers(
          _incompletePlaylist,
          const Duration(seconds: 13),
        ),
        isFalse,
      );
    });
  });

  group('StreamCacheService 转码回填', () {
    late Directory dir;
    late HttpServer server;
    late String playlist;
    late Set<String> failingPaths;
    late Completer<void> releaseSegments;
    late List<String> requests;

    setUp(() async {
      AppCacheSettings.resetForTest();
      SharedPreferences.setMockInitialValues({});
      StreamCacheService.instance.resetForTest();
      dir = await Directory.systemTemp.createTemp('transcode_backfill_test_');
      await StreamCacheService.instance.setDirectoryForTest(dir);

      playlist = _completePlaylist;
      failingPaths = {};
      releaseSegments = Completer<void>()..complete();
      requests = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.path;
        requests.add(path);
        if (path.endsWith('.m3u8')) {
          request.response.write(playlist);
        } else {
          await releaseSegments.future;
          if (failingPaths.contains(path)) {
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.add(path.codeUnits);
          }
        }
        await request.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      StreamCacheService.instance.resetForTest();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    String hlsUrl() => 'http://127.0.0.1:${server.port}/hls/index.m3u8';

    File cachedFile(String songId, String codec) => File(
      '${dir.path}${Platform.pathSeparator}'
      'tc_${StreamCacheService.safeCacheName(songId)}_$codec.mp4',
    );

    List<File> partFiles() => dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.part'))
        .toList();

    test('完整列表按顺序拼接 init 与各分片', () async {
      await StreamCacheService.instance.cacheTranscodedSong(
        'song',
        'opus',
        hlsUrl(),
        minDuration: const Duration(seconds: 12),
      );

      final file = cachedFile('song', 'opus');
      expect(file.existsSync(), isTrue);
      expect(
        String.fromCharCodes(file.readAsBytesSync()),
        '/hls/init.mp4/hls/seg0.m4s/hls/seg1.m4s',
      );
      expect(partFiles(), isEmpty);
    });

    test('列表未转完时不落半首歌', () async {
      playlist = _incompletePlaylist;

      await StreamCacheService.instance.cacheTranscodedSong(
        'song',
        'opus',
        hlsUrl(),
        minDuration: const Duration(minutes: 4),
      );

      expect(cachedFile('song', 'opus').existsSync(), isFalse);
      expect(partFiles(), isEmpty);
      expect(requests, ['/hls/index.m3u8']);
    });

    test('分片下载失败时删除 .part、不落完整文件', () async {
      failingPaths = {'/hls/seg1.m4s'};

      await StreamCacheService.instance.cacheTranscodedSong(
        'song',
        'opus',
        hlsUrl(),
      );

      expect(cachedFile('song', 'opus').existsSync(), isFalse);
      expect(partFiles(), isEmpty);
    });

    test('同一首歌同一格式并发回填只下载一次', () async {
      releaseSegments = Completer<void>();

      final first = StreamCacheService.instance.cacheTranscodedSong(
        'song',
        'opus',
        hlsUrl(),
      );
      final second = StreamCacheService.instance.cacheTranscodedSong(
        'song',
        'opus',
        hlsUrl(),
      );
      expect(identical(first, second), isTrue);

      releaseSegments.complete();
      await Future.wait([first, second]);

      expect(requests.where((p) => p.endsWith('.m3u8')), hasLength(1));
      expect(cachedFile('song', 'opus').existsSync(), isTrue);
    });
  });

  group('StreamCacheService 遗留 .part 清理', () {
    late Directory dir;

    setUp(() async {
      AppCacheSettings.resetForTest();
      SharedPreferences.setMockInitialValues({});
      StreamCacheService.instance.resetForTest();
      dir = await Directory.systemTemp.createTemp('stale_parts_test_');
      await StreamCacheService.instance.setDirectoryForTest(dir);
    });

    tearDown(() async {
      StreamCacheService.instance.resetForTest();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    test('只清上次运行遗留的 .part，不删本次进行中的下载', () async {
      final sep = Platform.pathSeparator;
      final stale = File('${dir.path}${sep}stale.mp3.part')
        ..writeAsBytesSync([1]);

      await StreamCacheService.instance.ensureDirForTest();
      expect(stale.existsSync(), isFalse);

      final downloading = File('${dir.path}${sep}downloading.flac.part')
        ..writeAsBytesSync([2]);
      await StreamCacheService.instance.ensureDirForTest();
      expect(downloading.existsSync(), isTrue);
    });
  });
}
