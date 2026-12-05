package com.kivoo

import android.content.ComponentName
import android.content.pm.PackageManager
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
        // so the launcher never loses the app icon.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "kivoo/launcher_icon",
        ).setMethodCallHandler { call, result ->
            if (call.method == "setIcon") {
                try {
                    setLauncherIcon(call.argument<String>("variant") == "light")
                    result.success(null)
                } catch (e: Exception) {
                    result.error("ICON_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    private fun setLauncherIcon(light: Boolean) {
        val pm = packageManager
        val dark = ComponentName(this, "$packageName.LauncherDark")
        val lightComponent = ComponentName(this, "$packageName.LauncherLight")
        val enable = if (light) lightComponent else dark
        val disable = if (light) dark else lightComponent
        pm.setComponentEnabledSetting(
            enable,
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        pm.setComponentEnabledSetting(
            disable,
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
    }
}
