import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:feiniu_music/app/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stable builds check the official repository release', () async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(
            options.uri.path,
            '/repos/kuilei0926/FeiNiuMusic/releases/latest',
          );
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'tag_name': 'v1.7.2',
                'html_url':
                    'https://github.com/kuilei0926/FeiNiuMusic/releases/tag/v1.7.2',
              },
            ),
          );
        },
      ),
    );

    final service = AppUpdateService.forTest(dio);
    final update = await service.checkLatest('1.7.1');
    expect(update.hasUpdate, isTrue);
    expect(update.latestVersion, '1.7.2');
    expect(update.releaseUrl, contains('/kuilei0926/'));
    expect((await service.checkLatest('1.7.2')).hasUpdate, isFalse);
    dio.close();
  });

  test('version display omits the internal build number', () async {
    PackageInfo.setMockInitialValues(
      appName: '飞牛音乐',
      packageName: 'com.feiniu.music',
      version: '1.6.9',
      buildNumber: '2',
      buildSignature: '',
    );
    expect(await AppUpdateService.instance.currentVersion(), '1.6.9');
  });
}
