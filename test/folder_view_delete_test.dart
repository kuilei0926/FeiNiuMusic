import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:feiniu_music/app/services/feiniu/api_client.dart';

void main() {
  late List<RequestOptions> requests;
  late FeiNiuApiClient api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'code': 0, 'msg': '', 'data': null},
            ),
          );
        },
      ),
    );
    api = FeiNiuApiClient.instance;
    api.setDioForTest(dio);
    await api.setAuth('https://nas.test', 'test-token');
  });

  test('仅从音乐库移除时 isPermanent 为 false', () async {
    await api.deleteFolderViewTracks(
      ['track-1'],
      isPermanent: false,
    );

    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.uri.path, '/music/api/v1/folder-view/delete');
    expect(request.data, {
      'folderPaths': <String>[],
      'isPermanent': false,
      'trackGUIDs': ['track-1'],
    });
  });

  test('移除并删除文件时 isPermanent 为 true', () async {
    await api.deleteFolderViewTracks(
      ['track-2'],
      isPermanent: true,
    );

    expect(requests.single.data, {
      'folderPaths': <String>[],
      'isPermanent': true,
      'trackGUIDs': ['track-2'],
    });
  });
}
