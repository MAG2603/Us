package com.uscompanion.us_app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        @Volatile
        var isFlutterEngineActive: Boolean = false
    }

    private val CHANNEL_NAME = "com.uscompanion.us_app/custom_notification"
    private val LEGACY_NOTIFICATION_CHANNEL_ID = "us_custom_distance_status_channel"
    private val NOTIFICATION_CHANNEL_ID = "us_custom_distance_status_v2_channel"
    private val NOTIFICATION_ID = 999
    private var pendingApkPathAfterPermission: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        isFlutterEngineActive = true
        UsPersistentLocationService.startOrSyncService(this, forceSync = false)

        createNotificationChannel()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getBatteryInfo" -> {
                        try {
                            val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                            val rawLevel = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                            val rawScale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
                            var level = if (rawLevel >= 0 && rawScale > 0) {
                                ((rawLevel * 100) / rawScale)
                            } else -1

                            if (level !in 0..100) {
                                val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                                val propLevel = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                                if (propLevel in 0..100) {
                                    level = propLevel
                                }
                            }

                            val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                            val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                                    status == BatteryManager.BATTERY_STATUS_FULL

                            result.success(mapOf(
                                "batteryLevel" to if (level in 0..100) level else null,
                                "isCharging" to isCharging
                            ))
                        } catch (e: Exception) {
                            result.error("BATTERY_ERROR", e.message, null)
                        }
                    }
                    "showCustomNotification" -> {
                        val name1 = call.argument<String>("name1") ?: "Affan"
                        val name2 = call.argument<String>("name2") ?: "Desy"
                        val distance = call.argument<String>("distance") ?: "124 km"
                        val daysTogether = call.argument<String>("daysTogether") ?: "467 Hari"
                        val isMale1 = call.argument<Boolean>("isMale1") ?: true
                        val isMale2 = call.argument<Boolean>("isMale2") ?: !isMale1
                        val isOngoing = call.argument<Boolean>("isOngoing") ?: true

                        showCustomDistanceNotification(
                            name1 = name1,
                            name2 = name2,
                            distance = distance,
                            daysTogether = daysTogether,
                            isMale1 = isMale1,
                            isMale2 = isMale2,
                            isOngoing = isOngoing
                        )
                        result.success(true)
                    }
                    "cancelCustomNotification" -> {
                        cancelCustomNotification()
                        result.success(true)
                    }
                    "openStreetView" -> {
                        try {
                            val lat = call.argument<Double>("latitude") ?: 0.0
                            val lng = call.argument<Double>("longitude") ?: 0.0
                            // 1. Coba buka Google Street View native panorama di aplikasi Google Maps
                            val streetViewUri = Uri.parse("google.streetview:cbll=$lat,$lng")
                            val streetViewIntent = Intent(Intent.ACTION_VIEW, streetViewUri).apply {
                                setPackage("com.google.android.apps.maps")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(streetViewIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            // 2. Fallback ke URL Google Maps Web Street View bila app Google Maps belum terpasang
                            try {
                                val lat = call.argument<Double>("latitude") ?: 0.0
                                val lng = call.argument<Double>("longitude") ?: 0.0
                                val webUri = Uri.parse("https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=$lat,$lng")
                                val webIntent = Intent(Intent.ACTION_VIEW, webUri).apply {
                                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                }
                                startActivity(webIntent)
                                result.success(true)
                            } catch (err: Exception) {
                                result.error("STREET_VIEW_ERROR", err.message, null)
                            }
                        }
                    }
                    "openGoogleMaps" -> {
                        try {
                            val lat = call.argument<Double>("latitude") ?: 0.0
                            val lng = call.argument<Double>("longitude") ?: 0.0
                            val label = call.argument<String>("label") ?: "Lokasi"
                            val uri = Uri.parse("geo:$lat,$lng?q=$lat,$lng($label)")
                            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("MAPS_ERROR", e.message, null)
                        }
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                val isIgnoring = powerManager?.isIgnoringBatteryOptimizations(packageName) ?: false
                                result.success(isIgnoring)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.success(true)
                        }
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                val isIgnoring = powerManager?.isIgnoringBatteryOptimizations(packageName) ?: false
                                if (!isIgnoring) {
                                    // Gunakan pop-up dialog 1-ketukan langsung (tanpa membuka daftar pengaturan manual)
                                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                        data = Uri.parse("package:$packageName")
                                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                    }
                                    startActivity(intent)
                                }
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            // Jangan paksa buka halaman Settings manual bila perangkat tidak mendukung dialog langsung
                            result.success(false)
                        }
                    }
                    "syncNativeLocationConfig" -> {
                        try {
                            val uid = call.argument<String>("uid") ?: ""
                            val coupleId = call.argument<String>("coupleId") ?: ""
                            val sharingEnabled = call.argument<Boolean>("sharingEnabled") ?: true
                            val history24hEnabled = call.argument<Boolean>("history24hEnabled") ?: true
                            val shareScreenStatus = call.argument<Boolean>("shareScreenStatus") ?: true
                            val placesJson = call.argument<String>("placesJson")

                            val prefs = getSharedPreferences(
                                UsPersistentLocationService.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            val editor = prefs.edit()
                                .putString(UsPersistentLocationService.KEY_UID, uid)
                                .putString(UsPersistentLocationService.KEY_COUPLE_ID, coupleId)
                                .putBoolean(UsPersistentLocationService.KEY_SHARING_ENABLED, sharingEnabled)
                                .putBoolean(UsPersistentLocationService.KEY_HISTORY_24H_ENABLED, history24hEnabled)
                                .putBoolean(UsPersistentLocationService.KEY_SHARE_SCREEN_STATUS, shareScreenStatus)
                            if (placesJson != null) {
                                editor.putString(UsPersistentLocationService.KEY_PLACES_JSON, placesJson)
                            }
                            editor.apply()

                            if (sharingEnabled && uid.isNotBlank()) {
                                UsPersistentLocationService.startOrSyncService(this, forceSync = false)
                            } else {
                                UsPersistentLocationService.stopPersistentService(this)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SYNC_NATIVE_LOC_ERROR", e.message, null)
                        }
                    }
                    "getTrackingHealthStatus" -> {
                        try {
                            val hasLoc = UsPersistentLocationService.hasLocationPermission(this)
                            val hasBg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                ContextCompat.checkSelfPermission(
                                    this,
                                    Manifest.permission.ACCESS_BACKGROUND_LOCATION
                                ) == PackageManager.PERMISSION_GRANTED
                            } else {
                                hasLoc
                            }
                            val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                pm?.isIgnoringBatteryOptimizations(packageName) ?: false
                            } else {
                                true
                            }
                            val hasNotif = NotificationManagerCompat.from(this).areNotificationsEnabled()
                            val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                            val gpsEnabled = try {
                                (lm?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true) ||
                                        (lm?.isProviderEnabled(LocationManager.NETWORK_PROVIDER) == true)
                            } catch (_: Exception) {
                                false
                            }
                            val prefs = getSharedPreferences(
                                UsPersistentLocationService.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            val lastFixMs = prefs.getLong(
                                UsPersistentLocationService.KEY_LAST_REAL_FIX_MS,
                                0L
                            )
                            result.success(mapOf(
                                "hasLocationPermission" to hasLoc,
                                "hasBackgroundLocationPermission" to hasBg,
                                "isBatteryOptimizationIgnored" to ignoringBattery,
                                "hasNotificationPermission" to hasNotif,
                                "isGpsEnabled" to gpsEnabled,
                                "lastRealFixMs" to lastFixMs
                            ))
                        } catch (e: Exception) {
                            result.error("HEALTH_ERROR", e.message, null)
                        }
                    }
                    "updateCoupleWidget" -> {
                        try {
                            UsWidgetRenderer.saveAvatarIfChanged(this, 1, call.argument<String>("avatar1"))
                            UsWidgetRenderer.saveAvatarIfChanged(this, 2, call.argument<String>("avatar2"))
                            val prefs = getSharedPreferences(
                                UsPersistentLocationService.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            prefs.edit()
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_COUPLE_NAMES, call.argument<String>("coupleNames") ?: "Us")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_1, call.argument<String>("name1") ?: "")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_NAME_2, call.argument<String>("name2") ?: "")
                                .putBoolean(UsCoupleWidgetProvider.KEY_WIDGET_IS_MALE_1, call.argument<Boolean>("isMale1") ?: true)
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_DAYS, call.argument<String>("daysTogether") ?: "0 Hari")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_SINCE, call.argument<String>("sinceText") ?: "")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_PARTNER_PLACE, call.argument<String>("partnerPlace") ?: "Menunggu lokasi")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_DISTANCE, call.argument<String>("distanceText") ?: "—")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_BATTERY, call.argument<String>("batteryText") ?: "—")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_UPDATED, call.argument<String>("updatedText") ?: "Sinkron")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_SUBTITLE, call.argument<String>("subtitleText") ?: "")
                                .putString(UsCoupleWidgetProvider.KEY_WIDGET_SCREEN_LABEL, call.argument<String>("screenLabel") ?: "")
                                .putBoolean(UsCoupleWidgetProvider.KEY_WIDGET_SCREEN_ON, call.argument<Boolean>("isScreenOn") ?: false)
                                .putString(UsMessageWidgetProvider.KEY_WIDGET_MOOD_MESSAGE, call.argument<String>("moodMessage") ?: "")
                                .putString(UsMessageWidgetProvider.KEY_WIDGET_MOOD_SENDER, call.argument<String>("moodSender") ?: "")
                                .apply()
                            UsCoupleWidgetProvider.updateAll(this)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("WIDGET_ERROR", e.message, null)
                        }
                    }
                    "stopNativeLocationService" -> {
                        try {
                            val prefs = getSharedPreferences(
                                UsPersistentLocationService.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            prefs.edit()
                                .putBoolean(UsPersistentLocationService.KEY_SHARING_ENABLED, false)
                                .apply()
                            UsPersistentLocationService.stopPersistentService(this)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("STOP_NATIVE_LOC_ERROR", e.message, null)
                        }
                    }
                    "canInstallApkPackages" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                result.success(packageManager.canRequestPackageInstalls())
                            } else {
                                result.success(true)
                            }
                        } catch (_: Exception) {
                            result.success(true)
                        }
                    }
                    "getOtaApkSavePath" -> {
                        try {
                            val otaFile = File(cacheDir, "Us-App-Update.apk")
                            result.success(otaFile.absolutePath)
                        } catch (e: Exception) {
                            result.error("OTA_PATH_ERROR", e.message, null)
                        }
                    }
                    "installApkFile" -> {
                        try {
                            val rawPath = call.argument<String>("filePath")
                            val filePath = if (rawPath.isNullOrBlank()) {
                                File(cacheDir, "Us-App-Update.apk").absolutePath
                            } else {
                                rawPath
                            }
                            val apkFile = File(filePath)
                            if (!apkFile.exists()) {
                                result.error("APK_NOT_FOUND", "File pembaruan APK tidak ditemukan di $filePath", null)
                                return@setMethodCallHandler
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                                pendingApkPathAfterPermission = apkFile.absolutePath
                                val permIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                    data = Uri.parse("package:$packageName")
                                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                }
                                startActivity(permIntent)
                                result.success("NEED_PERMISSION")
                                return@setMethodCallHandler
                            }
                            pendingApkPathAfterPermission = null
                            launchApkPackageInstaller(apkFile)
                            result.success("STARTED")
                        } catch (e: Exception) {
                            result.error("INSTALL_APK_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager: NotificationManager =
                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            // Hapus kanal lama berprioritas rendah agar notifikasi tidak lagi masuk ke "Senyap"
            try {
                notificationManager.deleteNotificationChannel(LEGACY_NOTIFICATION_CHANNEL_ID)
            } catch (_: Exception) {}

            val name = "Status Jarak Pasangan (Aktif)"
            val descriptionText = "Selalu menampilkan jarak dan hari bersama pasangan di bagian atas bilah notifikasi (tanpa bunyi berulang)"
            // IMPORTANCE_DEFAULT menempatkan notifikasi di bagian atas aktif (bukan mode Senyap),
            // dengan sound=null agar pembaruan jarak tidak berisik setiap beberapa menit.
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                name,
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = descriptionText
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
            }
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun showCustomDistanceNotification(
        name1: String,
        name2: String,
        distance: String,
        daysTogether: String,
        isMale1: Boolean,
        isMale2: Boolean,
        isOngoing: Boolean
    ) {
        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        // RemoteViews layout khusus sesuai permintaan presisi pengguna
        val remoteViews = RemoteViews(packageName, R.layout.notification_custom_distance)

        // Bersihkan nama agar muat rapi di bawah avatar (ambil kata pertama jika terlalu panjang)
        val firstName1 = name1.trim().split(" ").firstOrNull()?.takeIf { it.isNotEmpty() } ?: name1
        val firstName2 = name2.trim().split(" ").firstOrNull()?.takeIf { it.isNotEmpty() } ?: name2

        // Set Sisi Kiri: Maskot 1 (Biru jika Pria, Pink jika Wanita) & Nama 1
        remoteViews.setImageViewResource(
            R.id.iv_maskot_left,
            if (isMale1) R.drawable.ic_mascot_blue else R.drawable.ic_mascot_pink
        )
        remoteViews.setTextViewText(R.id.tv_name_left, firstName1)

        // Set Sisi Tengah: Baris 1 "Jarak kita: 124 km", Baris 2 "Kita bersama-sama 467 Hari"
        val distanceText = if (distance.startsWith("Jarak kita:")) distance else "Jarak kita: $distance"
        remoteViews.setTextViewText(R.id.tv_distance_title, distanceText)

        val daysText = if (daysTogether.startsWith("Kita bersama-sama")) daysTogether else "Kita bersama-sama $daysTogether"
        remoteViews.setTextViewText(R.id.tv_days_together, daysText)

        // Set Sisi Kanan: Maskot 2 (Pink jika wanita, Biru jika pria) & Nama 2
        remoteViews.setImageViewResource(
            R.id.iv_maskot_right,
            if (isMale2) R.drawable.ic_mascot_blue else R.drawable.ic_mascot_pink
        )
        remoteViews.setTextViewText(R.id.tv_name_right, firstName2)

        // Intent saat notifikasi diketuk: Buka aplikasi
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val builder = NotificationCompat.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(remoteViews)
            .setCustomBigContentView(remoteViews)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setShowWhen(false)

        if (!isOngoing) {
            // Tetap jaga notifikasi jarak selalu tersemat di atas sesuai preferensi pengguna
            builder.setOngoing(true)
        }

        notificationManager.notify(NOTIFICATION_ID, builder.build())
    }

    private fun launchApkPackageInstaller(apkFile: File) {
        val targetFile = if (apkFile.parentFile?.canonicalPath == cacheDir.canonicalPath) {
            apkFile
        } else {
            val copied = File(cacheDir, "Us-App-Update.apk")
            apkFile.copyTo(copied, overwrite = true)
            copied
        }
        val apkUri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            targetFile
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION
        }
        startActivity(installIntent)
    }

    override fun onResume() {
        super.onResume()
        // Jika pengguna baru saja mengizinkan "Instal aplikasi tidak dikenal" dan kembali ke aplikasi,
        // langsung jalankan pemasang APK secara otomatis tanpa perlu mengetuk tombol lagi!
        val pendingPath = pendingApkPathAfterPermission
        if (pendingPath != null) {
            val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                packageManager.canRequestPackageInstalls()
            } else {
                true
            }
            if (canInstall) {
                pendingApkPathAfterPermission = null
                val file = File(pendingPath)
                if (file.exists()) {
                    try {
                        launchApkPackageInstaller(file)
                    } catch (_: Exception) {}
                }
            }
        }
    }

    private fun cancelCustomNotification() {
        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.cancel(NOTIFICATION_ID)
    }

    override fun onDestroy() {
        isFlutterEngineActive = false
        // Pastikan layanan lokasi mandiri 24/7 tetap hidup walaupun MainActivity dihancurkan OS
        UsPersistentLocationService.startOrSyncService(applicationContext, forceSync = true)
        super.onDestroy()
    }
}
