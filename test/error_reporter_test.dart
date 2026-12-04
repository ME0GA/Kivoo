import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/services/error_reporter.dart';

// An error whose message is full of user data. The reporter must NEVER
// put the message (or anything derived from user state) into a payload.
class _UserDataError implements Exception {
  @override
  String toString() =>
      'Auth failed for youssef@example.com token=sekret-abc-123 '
      'uid=user-uid-999 name=Youssef room=secret-room-code';
}

void main() {
  group('ErrorReporter payloads', () {
    test('payload has exactly the four allowed fields', () {
      final payload = ErrorReporter.buildPayload(
        StateError('boom'),
        StackTrace.fromString('#0 foo (file.dart:1:2)'),
      );
      expect(
        payload.keys.toSet(),
        {'type', 'stack', 'version', 'timestamp'},
      );
    });

    test('payload contains no user data from the error message', () {
      final payload = ErrorReporter.buildPayload(
        _UserDataError(),
        StackTrace.fromString('#0 foo (file.dart:1:2)'),
      );
      final values = payload.values
          .whereType<String>()
          .join('\n');
      expect(values, isNot(contains('youssef@example.com')));
      expect(values, isNot(contains('sekret-abc-123')));
      expect(values, isNot(contains('user-uid-999')));
      expect(values, isNot(contains('Youssef')));
      expect(values, isNot(contains('secret-room-code')));
      // The type is the class name only — no message leaks through it.
      expect(payload['type'], '_UserDataError');
    });

    test('stack is truncated to the 4000-char cap', () {
      final longStack = 'x' * 5000;
      final payload = ErrorReporter.buildPayload(
        StateError('boom'),
        StackTrace.fromString(longStack),
      );
      expect((payload['stack'] as String).length,
          ErrorReporter.maxStackChars);
      expect(ErrorReporter.truncateStack('short'), 'short');
    });

    test('stack is empty when the error has no stack trace', () {
      final payload = ErrorReporter.buildPayload(StateError('boom'));
      expect(payload['stack'], '');
    });

    test('version matches pubspec', () {
      final payload = ErrorReporter.buildPayload(StateError('boom'));
      expect(payload['version'], '1.0.0+1');
    });
  });

  group('ErrorReporter dedup (once per session)', () {
    late List<Map<String, dynamic>> written;
    late ErrorReporter reporter;

    setUp(() {
      written = <Map<String, dynamic>>[];
      reporter = ErrorReporter(
        webMode: true,
        webWriter: (payload) async {
          written.add(payload);
        },
      );
    });

    test('the same error + stack is written once', () async {
      final stack = StackTrace.fromString('#0 foo (file.dart:1:2)');
      await reporter.report(StateError('boom'), stack);
      await reporter.report(StateError('boom'), stack);
      await reporter.report(StateError('boom'), stack);
      expect(written, hasLength(1));
      expect(reporter.reportedCount, 1);
    });

    test('the same error from a different call site is written again', () async {
      await reporter.report(
        StateError('boom'),
        StackTrace.fromString('#0 foo (file.dart:1:2)'),
      );
      await reporter.report(
        StateError('boom'),
        StackTrace.fromString('#0 bar (other.dart:9:9)'),
      );
      expect(written, hasLength(2));
    });

    test('a different error type with the same stack is written again',
        () async {
      final stack = StackTrace.fromString('#0 foo (file.dart:1:2)');
      await reporter.report(StateError('boom'), stack);
      await reporter.report(ArgumentError('nope'), stack);
      expect(written, hasLength(2));
    });

    test('a failing writer never throws out of report()', () async {
      final failing = ErrorReporter(
        webMode: true,
        webWriter: (_) async => throw StateError('firestore down'),
      );
      await expectLater(
        failing.report(StateError('boom')),
        completes,
      );
      // The signature was still consumed: the retry in the same session
      // does not write again (a broken loop cannot spam the collection).
      expect(failing.reportedCount, 1);
    });
  });

  group('ErrorReporter mobile path', () {
    test('reporting without Firebase initialised never throws', () async {
      // In tests there is no Firebase app, so the real Crashlytics sink
      // fails internally — report() must swallow that.
      final reporter = ErrorReporter(webMode: false);
      await expectLater(
        reporter.report(StateError('boom')),
        completes,
      );
    });
  });
}
