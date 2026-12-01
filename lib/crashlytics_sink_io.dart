/// Crashlytics sink — native platforms only (Android/iOS).
///
/// Imported by `error_reporter.dart` via conditional import when
/// `dart.library.io` is available. Never imported on web.
///
/// Never throws: reporting must never crash the app it is reporting on.
library;

import 'package:firebase_crashlytics/firebase_crashlytics.dart';

Future<void> reportToCrashlytics(Object error, StackTrace? stack) async {
  try {
    await FirebaseCrashlytics.instance.recordError(
      error,
      stack,
      fatal: false,
    );
  } catch (_) {
    // Reporting is best-effort. A failure here (e.g. Crashlytics not
    // initialised yet) must not surface as a second error.
  }
}
