import 'package:flutter/foundation.dart';

/// Single debug-only sink for errors that are deliberately swallowed.
///
/// A missed bell entry, a failed presence write or a push that never arrives
/// must never break the action that caused it — but silently dropping the
/// error made those failures invisible. Every `catch` that intentionally
/// swallows an error routes through here so it still shows up in debug
/// builds (and stays silent in release).
void kivooLogError(String where, Object error) {
  if (kDebugMode) {
    debugPrint('[Kivoo] $where: $error');
  }
}
