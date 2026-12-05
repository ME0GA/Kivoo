import 'dart:js_interop';

/// Calls the `kivooAppReady` function defined in `web/index.html`, which
/// dispatches the `kivoo-app-ready` event that lifts the splash cover.
/// Only compiled on web (see `web_splash_ready.dart`).
@JS('kivooAppReady')
external void dispatchKivooAppReady();
