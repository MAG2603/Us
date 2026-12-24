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
 * Widget 1 (Fixed 4x2): "Us — Lokasi Pasangan" bergaya peta bersih persis referensi Love8:
 * Ikon rumah/lokasi + nama tempat di kiri atas, pil baterai putih bersih di kiri bawah,
 * dan foto profil asli pasangan di kanan atas halo radar + pil ungu status layar/waktu.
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
        const val KEY_WIDGET_SCREEN_LABEL = "widget_screen_label"
        const val KEY_WIDGET_SCREEN_ON = "widget_screen_on"

        fun updateAll(context: Context) {
            updateProvider(context)
            UsLoveDaysWidgetProvider.updateProvider(context)
            UsSquareWidgetProvider.updateProvider(context)
            UsMessageWidgetProvider.updateProvider(context)
        }

        fun updateProvider(context: Context) {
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

        internal fun launchPendingIntent(context: Context): PendingIntent {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            return PendingIntent.getActivity(context, 75430, launchIntent, flags)
        }

        private fun buildViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(
                UsPersistentLocationService.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            val name2 = (prefs.getString(KEY_WIDGET_NAME_2, "Pasangan") ?: "Pasangan")
                .split(" ").firstOrNull()?.takeIf { it.isNotBlank() } ?: "Pasangan"
            val isMale1 = prefs.getBoolean(KEY_WIDGET_IS_MALE_1, true)
            val rawPlace = (prefs.getString(KEY_WIDGET_PARTNER_PLACE, "Menunggu lokasi") ?: "Menunggu lokasi")
                .replace("📍 ", "")
                .trim()
            val battery = prefs.getString(KEY_WIDGET_BATTERY, "—")?.ifBlank { "—" } ?: "—"
            val updated = prefs.getString(KEY_WIDGET_UPDATED, "Sinkron")?.ifBlank { "Sinkron" } ?: "Sinkron"
            val screenLabel = prefs.getString(KEY_WIDGET_SCREEN_LABEL, "") ?: ""
            val isScreenOn = prefs.getBoolean(KEY_WIDGET_SCREEN_ON, false)

            val lowerPlace = rawPlace.lowercase()
            val isHomeLike = lowerPlace.contains("rumah") ||
                    lowerPlace.contains("kost") ||
                    lowerPlace.contains("kos") ||
                    lowerPlace.contains("home")

            val badgeText = when {
                isScreenOn -> "Buka HP"
                screenLabel.contains("mnt") -> screenLabel.substringAfter("• ").replace(" lalu", "").trim()
                screenLabel.contains("jam") -> screenLabel.substringAfter("• ").replace(" lalu", "").trim()
                updated.isNotBlank() && updated != "Sinkron" -> updated.replace(" lalu", "").trim()
                else -> "Aktif"
            }

            val mapBg = UsWidgetRenderer.renderMapBackground()
            val placeIcon = UsWidgetRenderer.renderPlaceBadgeIcon(isHomeLike = isHomeLike)
            val partnerAvatar = UsWidgetRenderer.loadCircularAvatar(
                context = context,
                slot = 2,
                initial = name2,
                isMale = !isMale1,
                sizePx = 176,
                borderPx = 9f,
                showDot = screenLabel.isNotBlank(),
                dotOnline = isScreenOn
            )

            return RemoteViews(context.packageName, R.layout.us_couple_widget).apply {
                setImageViewBitmap(R.id.widget_bg_image, mapBg)
                setImageViewBitmap(R.id.widget_place_icon, placeIcon)
                setImageViewBitmap(R.id.widget_partner_avatar, partnerAvatar)
                setTextViewText(R.id.widget_partner_place, rawPlace)
                setTextViewText(R.id.widget_status_line, badgeText)
                setTextViewText(R.id.widget_battery_pill, "🔋 $battery")
                setOnClickPendingIntent(R.id.us_widget_root, launchPendingIntent(context))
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
