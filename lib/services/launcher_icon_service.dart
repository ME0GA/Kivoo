import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Switches the Android launcher icon to match the device colour scheme,
/// opposite the background for contrast: light icon on dark, dark icon on
/// light. Implemented with two activity aliases (LauncherDark /
/// LauncherLight in AndroidManifest.xml) toggled through MainActivity's
/// `kivoo/launcher_icon` channel. No-op on web and non-Android platforms,
/// and never throws: a missing channel or a denied switch just leaves the
/// current icon in place.
class LauncherIconService {
  static const MethodChannel _channel =
      MethodChannel('kivoo/launcher_icon');

  static Future<void> syncWithSystemBrightness() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    await _apply(brightness);
  }

  static Future<void> _apply(Brightness brightness) async {
    try {
      await _channel.invokeMethod<String>('setIcon', <String, String>{
        'variant': brightness == Brightness.dark ? 'light' : 'dark',
      });
    } catch (e) {
      // Missing channel (old build, tests) or a denied switch: keep the
      // current launcher icon; the app itself is unaffected. Log it in
      // debug builds so a silent failure can be told apart from a
      // launcher that is just slow to redraw the icon.
      if (kDebugMode) debugPrint('LauncherIconService: icon switch failed: $e');
    }
  }
}
