package com.uscompanion.us_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Widget 3 (Fixed 2x2): "Us — Foto Berdua" kotak ringkas ala Love8
 * dengan 2 foto profil asli bertumpuk, hari bersama, pil jarak, dan nama tempat.
 */
class UsSquareWidgetProvider : AppWidgetProvider() {

    companion object {
        fun updateProvider(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val component = ComponentName(context, UsSquareWidgetProvider::class.java)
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
            val name1 = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_1, "A") ?: "A")
                .trim().ifEmpty { "A" }
            val name2 = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_2, "D") ?: "D")
                .trim().ifEmpty { "D" }
            val isMale1 = prefs.getBoolean(UsCoupleWidgetProvider.KEY_WIDGET_IS_MALE_1, true)
            val rawDays = prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_DAYS, "0 Hari") ?: "0 Hari"
            val daysNumber = rawDays.replace(Regex("[^0-9]"), "").ifEmpty { "0" }
            val distance = prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_DISTANCE, "—") ?: "—"
            val place = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_PARTNER_PLACE, "Menunggu lokasi")
                ?: "Menunggu lokasi").replace("📍 ", "")

            val bg = UsWidgetRenderer.renderSquareBackground()
            val avatar1 = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 1,
                initial = name1,
                isMale = isMale1
            )
            val avatar2 = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 2,
                initial = name2,
                isMale = !isMale1
            )

            return RemoteViews(context.packageName, R.layout.us_square_widget).apply {
                setImageViewBitmap(R.id.widget_square_bg, bg)
                setImageViewBitmap(R.id.widget_sq_avatar_1, avatar1)
                setImageViewBitmap(R.id.widget_sq_avatar_2, avatar2)
                setTextViewText(R.id.widget_sq_days, "$daysNumber hari")
                setTextViewText(R.id.widget_sq_distance, if (distance == "—") "Us ♥" else distance)
                setTextViewText(R.id.widget_sq_place, place)
                setOnClickPendingIntent(
                    R.id.us_square_root,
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
