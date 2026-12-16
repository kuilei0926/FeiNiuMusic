import 'package:flutter_test/flutter_test.dart';

import 'package:feiniu_music/app/services/p2p/p2p_runtime.dart';

void main() {
  test('log times convert UTC and explicit offsets to device local time', () {
    const utc = P2pRuntimeEvent(
      at: '2026-12-16T05:20:30Z',
      stage: 'stun',
      message: '',
    );
    const offset = P2pRuntimeEvent(
      at: '2026-12-16T13:20:30+08:00',
      stage: 'stun',
      message: '',
    );
    final local = DateTime.parse(utc.localTimeText);
    expect(local.isUtc, isFalse);
    expect(local.isAtSameMomentAs(DateTime.parse(utc.at)), isTrue);
    expect(offset.localTimeText, utc.localTimeText);
    expect(utc.localTimeText, contains(' '));
  });

  test('legacy log times are preserved when timezone is unavailable', () {
    const event = P2pRuntimeEvent(at: '12:00:00', stage: '', message: '');
    expect(event.localTimeText, '12:00:00');
  });

  test('decodes a local P2P proxy address', () {
    expect(
      decodeP2pStart('{"url":"http://127.0.0.1:43210"}'),
      'http://127.0.0.1:43210',
    );
  });

  test('keeps redacted tunnel diagnostics from a failed start', () {
    expect(
      () => decodeP2pStart(
        '{"error":"P2P: punch timeout","status":{'
        '"connected":false,"stage":"reconnecting",'
        '"remote":"198.51.100.20:9000","events":[{'
        '"at":"12:00:00","stage":"stun",'
        '"message":"mapped endpoint available"}]}}',
      ),
      throwsA(
        isA<P2pStartException>()
            .having(
              (error) => error.message,
              'message',
              contains('punch timeout'),
            )
            .having((error) => error.status?.stage, 'stage', 'reconnecting')
            .having(
              (error) => error.status?.remote,
              'remote',
              '198.51.100.20:9000',
            )
            .having(
              (error) => error.status?.events.single.stage,
              'first event stage',
              'stun',
            ),
      ),
    );
  });
}
