import 'package:feiniu_music/app/services/player/transcode_retry_budget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TranscodeRetryBudget.isSourceError', () {
    test('matches ExoPlayer source errors', () {
      expect(TranscodeRetryBudget.isSourceError('Source error'), isTrue);
      expect(
        TranscodeRetryBudget.isSourceError('Source error: HttpDataSource'),
        isTrue,
      );
    });

    test('does not match decoder or other errors', () {
      expect(
        TranscodeRetryBudget.isSourceError(
          'MediaCodecAudioRenderer error, index=0',
        ),
        isFalse,
      );
      expect(
        TranscodeRetryBudget.isSourceError('Unexpected runtime error'),
        isFalse,
      );
      expect(TranscodeRetryBudget.isSourceError(''), isFalse);
    });
  });

  test('delays back off 2s, 4s, 8s', () {
    expect(TranscodeRetryBudget.delayFor(1), const Duration(seconds: 2));
    expect(TranscodeRetryBudget.delayFor(2), const Duration(seconds: 4));
    expect(TranscodeRetryBudget.delayFor(3), const Duration(seconds: 8));
  });

  test('allows maxAttempts retries at the same spot, then refuses', () {
    final budget = TranscodeRetryBudget();
    const pos = Duration(seconds: 99);
    expect(budget.take('a', pos), 1);
    expect(budget.take('a', pos), 2);
    expect(budget.take('a', pos), 3);
    expect(budget.take('a', pos), isNull);
    expect(budget.take('a', pos + const Duration(seconds: 5)), isNull);
  });

  test('another song starts a fresh budget', () {
    final budget = TranscodeRetryBudget(maxAttempts: 1);
    expect(budget.take('a', Duration.zero), 1);
    expect(budget.take('a', Duration.zero), isNull);
    expect(budget.take('b', Duration.zero), 1);
  });

  test('playing on past resetAfter refills the budget', () {
    final budget = TranscodeRetryBudget(maxAttempts: 1);
    expect(budget.take('a', const Duration(seconds: 60)), 1);
    expect(budget.take('a', const Duration(seconds: 89)), isNull);
    expect(budget.take('a', const Duration(seconds: 90)), 1);
  });
}
