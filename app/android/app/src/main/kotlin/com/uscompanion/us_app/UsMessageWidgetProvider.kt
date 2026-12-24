package com.uscompanion.us_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Widget 4 (Fixed 2x2): "Us — Pesan & Mood" bergaya lavender-pink lembut.
 * Saat belum ada pesan/sapaan baru, tampil bersih sebagai status menunggu (tanpa pesan dummy).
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
            val rawMsg = prefs.getString(KEY_WIDGET_MOOD_MESSAGE, null)?.trim()
            val rawSender = prefs.getString(KEY_WIDGET_MOOD_SENDER, null)?.trim()
            val hasMessage = !rawMsg.isNullOrEmpty()

            val bg = UsWidgetRenderer.renderMessageBackground()
            return RemoteViews(context.packageName, R.layout.us_message_widget).apply {
                setImageViewBitmap(R.id.widget_msg_bg, bg)
                if (hasMessage) {
                    setTextViewText(R.id.widget_msg_text, rawMsg)
                    setTextViewText(
                        R.id.widget_msg_sender,
                        if (!rawSender.isNullOrEmpty()) "— $rawSender" else ""
                    )
                } else {
                    setTextViewText(R.id.widget_msg_text, "Belum ada sapaan")
                    setTextViewText(R.id.widget_msg_sender, "Menunggu status singkat...")
                }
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
