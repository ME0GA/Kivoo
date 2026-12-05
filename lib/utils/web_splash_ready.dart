// Lifts the web splash cover once the app is actually ready (BUG 13
// follow-up, 2026-12-05). The real implementation lives in
// `web_splash_ready_web.dart` and is only compiled on web; every other
// platform gets the no-op stub, so `main.dart` can call
// [dispatchKivooAppReady] unconditionally without importing
// `dart:js_interop` (which is not available on the VM / mobile).
export 'web_splash_ready_stub.dart'
    if (dart.library.js_interop) 'web_splash_ready_web.dart';
