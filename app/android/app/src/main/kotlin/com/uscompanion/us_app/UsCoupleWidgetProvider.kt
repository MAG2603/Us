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
 * Widget layar utama Android (Home Screen Widget) bergaya Love8:
 * Pita gradien Biru-Ungu-Pink, sepasang maskot avatar (`Affan` & `Desy`),
 * pil lama bersama, jarak utama, dan 3 kartu bento (Lokasi, Baterai, Update).
 */
class UsCoupleWidgetProvider : AppWidgetProvider() {

    companion object {
        const val KEY_WIDGET_COUPLE_NAMES = "widget_couple_names"
        const val KEY_WIDGET_NAME_1 = "widget_name_1"
        const val KEY_WIDGET_NAME_2 = "widget_name_2"
        const val KEY_WIDGET_IS_MALE_1 = "widget_is_male_1"
        const val KEY_WIDGET_DAYS = "widget_days_together"
        const val KEY_WIDGET_PARTNER_PLACE = "widget_partner_place"
        const val KEY_WIDGET_DISTANCE = "widget_distance"
        const val KEY_WIDGET_BATTERY = "widget_battery"
        const val KEY_WIDGET_UPDATED = "widget_updated"
        const val KEY_WIDGET_SUBTITLE = "widget_subtitle"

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
            val fallbackNames = (prefs.getString(KEY_WIDGET_COUPLE_NAMES, "Affan & Desy") ?: "Affan & Desy")
                .split("&")
                .map { it.trim() }
            val name1 = (prefs.getString(KEY_WIDGET_NAME_1, null)?.takeIf { it.isNotBlank() }
                ?: fallbackNames.getOrNull(0)?.takeIf { it.isNotBlank() }
                ?: "Saya")
                .split(" ").firstOrNull() ?: "Saya"
            val name2 = (prefs.getString(KEY_WIDGET_NAME_2, null)?.takeIf { it.isNotBlank() }
                ?: fallbackNames.getOrNull(1)?.takeIf { it.isNotBlank() }
                ?: "Pasangan")
                .split(" ").firstOrNull() ?: "Pasangan"
            val isMale1 = prefs.getBoolean(KEY_WIDGET_IS_MALE_1, true)
            val days = prefs.getString(KEY_WIDGET_DAYS, "0 Hari") ?: "0 Hari"
            val place = prefs.getString(KEY_WIDGET_PARTNER_PLACE, "Menunggu lokasi")
                ?: "Menunggu lokasi"
            val distance = prefs.getString(KEY_WIDGET_DISTANCE, "—") ?: "—"
            val battery = prefs.getString(KEY_WIDGET_BATTERY, "—")?.ifBlank { "—" } ?: "—"
            val updated = prefs.getString(KEY_WIDGET_UPDATED, "Sinkron")?.ifBlank { "Sinkron" } ?: "Sinkron"
            val subtitle = prefs.getString(KEY_WIDGET_SUBTITLE, null)?.takeIf { it.isNotBlank() }
                ?: if (distance == "—") "Ketuk untuk sinkron" else "Jarak kita berdua"

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getActivity(context, 75430, launchIntent, flags)

            return RemoteViews(context.packageName, R.layout.us_couple_widget).apply {
                setImageViewResource(
                    R.id.widget_mascot_left,
                    if (isMale1) R.drawable.ic_mascot_blue else R.drawable.ic_mascot_pink
                )
                setImageViewResource(
                    R.id.widget_mascot_right,
                    if (isMale1) R.drawable.ic_mascot_pink else R.drawable.ic_mascot_blue
                )
                setTextViewText(R.id.widget_name_left, name1)
                setTextViewText(R.id.widget_name_right, name2)
                setTextViewText(
                    R.id.widget_days_together,
                    if (days.startsWith("♥")) days else "♥ $days"
                )
                setTextViewText(R.id.widget_distance, distance)
                setTextViewText(R.id.widget_subtitle, subtitle)
                setTextViewText(R.id.widget_partner_place, place.replace("📍 ", ""))
                setTextViewText(R.id.widget_battery, battery)
                setTextViewText(R.id.widget_updated, updated)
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
