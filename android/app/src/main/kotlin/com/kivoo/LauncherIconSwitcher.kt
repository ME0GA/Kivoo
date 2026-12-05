package com.kivoo

import android.content.Context
import android.content.pm.PackageManager
import android.content.ComponentName

// LAUNCHER ICON THEME (2026-12-05, bug 11 fix): the alias toggle shared
// by MainActivity — the MethodChannel (while the app runs) and
// onConfigurationChanged (mode changes while the app is alive, including
// backgrounded). One place, so the two paths can never disagree about
// which alias is on. There is no BroadcastReceiver path: a manifest
// receiver for ACTION_CONFIGURATION_CHANGED never fires on Android 8.0+
// (the action is not on the implicit-broadcast exemptions list), so the
// killed-app case is covered by the Dart startup sync on next launch.
object LauncherIconSwitcher {
    fun setLauncherIcon(context: Context, light: Boolean) {
        val pm = context.packageManager
        val dark = ComponentName(context, "${context.packageName}.LauncherDark")
        val lightComponent = ComponentName(context, "${context.packageName}.LauncherLight")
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

    fun isDarkMode(context: Context): Boolean {
        val mode = context.resources.configuration.uiMode and
            android.content.res.Configuration.UI_MODE_NIGHT_MASK
        return mode == android.content.res.Configuration.UI_MODE_NIGHT_YES
    }
}
