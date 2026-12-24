package com.uscompanion.us_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Widget 2 (Fixed 4x2): "Us — Distance" bergaya krem-mint pastel dengan jalur putus-putus,
 * dua pin lokasi, hati tengah, dua foto profil asli, dan angka jarak besar.
 */
class UsLoveDaysWidgetProvider : AppWidgetProvider() {

    companion object {
        fun updateProvider(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val component = ComponentName(context, UsLoveDaysWidgetProvider::class.java)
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
            val name1 = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_1, "Saya") ?: "Saya")
                .split(" ").firstOrNull()?.takeIf { it.isNotBlank() } ?: "Saya"
            val name2 = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_2, "Pasangan") ?: "Pasangan")
                .split(" ").firstOrNull()?.takeIf { it.isNotBlank() } ?: "Pasangan"
            val isMale1 = prefs.getBoolean(UsCoupleWidgetProvider.KEY_WIDGET_IS_MALE_1, true)
            val rawDays = prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_DAYS, "0 Hari") ?: "0 Hari"
            val daysNumber = rawDays.replace(Regex("[^0-9]"), "").ifEmpty { "0" }
            val distance = prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_DISTANCE, "—") ?: "—"

            val bg = UsWidgetRenderer.renderDistanceCardBackground()
            val avatar1 = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 1,
                initial = name1,
                isMale = isMale1,
                sizePx = 160,
                borderPx = 8f,
                darkOutline = true
            )
            val avatar2 = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 2,
                initial = name2,
                isMale = !isMale1,
                sizePx = 160,
                borderPx = 8f,
                darkOutline = true
            )

            return RemoteViews(context.packageName, R.layout.us_love_days_widget).apply {
                setImageViewBitmap(R.id.widget_love_bg, bg)
                setImageViewBitmap(R.id.widget_love_avatar_1, avatar1)
                setImageViewBitmap(R.id.widget_love_avatar_2, avatar2)
                setTextViewText(R.id.widget_love_name_1, name1)
                setTextViewText(R.id.widget_love_name_2, name2)
                setTextViewText(R.id.widget_love_distance_big, if (distance == "—") "Us ♥" else distance)
                setTextViewText(R.id.widget_love_days_number, "♥ $daysNumber hari bersama")
                setOnClickPendingIntent(
                    R.id.us_love_days_root,
                    UsCoupleWidgetProvider.launchPendingIntent(context)
                )
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateProvider(context)
    }
}
