package com.uscompanion.us_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * BroadcastReceiver yang menjaga UsPersistentLocationService tetap hidup:
 * 1. Saat HP di-restart (BOOT_COMPLETED)
 * 2. Saat aplikasi diperbarui (MY_PACKAGE_REPLACED)
 * 3. Setiap 8 menit melalui AlarmManager Doze-proof (ACTION_LOCATION_WATCHDOG) atau saat app di-swipe
 */
class UsLocationWatchdogReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        Log.d("UsLocWatchdog", "Menerima sinyal watchdog/boot: $action")
        if (UsPersistentLocationService.isConfiguredAndEnabled(context) &&
            UsPersistentLocationService.hasLocationPermission(context)
        ) {
            UsPersistentLocationService.startOrSyncService(
                context = context,
                forceSync = action == UsPersistentLocationService.ACTION_LOCATION_WATCHDOG
            )
        }
    }
}
