import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kivoo/services/retry.dart';

/// A [Random] whose nextDouble() is fixed, so backoff delays are exact:
/// the jitter factor is `0.5 + value` (0.5 => factor 1.0, no jitter).
class _FixedRandom implements Random {
  _FixedRandom(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

/// Records the delays retryWithBackoff asks for instead of really waiting.
class _SleepRecorder {
  final List<Duration> delays = <Duration>[];

  Future<void> call(Duration delay) async {
    delays.add(delay);
  }
}

void main() {
  group('isTransientError', () {
    test('timeouts, connection errors and 5xx are transient', () {
      expect(isTransientError(TimeoutException('slow')), isTrue);
      expect(isTransientError(http.ClientException('no route')), isTrue);
      expect(isTransientError(const HttpStatusException(500)), isTrue);
      expect(isTransientError(const HttpStatusException(503)), isTrue);
      expect(isTransientError(const HttpStatusException(599)), isTrue);
    });

    test('4xx and programming errors are not transient', () {
      expect(isTransientError(const HttpStatusException(400)), isFalse);
      expect(isTransientError(const HttpStatusException(404)), isFalse);
      expect(isTransientError(const HttpStatusException(429)), isFalse);
      expect(isTransientError(StateError('bug')), isFalse);
      expect(isTransientError(const FormatException('bad json')), isFalse);
    });
  });

  group('retryWithBackoff', () {
    test('returns on first success without sleeping', () async {
      final sleep = _SleepRecorder();
      var calls = 0;
      final result = await retryWithBackoff<int>(
        () async {
          calls++;
          return 42;
        },
        sleep: sleep.call,
        random: _FixedRandom(0.5),
      );
      expect(result, 42);
      expect(calls, 1);
      expect(sleep.delays, isEmpty);
    });

    test('retries a timeout, then succeeds, with growing backoff', () async {
      final sleep = _SleepRecorder();
      var calls = 0;
      final result = await retryWithBackoff<String>(
        () async {
          calls++;
          if (calls < 3) throw TimeoutException('attempt $calls');
          return 'ok';
        },
        sleep: sleep.call,
        random: _FixedRandom(0.5), // jitter factor exactly 1.0
      );
      expect(result, 'ok');
      expect(calls, 3);
      // 400ms before retry 1, 800ms before retry 2.
      expect(sleep.delays, const <Duration>[
        Duration(milliseconds: 400),
        Duration(milliseconds: 800),
      ]);
    });

    test('gives up after maxAttempts and rethrows the last error', () async {
      final sleep = _SleepRecorder();
      var calls = 0;
      await expectLater(
        retryWithBackoff<void>(
          () async {
            calls++;
            throw http.ClientException('down ($calls)');
          },
          sleep: sleep.call,
          random: _FixedRandom(0.5),
        ),
        throwsA(isA<http.ClientException>()),
      );
      expect(calls, 3); // default: 1 try + 2 retries, never a 4th
      expect(sleep.delays, hasLength(2));
    });

    test('does not retry a non-transient error', () async {
      final sleep = _SleepRecorder();
      var calls = 0;
      await expectLater(
        retryWithBackoff<void>(
          () async {
            calls++;
            throw StateError('programming error');
          },
          sleep: sleep.call,
          random: _FixedRandom(0.5),
        ),
        throwsStateError,
      );
      expect(calls, 1);
      expect(sleep.delays, isEmpty);
    });

    test('does not retry a 4xx HttpStatusException', () async {
      var calls = 0;
      await expectLater(
        retryWithBackoff<void>(
          () async {
            calls++;
            throw const HttpStatusException(404);
          },
          sleep: _SleepRecorder().call,
          random: _FixedRandom(0.5),
        ),
        throwsA(isA<HttpStatusException>()),
      );
      expect(calls, 1);
    });

    test('jitter scales the delay between 0.5x and 1.5x', () async {
      Future<List<Duration>> delaysFor(double randomValue) async {
        final sleep = _SleepRecorder();
        var calls = 0;
        await retryWithBackoff<void>(
          () async {
            calls++;
            if (calls == 1) throw TimeoutException('once');
          },
          sleep: sleep.call,
          random: _FixedRandom(randomValue),
        );
        return sleep.delays;
      }

      expect(await delaysFor(0), const <Duration>[
        Duration(milliseconds: 200), // 400ms * 0.5
      ]);
      expect(await delaysFor(0.999), const <Duration>[
        Duration(microseconds: 599600), // 400ms * 1.499
      ]);
    });

    test('backoff is capped at maxDelay', () async {
      final sleep = _SleepRecorder();
      var calls = 0;
      await expectLater(
        retryWithBackoff<void>(
          () async {
            calls++;
            throw TimeoutException('always');
          },
          maxAttempts: 5,
          initialDelay: const Duration(seconds: 2),
          maxDelay: const Duration(seconds: 3),
          sleep: sleep.call,
          random: _FixedRandom(0.5),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 5);
      // 2s, then capped: 3s, 3s, 3s (not 4s, 8s, 16s).
      expect(sleep.delays, const <Duration>[
        Duration(seconds: 2),
        Duration(seconds: 3),
        Duration(seconds: 3),
        Duration(seconds: 3),
      ]);
    });

    test('maxAttempts 1 means no retry; 0 is rejected', () async {
      var calls = 0;
      await expectLater(
        retryWithBackoff<void>(
          () async {
            calls++;
            throw TimeoutException('once only');
          },
          maxAttempts: 1,
          sleep: _SleepRecorder().call,
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 1);

      await expectLater(
        retryWithBackoff<void>(() async {}, maxAttempts: 0),
        throwsArgumentError,
      );
    });

    test('a custom retryIf overrides the transient set', () async {
      var calls = 0;
      final result = await retryWithBackoff<String>(
        () async {
          calls++;
          if (calls == 1) throw StateError('retry me anyway');
          return 'ok';
        },
        retryIf: (error) => error is StateError,
        sleep: _SleepRecorder().call,
        random: _FixedRandom(0.5),
      );
      expect(result, 'ok');
      expect(calls, 2);
    });
  });

  group('retryingHttpGet', () {
    final uri = Uri.parse('https://example.invalid/tracks');

    test('retries 5xx answers and returns the eventual 200', () async {
      final sleep = _SleepRecorder();
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response(calls < 3 ? 'err' : 'fine', calls < 3 ? 503 : 200);
      });
      final response = await retryingHttpGet(
        uri,
        client: client,
        sleep: sleep.call,
        random: _FixedRandom(0.5),
      );
      expect(response.statusCode, 200);
      expect(response.body, 'fine');
      expect(calls, 3);
      expect(sleep.delays, hasLength(2));
    });

    test('returns a 404 immediately without retrying', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response('missing', 404);
      });
      final response = await retryingHttpGet(
        uri,
        client: client,
        sleep: _SleepRecorder().call,
        random: _FixedRandom(0.5),
      );
      expect(response.statusCode, 404);
      expect(calls, 1);
    });

    test('throws HttpStatusException after exhausting 5xx retries', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response('err', 500);
      });
      await expectLater(
        retryingHttpGet(
          uri,
          client: client,
          sleep: _SleepRecorder().call,
          random: _FixedRandom(0.5),
        ),
        throwsA(
          isA<HttpStatusException>().having(
            (e) => e.statusCode,
            'statusCode',
            500,
          ),
        ),
      );
      expect(calls, 3);
    });

    test('a per-attempt timeout is retried, then surfaces', () async {
      var calls = 0;
      final client = MockClient((request) {
        calls++;
        // Never answers: the per-attempt timeout must fire instead.
        return Completer<http.Response>().future;
      });
      await expectLater(
        retryingHttpGet(
          uri,
          client: client,
          timeout: const Duration(milliseconds: 10),
          sleep: _SleepRecorder().call,
          random: _FixedRandom(0.5),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 3);
    });
  });
}
