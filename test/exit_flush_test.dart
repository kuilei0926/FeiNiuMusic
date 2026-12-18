import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:feiniu_music/app/services/db/db_constants.dart';
import 'package:feiniu_music/app/services/db/db_helper.dart';
import 'package:feiniu_music/app/services/listening_recorder_service.dart';
import 'package:feiniu_music/app/services/stats_service.dart';
import 'package:feiniu_music/app/state/player_state.dart';
import 'package:feiniu_music/app/state/song_state.dart';
import 'package:feiniu_music/app/utils/app_data_directory.dart';

class _FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getApplicationDocumentsPath() async => '/documents';

  @override
  Future<String?> getApplicationSupportPath() async => '/support';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = Directory.systemTemp.createTempSync('exit_flush_test');
    DbHelper.instance.resetForTest(
      overridePath: p.join(tempDir.path, 'feiniu_music.db'),
    );
  });

  tearDown(() {
    DbHelper.instance.resetForTest();
    tempDir.deleteSync(recursive: true);
  });

  test('退出前等待统计写库，写库进行中新累计的部分也不丢', () async {
    final stats = StatsService.instance;
    final recorder = ListeningRecorderService.instance;
    Future<void> play(String id) async {
      final snapshot = PlaybackSnapshot(
        song: SongEntity(id: id, title: id, artist: 'a'),
        queue: const [],
        index: 0,
        position: Duration.zero,
        duration: null,
        bufferedPosition: Duration.zero,
        isPlaying: true,
      );
      for (final service in [stats.onSnapshot, recorder.onSnapshot]) {
        service(snapshot);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      for (final service in [stats.onSnapshot, recorder.onSnapshot]) {
        service(snapshot);
      }
    }

    await play('s1');
    // 切到 s2 会触发 s1 异步写库，s2 在写库进行中累计。
    await play('s2');
    await Future.wait([stats.flushAndWait(), recorder.flushAndWait()]);

    final db = await DbHelper.instance.database;
    final songs = await db.query(DbConstants.tableSongStats, orderBy: 'songId');
    final events = await db.query(
      DbConstants.tableReportEvents,
      orderBy: 'songId',
    );
    expect(songs.map((row) => row['songId']), ['s1', 's2']);
    expect(songs.every((row) => (row['listenMs']! as int) > 0), isTrue);
    expect(events.map((row) => row['songId']), ['s1', 's2']);
  });

  test('Linux 应用数据不放进用户的文档文件夹', () async {
    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider();
    addTearDown(() {
      PathProviderPlatform.instance = original;
      debugDefaultTargetPlatformOverride = null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect((await appDataDirectory()).path, '/support');
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect((await appDataDirectory()).path, '/documents');
  });
}
