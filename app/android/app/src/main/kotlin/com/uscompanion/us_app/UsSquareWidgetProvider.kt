package com.uscompanion.us_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Widget 3 (Fixed 2x2): "Us — Lama Bersama (Kotak)"
 * Kartu pastel romantis cerah dengan judul "Lama Bersama", angka + satuan "hari",
 * tanggal jadian ("Sejak ..."), 2 foto profil asli, & pil putih kontras tinggi untuk nama pasangan.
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
            val name1 = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_1, "Saya") ?: "Saya")
                .split(" ").firstOrNull()?.takeIf { it.isNotBlank() } ?: "Saya"
            val name2 = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_2, "Pasangan") ?: "Pasangan")
                .split(" ").firstOrNull()?.takeIf { it.isNotBlank() } ?: "Pasangan"
            val isMale1 = prefs.getBoolean(UsCoupleWidgetProvider.KEY_WIDGET_IS_MALE_1, true)
            val rawDays = prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_DAYS, "0 Hari") ?: "0 Hari"
            val daysNumber = rawDays.replace(Regex("[^0-9]"), "").ifEmpty { "0" }
            val sinceText = (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_SINCE, "") ?: "")
                .ifBlank { "Hari bersama kita" }

            val bg = UsWidgetRenderer.renderSquareBackground()
            val avatar1 = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 1,
                initial = name1,
                isMale = isMale1,
                sizePx = 128,
                borderPx = 7f
            )
            val avatar2 = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 2,
                initial = name2,
                isMale = !isMale1,
                sizePx = 128,
                borderPx = 7f
            )

            return RemoteViews(context.packageName, R.layout.us_square_widget).apply {
                setImageViewBitmap(R.id.widget_square_bg, bg)
                setImageViewBitmap(R.id.widget_sq_avatar_1, avatar1)
                setImageViewBitmap(R.id.widget_sq_avatar_2, avatar2)
                setTextViewText(R.id.widget_sq_days, daysNumber)
                setTextViewText(R.id.widget_sq_since, sinceText)
                setTextViewText(R.id.widget_sq_couple_names, "$name1 ♥ $name2")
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
