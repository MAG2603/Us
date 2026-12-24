package com.uscompanion.us_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Widget 4 (Fixed 2x2): "Us — Pesan & Mood" bergaya lavender-pink Love8
 * yang menampilkan sapaan "Kangen" / status singkat terbaru pasangan.
 */
class UsMessageWidgetProvider : AppWidgetProvider() {

    companion object {
        const val KEY_WIDGET_MOOD_MESSAGE = "widget_mood_message"
        const val KEY_WIDGET_MOOD_SENDER = "widget_mood_sender"

        fun updateProvider(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val component = ComponentName(context, UsMessageWidgetProvider::class.java)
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
            val msg = prefs.getString(KEY_WIDGET_MOOD_MESSAGE, null)?.takeIf { it.isNotBlank() }
                ?: "Kangen kamu, semangat hari ini ya!"
            val sender = prefs.getString(KEY_WIDGET_MOOD_SENDER, null)?.takeIf { it.isNotBlank() }
                ?: (prefs.getString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_2, "Us") ?: "Us")

            val bg = UsWidgetRenderer.renderMessageBackground()
            return RemoteViews(context.packageName, R.layout.us_message_widget).apply {
                setImageViewBitmap(R.id.widget_msg_bg, bg)
                setTextViewText(R.id.widget_msg_text, msg)
                setTextViewText(R.id.widget_msg_sender, "— $sender")
                setOnClickPendingIntent(
                    R.id.us_message_root,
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
