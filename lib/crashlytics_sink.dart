/// Crashlytics sink — web build (stub).
///
/// Crashlytics does NOT support web, so on web this is a deliberate no-op.
/// The web build logs errors to the Firestore `app_errors` collection
/// instead (see `error_reporter.dart`). This file is the default import of
/// the conditional import in `error_reporter.dart`; on native platforms
/// `crashlytics_sink_io.dart` replaces it.
///
/// Never throws.
library;

Future<void> reportToCrashlytics(Object error, StackTrace? stack) async {}
