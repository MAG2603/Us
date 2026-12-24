package com.uscompanion.us_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews

/**
 * Widget layar utama Android (Home Screen Widget) untuk menampilkan ringkasan pasangan:
 * nama berdua, lama bersama, jarak, lokasi terakhir pasangan, serta info baterai/waktu update.
 */
class UsCoupleWidgetProvider : AppWidgetProvider() {

    companion object {
        const val KEY_WIDGET_COUPLE_NAMES = "widget_couple_names"
        const val KEY_WIDGET_DAYS = "widget_days_together"
        const val KEY_WIDGET_PARTNER_PLACE = "widget_partner_place"
        const val KEY_WIDGET_DISTANCE = "widget_distance"
        const val KEY_WIDGET_BATTERY = "widget_battery"
        const val KEY_WIDGET_UPDATED = "widget_updated"

        fun updateAll(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val component = ComponentName(context, UsCoupleWidgetProvider::class.java)
                val ids = manager.getAppWidgetIds(component)
                if (ids.isEmpty()) return
                val views = buildViews(context)
                for (id in ids) {
                    manager.updateAppWidget(id, views)
                }
            } catch (_: Exception) {}
        }

        private fun buildViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(
                UsPersistentLocationService.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            val coupleNames = prefs.getString(KEY_WIDGET_COUPLE_NAMES, "Us") ?: "Us"
            val days = prefs.getString(KEY_WIDGET_DAYS, "0 Hari") ?: "0 Hari"
            val place = prefs.getString(KEY_WIDGET_PARTNER_PLACE, "Menunggu pembaruan lokasi")
                ?: "Menunggu pembaruan lokasi"
            val distance = prefs.getString(KEY_WIDGET_DISTANCE, "—") ?: "—"
            val battery = prefs.getString(KEY_WIDGET_BATTERY, "") ?: ""
            val updated = prefs.getString(KEY_WIDGET_UPDATED, "") ?: ""

            val metaParts = mutableListOf<String>()
            if (battery.isNotBlank()) metaParts.add(battery)
            if (updated.isNotBlank()) metaParts.add(updated)
            val metaText = if (metaParts.isEmpty()) "Ketuk untuk membuka" else metaParts.joinToString(" • ")

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getActivity(context, 75430, launchIntent, flags)

            return RemoteViews(context.packageName, R.layout.us_couple_widget).apply {
                setTextViewText(R.id.widget_couple_names, "♥ $coupleNames")
                setTextViewText(R.id.widget_days_together, days)
                setTextViewText(
                    R.id.widget_partner_place,
                    if (place.startsWith("📍")) place else "📍 $place"
                )
                setTextViewText(R.id.widget_distance, distance)
                setTextViewText(R.id.widget_meta, metaText)
                setOnClickPendingIntent(R.id.us_widget_root, pi)
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val views = buildViews(context)
        for (appWidgetId in appWidgetIds) {
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
