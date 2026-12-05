package com.kivoo

import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // LAUNCHER ICON THEME (2026-12-05): toggles the LauncherDark /
        // LauncherLight activity aliases so the launcher icon follows the
        // device colour scheme (light icon on dark, dark icon on light).
        // The target alias is enabled first, then the other is disabled,
        // so the launcher never loses the app icon. The toggle itself
        // lives in LauncherIconSwitcher, shared with onConfigurationChanged
        // below (mode changes while the app is alive). There is deliberately
        // NO manifest BroadcastReceiver: ACTION_CONFIGURATION_CHANGED is
        // NOT on Android's implicit-broadcast exemptions list, so a
        // manifest receiver for it never fires on Android 8.0+ — the
        // earlier receiver was removed for exactly that reason. When the
        // app is killed, the Dart startup sync corrects the icon on the
        // next launch instead.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "kivoo/launcher_icon",
        ).setMethodCallHandler { call, result ->
            if (call.method == "setIcon") {
                try {
                    LauncherIconSwitcher.setLauncherIcon(
                        this,
                        call.argument<String>("variant") == "light",
                    )
                    result.success(null)
                } catch (e: Exception) {
                    result.error("ICON_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // BUG 11 (2026-12-05): the native trigger that actually works.
        // The manifest declares uiMode in configChanges, so a Dark-mode
        // toggle delivers this callback instead of recreating the
        // activity — including when the app is only backgrounded (the
        // Dart didChangePlatformBrightness path only runs while the
        // engine is alive in the foreground). Re-apply the alias from
        // the new configuration's night mode.
        try {
            LauncherIconSwitcher.setLauncherIcon(
                this,
                LauncherIconSwitcher.isDarkMode(this),
            )
        } catch (_: Exception) {
            // A failed switch must never crash the activity: the icon
            // just stays as it was until the next launch sync.
        }
    }
}
