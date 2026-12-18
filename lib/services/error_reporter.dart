import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../utils/crashlytics_sink.dart'
    if (dart.library.io) '../../utils/crashlytics_sink_io.dart';

/// Self-healing error logging (KIVOO_ERRFIX Phase 1).
///
/// Routes every uncaught error to one always-on sink, chosen by platform,
/// plus Sentry when it is configured:
///
/// * **Web** — the Firestore `app_errors` collection (write-only; see
///   `firestore.rules`). Crashlytics does not support web.
/// * **Mobile (Android/iOS)** — Firebase Crashlytics (non-fatal).
/// * **Sentry (optional, any platform)** — only when the build carries a
///   DSN: `flutter build ... --dart-define=SENTRY_DSN=<dsn>` (optionally
///   `--dart-define=SENTRY_ENVIRONMENT=<name>`, default `production`).
///   With no DSN — every build today — the Sentry path is a strict no-op
///   and nothing changes. No DSN is committed to the repo. The SDK is
///   initialised lazily on the first report (or eagerly via
///   [ErrorReporter.initSentry] from startup), so this file needs no
///   main.dart wiring; note that native (NDK/iOS) crash capture would
///   additionally need `SentryFlutter.init` wrapping `runApp` in main,
///   which is deliberately not wired up — Dart errors reported through
///   this class are what Sentry receives.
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

/// Sends one error to Sentry. Injectable for tests, like [ErrorReportWriter].
typedef SentryReportWriter = Future<void> Function(
  Object error,
  StackTrace? stack,
);

class ErrorReporter {
  ErrorReporter({
    bool? webMode,
    ErrorReportWriter? webWriter,
    SentryReportWriter? sentryWriter,
  }) : _webMode = webMode ?? kIsWeb,
       _webWriter = webWriter ?? _defaultWebWriter,
       _sentryWriter = sentryWriter ?? _defaultSentryWriter;

  /// The app-wide reporter, wired up in `main.dart`.
  static final ErrorReporter instance = ErrorReporter();

  /// Keep in sync with `version:` in pubspec.yaml.
  static const String appVersion = '1.0.0+2';

  /// Maximum stack-trace length stored per report (chars). Mirrors the
  /// `stack.size() <= 4000` check in `firestore.rules`.
  static const int maxStackChars = 4000;

  /// How many leading stack frames identify an error for dedup.
  static const int _signatureFrames = 3;

  /// Hard cap on distinct errors reported per session, so a storm of
  /// varying stacks cannot flood app_errors (step 18: log cleanup).
  static const int maxReportsPerSession = 20;

  final bool _webMode;
  final ErrorReportWriter _webWriter;
  final SentryReportWriter _sentryWriter;

  /// Sentry DSN from the build environment; empty (the default) disables
  /// Sentry entirely. Never hardcode a DSN here.
  static const String _sentryDsn = String.fromEnvironment('SENTRY_DSN');

  /// Whether this build was given a Sentry DSN.
  static bool get sentryConfigured => _sentryDsn.isNotEmpty;

  /// In-flight/finished Sentry initialisation, so concurrent first
  /// reports share one `Sentry.init` instead of racing it.
  static Future<void>? _sentryInit;

  /// Initialises Sentry when a DSN is configured; a no-op otherwise.
  /// Called lazily by the first report, and safe to call eagerly from
  /// startup. Never throws: a bad DSN or SDK failure just leaves Sentry
  /// off (and the next report retries initialisation once more).
  static Future<void> initSentry() {
    if (!sentryConfigured) return Future<void>.value();
    return _sentryInit ??= _initSentry();
  }

  static Future<void> _initSentry() async {
    try {
      await Sentry.init((options) {
        options.dsn = _sentryDsn;
        options.release = 'kivoo@$appVersion';
        options.environment = const String.fromEnvironment(
          'SENTRY_ENVIRONMENT',
          defaultValue: 'production',
        );
        // Errors only: no performance tracing, no breadcrumbs, no PII.
        options.tracesSampleRate = 0;
        options.sendDefaultPii = false;
        options.maxBreadcrumbs = 0;
        options.beforeBreadcrumb = (breadcrumb, hint) => null;
        // Payload discipline (see the class doc) applies to Sentry too:
        // strip everything except error type + stack before sending.
        options.beforeSend = (event, hint) => scrubSentryEvent(event);
        // This reporter is the single entry point and dedups per session;
        // the SDK's isolate integration would bypass that and double-
        // report, so it is removed. main.dart already routes Flutter,
        // platform-dispatcher and zone errors into report().
        for (final integration
            in options.integrations
                .whereType<IsolateErrorIntegration>()
                .toList()) {
          options.removeIntegration(integration);
        }
      });
    } catch (_) {
      // Leave Sentry off; clear the memo so a later report can retry.
      _sentryInit = null;
    }
  }

  /// Removes everything the payload discipline forbids from a Sentry
  /// event: the exception *message* (which can embed user data), user,
  /// request, breadcrumbs, tags, extra data and device/app contexts.
  /// What remains is the error type, its stack trace, release and
  /// environment — the same information the other sinks receive.
  @visibleForTesting
  static SentryEvent scrubSentryEvent(SentryEvent event) {
    event.message = null;
    event.user = null;
    event.request = null;
    event.serverName = null;
    event.breadcrumbs = null;
    event.tags = null;
    // ignore: deprecated_member_use
    event.extra = null;
    event.contexts = Contexts();
    for (final exception in event.exceptions ?? const <SentryException>[]) {
      exception.value = '';
      exception.throwable = null;
    }
    return event;
  }

  static Future<void> _defaultSentryWriter(
    Object error,
    StackTrace? stack,
  ) async {
    if (!sentryConfigured) return;
    await initSentry();
    if (!Sentry.isEnabled) return;
    // beforeSend (scrubSentryEvent) strips the message and all user
    // data before this leaves the device.
    await Sentry.captureException(error, stackTrace: stack);
  }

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
    if (_reportedSignatures.length >= maxReportsPerSession) return;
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
    // Sentry is an additional, independent sink: its failure must not
    // affect Crashlytics/app_errors above, and theirs must not skip it.
    // A no-op unless the build carries a DSN (see initSentry).
    try {
      await _sentryWriter(error, stack);
    } catch (_) {
      // Best-effort only, same as above.
    }
  }

  /// How many distinct errors have been reported this session.
  /// Exposed for tests; not used by the app.
  @visibleForTesting
  int get reportedCount => _reportedSignatures.length;
}

