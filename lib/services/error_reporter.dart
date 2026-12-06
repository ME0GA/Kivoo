import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../utils/crashlytics_sink.dart'
    if (dart.library.io) '../../utils/crashlytics_sink_io.dart';

/// Self-healing error logging (KIVOO_ERRFIX Phase 1).
///
/// Routes every uncaught error to exactly one sink, chosen by platform:
///
/// * **Web** — the Firestore `app_errors` collection (write-only; see
///   `firestore.rules`). Crashlytics does not support web.
/// * **Mobile (Android/iOS)** — Firebase Crashlytics (non-fatal).
///
/// Payload discipline (binding): a report carries ONLY the error type, a
/// truncated stack trace, the app version and a server timestamp. NO user
/// data whatsoever — no emails, no tokens, no message text, no UIDs, no
/// display names. The payload is built from the error object and its stack
/// only; the error *message* is deliberately NOT included, because messages
/// can embed user data (an address, a room code, a name).
///
/// Dedup (binding): the SAME error is written ONCE per session. The
/// signature is the error type plus the first stack frames; a broken loop
/// that throws the same error a thousand times produces one document, not
/// a thousand.
///
/// Reporting is best-effort and never throws: a failure to report (offline,
/// Firestore rules not deployed yet, Crashlytics not initialised) must
/// never break the app or surface as a second error.
typedef ErrorReportWriter = Future<void> Function(
  Map<String, dynamic> payload,
);

class ErrorReporter {
  ErrorReporter({bool? webMode, ErrorReportWriter? webWriter})
    : _webMode = webMode ?? kIsWeb,
      _webWriter = webWriter ?? _defaultWebWriter;

  /// The app-wide reporter, wired up in `main.dart`.
  static final ErrorReporter instance = ErrorReporter();

  /// Keep in sync with `version:` in pubspec.yaml.
  static const String appVersion = '1.0.0+2';

  /// Maximum stack-trace length stored per report (chars). Mirrors the
  /// `stack.size() <= 4000` check in `firestore.rules`.
  static const int maxStackChars = 4000;

  /// How many leading stack frames identify an error for dedup.
  static const int _signatureFrames = 3;

  final bool _webMode;
  final ErrorReportWriter _webWriter;

  /// Signatures already reported this session (in-memory only; a fresh
  /// app launch starts with an empty set, so a recurring bug is still
  /// reported once per session, not never again).
  final Set<String> _reportedSignatures = <String>{};

  static Future<void> _defaultWebWriter(
    Map<String, dynamic> payload,
  ) async {
    // A signed-out player is still a player: their errors go to
    // `guest_errors`, which the rules accept without auth (create only).
    // Signed-in players keep using `app_errors`.
    final bool signedIn = FirebaseAuth.instance.currentUser != null;
    await FirebaseFirestore.instance
        .collection(signedIn ? 'app_errors' : 'guest_errors')
        .add(payload);
  }

  /// Builds the report payload. Pure and unit-testable.
  ///
  /// Keys are exactly the fields the `app_errors` rule allows:
  /// `type`, `stack`, `version`, `timestamp`. Nothing else is ever added.
  static Map<String, dynamic> buildPayload(
    Object error, [
    StackTrace? stack,
  ]) {
    return <String, dynamic>{
      'type': error.runtimeType.toString(),
      'stack': truncateStack(stack?.toString() ?? ''),
      'version': appVersion,
      'timestamp': FieldValue.serverTimestamp(),
    };
  }

  /// Truncates a stack trace to [maxStackChars] characters.
  static String truncateStack(String stack) {
    if (stack.length <= maxStackChars) return stack;
    return stack.substring(0, maxStackChars);
  }

  /// Session signature of an error: its type plus its first stack frames.
  /// Two throws of the same bug from the same call site share a signature;
  /// the same exception type from a different call site does not.
  static String signatureFor(Object error, [StackTrace? stack]) {
    final frames = (stack?.toString() ?? '').split('\n').take(
      _signatureFrames,
    );
    return '${error.runtimeType}\n${frames.join('\n')}';
  }

  /// Reports [error] once per session. Returns immediately (fire-and-forget
  /// safe); never throws.
  Future<void> report(Object error, [StackTrace? stack]) async {
    // Dedup first: a hot loop must not be able to write thousands of docs.
    if (!_reportedSignatures.add(signatureFor(error, stack))) return;
    try {
      if (_webMode) {
        await _webWriter(buildPayload(error, stack));
      } else {
        await reportToCrashlytics(error, stack);
      }
    } catch (_) {
      // Best-effort only. Swallow: reporting must never raise a second
      // error, and the caller never awaits this anyway.
    }
  }

  /// How many distinct errors have been reported this session.
  /// Exposed for tests; not used by the app.
  @visibleForTesting
  int get reportedCount => _reportedSignatures.length;
}

