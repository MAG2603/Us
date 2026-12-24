package com.uscompanion.us_app

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.firebase.Timestamp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.firestore.SetOptions
import org.json.JSONArray
import java.util.Date
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Native Android Foreground Service yang berjalan secara independen dari MainActivity / FlutterEngine.
 * Menjamin pelacakan lokasi, detak baterai/jaringan (heartbeat), dan respons ping pasangan tetap hidup
 * 24/7 meskipun aplikasi ditutup dari Recent Apps, tidak dibuka semalaman, atau HP masuk mode Doze.
 */
class UsPersistentLocationService : Service() {

    companion object {
        private const val TAG = "UsPersistentLocSvc"
        const val PREFS_NAME = "us_native_location_prefs"
        const val KEY_UID = "uid"
        const val KEY_COUPLE_ID = "couple_id"
        const val KEY_SHARING_ENABLED = "sharing_enabled"
        const val KEY_HISTORY_24H_ENABLED = "history_24h_enabled"
        const val KEY_SHARE_SCREEN_STATUS = "share_screen_status"
        const val KEY_LAST_SCREEN_STATE = "last_screen_state"
        const val KEY_LAST_SCREEN_PUSH_MS = "last_screen_push_ms"
        const val KEY_PLACES_JSON = "places_json"
        const val KEY_LAST_LAT = "last_lat"
        const val KEY_LAST_LNG = "last_lng"
        const val KEY_LAST_ACC = "last_acc"
        const val KEY_LAST_PLACE = "last_place"
        const val KEY_LAST_BATTERY = "last_battery"
        const val KEY_LAST_CHARGING = "last_charging"
        const val KEY_LAST_NETWORK = "last_network"
        const val KEY_LAST_WIFI = "last_wifi"
        const val KEY_LAST_PUBLISHED_MS = "last_published_ms"
        const val KEY_LAST_PING_MS = "last_ping_ms"

        const val ACTION_START_OR_UPDATE = "com.uscompanion.us_app.ACTION_START_OR_UPDATE"
        const val ACTION_FORCE_SYNC = "com.uscompanion.us_app.ACTION_FORCE_SYNC"
        const val ACTION_STOP_SERVICE = "com.uscompanion.us_app.ACTION_STOP_SERVICE"
        const val ACTION_LOCATION_WATCHDOG = "com.uscompanion.us_app.ACTION_LOCATION_WATCHDOG"

        private const val CHANNEL_ID = "us_persistent_location_channel"
        private const val NOTIFICATION_ID = 75416
        private const val WATCHDOG_INTERVAL_MS = 3 * 60 * 1000L // 3 menit (Doze-proof alarm otonom)
        private const val HEARTBEAT_INTERVAL_MS = 2 * 60 * 1000L // 2 menit (detak otonom real-time)
        const val KEY_ACTIVE_STAY_ID = "active_stay_id"
        const val KEY_ACTIVE_STAY_LAT = "active_stay_lat"
        const val KEY_ACTIVE_STAY_LNG = "active_stay_lng"
        const val KEY_ACTIVE_STAY_PLACE = "active_stay_place"
        const val KEY_ACTIVE_STAY_ARRIVED_MS = "active_stay_arrived_ms"
        const val KEY_ACTIVE_STAY_UPDATED_MS = "active_stay_updated_ms"
        const val KEY_OFFLINE_STAY_QUEUE_JSON = "offline_stay_queue_json"
        const val KEY_LAST_REAL_FIX_LAT_BITS = "last_real_fix_lat_bits"
        const val KEY_LAST_REAL_FIX_LNG_BITS = "last_real_fix_lng_bits"
        const val KEY_LAST_REAL_FIX_MS = "last_real_fix_ms"
        const val KEY_LAST_LAT_BITS = "last_lat_bits"
        const val KEY_LAST_LNG_BITS = "last_lng_bits"
        const val KEY_ACTIVE_STAY_LAT_BITS = "active_stay_lat_bits"
        const val KEY_ACTIVE_STAY_LNG_BITS = "active_stay_lng_bits"
        const val KEY_MOTION_STATE = "motion_state"
        const val KEY_MOVING_STREAK = "moving_streak"
        const val KEY_STATIONARY_STREAK = "stationary_streak"
        private const val FUSED_REREGISTER_STALE_MS = 6 * 60 * 1000L
        private const val WAKE_LOCK_BURST_MS = 25_000L
        private const val WIFI_LOCK_BURST_MS = 12_000L

        private fun putDoublePref(editor: android.content.SharedPreferences.Editor, bitsKey: String, legacyFloatKey: String, value: Double) {
            editor.putLong(bitsKey, value.toRawBits())
            editor.putFloat(legacyFloatKey, value.toFloat())
        }

        private fun getDoublePref(prefs: android.content.SharedPreferences, bitsKey: String, legacyFloatKey: String): Double? {
            if (prefs.contains(bitsKey)) {
                return Double.fromBits(prefs.getLong(bitsKey, 0L))
            }
            if (prefs.contains(legacyFloatKey)) {
                return prefs.getFloat(legacyFloatKey, 0f).toDouble()
            }
            return null
        }

        fun hasLocationPermission(context: Context): Boolean {
            val fine = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
            val coarse = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_COARSE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
            return fine || coarse
        }

        fun isConfiguredAndEnabled(context: Context): Boolean {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val uid = prefs.getString(KEY_UID, null)
            val enabled = prefs.getBoolean(KEY_SHARING_ENABLED, false)
            return !uid.isNullOrBlank() && enabled
        }

        fun startOrSyncService(context: Context, forceSync: Boolean = false) {
            if (!isConfiguredAndEnabled(context) || !hasLocationPermission(context)) {
                return
            }
            try {
                val intent = Intent(context, UsPersistentLocationService::class.java).apply {
                    action = if (forceSync) ACTION_FORCE_SYNC else ACTION_START_OR_UPDATE
                }
                ContextCompat.startForegroundService(context, intent)
                scheduleWatchdogAlarm(context, WATCHDOG_INTERVAL_MS)
            } catch (e: Exception) {
                Log.w(TAG, "Gagal menjalankan startForegroundService: ${e.message}")
                scheduleWatchdogAlarm(context, 60_000L)
            }
        }

        fun stopPersistentService(context: Context) {
            cancelWatchdogAlarm(context)
            try {
                context.stopService(Intent(context, UsPersistentLocationService::class.java))
            } catch (_: Exception) {}
        }

        fun scheduleWatchdogAlarm(context: Context, delayMs: Long = WATCHDOG_INTERVAL_MS) {
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val intent = Intent(context, UsLocationWatchdogReceiver::class.java).apply {
                    action = ACTION_LOCATION_WATCHDOG
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val pendingIntent = PendingIntent.getBroadcast(context, 75417, intent, flags)
                val triggerAt = SystemClock.elapsedRealtime() + delayMs

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pendingIntent
                        )
                    } catch (_: SecurityException) {
                        alarmManager.setAndAllowWhileIdle(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pendingIntent
                        )
                    }
                } else {
                    alarmManager.setExact(
                        AlarmManager.ELAPSED_REALTIME_WAKEUP,
                        triggerAt,
                        pendingIntent
                    )
                }
            } catch (e: Exception) {
                Log.w(TAG, "Gagal menjadwalkan watchdog alarm: ${e.message}")
            }
        }

        fun cancelWatchdogAlarm(context: Context) {
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val intent = Intent(context, UsLocationWatchdogReceiver::class.java).apply {
                    action = ACTION_LOCATION_WATCHDOG
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val pendingIntent = PendingIntent.getBroadcast(context, 75417, intent, flags)
                alarmManager.cancel(pendingIntent)
            } catch (_: Exception) {}
        }
    }

    private lateinit var fusedClient: FusedLocationProviderClient
    private val mainHandler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var isLocationCallbackRegistered = false
    private var isHighPrecisionGear = false
    private var lastMovementOrPingMs = 0L
    private var pingListener: ListenerRegistration? = null
    private var watchedPingUid: String? = null
    private var isNetworkCallbackRegistered = false
    private var isScreenReceiverRegistered = false

    private val screenStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            when (action) {
                Intent.ACTION_USER_PRESENT -> publishScreenState(isUnlocked = true)
                Intent.ACTION_SCREEN_ON -> {
                    val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    if (km?.isKeyguardLocked == false) {
                        publishScreenState(isUnlocked = true)
                    }
                }
                Intent.ACTION_SCREEN_OFF -> publishScreenState(isUnlocked = false)
            }
        }
    }

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            super.onAvailable(network)
            // Detik pertama sinyal internet kembali (setelah blank spot / kuota habis / Wi-Fi nyambung):
            // langsung tembakkan seluruh rekaman kotak hitam offline & posisi GPS terbaru!
            mainHandler.post {
                if (isConfiguredAndEnabled(this@UsPersistentLocationService)) {
                    Log.i(TAG, "Koneksi internet kembali aktif! Menyinkronkan kotak hitam offline & lokasi terbaru...")
                    acquireLocks()
                    ensurePingListener()
                    ensureFusedLocationUpdates(forceReRegister = isRealFixStale())
                    flushOfflineStayHistoryQueue()
                    syncCurrentLocationAndTelemetry(forcePublish = true)
                }
            }
        }
    }

    private val locationCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            val loc = result.lastLocation ?: return
            handleNewLocation(loc, forcePublish = false)
        }
    }

    private val periodicHeartbeatRunnable = object : Runnable {
        override fun run() {
            if (!isConfiguredAndEnabled(this@UsPersistentLocationService)) {
                stopSelf()
                return
            }
            scheduleWatchdogAlarm(this@UsPersistentLocationService, WATCHDOG_INTERVAL_MS)
            // Pulihkan otomatis listener ping & callback GPS bila sempat terputus saat Doze panjang
            ensurePingListener()
            ensureFusedLocationUpdates(forceReRegister = isRealFixStale())
            syncCurrentLocationAndTelemetry(forcePublish = false)
            mainHandler.postDelayed(this, HEARTBEAT_INTERVAL_MS)
        }
    }

    private fun isRealFixStale(): Boolean {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val lastRealMs = prefs.getLong(KEY_LAST_REAL_FIX_MS, 0L)
        return lastRealMs <= 0L || (System.currentTimeMillis() - lastRealMs) >= FUSED_REREGISTER_STALE_MS
    }

    override fun onCreate() {
        super.onCreate()
        fusedClient = LocationServices.getFusedLocationProviderClient(this)
        createChannelIfNeeded()
        promoteToForeground()
        acquireLocks()
        registerNetworkReconnectSensor()
        registerScreenStateReceiver()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_SERVICE || !isConfiguredAndEnabled(this) || !hasLocationPermission(this)) {
            releaseLocks()
            stopSelf()
            return START_NOT_STICKY
        }

        promoteToForeground()
        acquireLocks()
        registerNetworkReconnectSensor()
        registerScreenStateReceiver()
        ensureFusedLocationUpdates()
        ensurePingListener()
        scheduleWatchdogAlarm(this, WATCHDOG_INTERVAL_MS)

        mainHandler.removeCallbacks(periodicHeartbeatRunnable)
        mainHandler.postDelayed(periodicHeartbeatRunnable, HEARTBEAT_INTERVAL_MS)

        val force = intent?.action == ACTION_FORCE_SYNC
        flushOfflineStayHistoryQueue()
        syncCurrentLocationAndTelemetry(forcePublish = force)
        // Sinkronkan status layar saat ini sekali ketika layanan aktif
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val isUnlocked = (pm?.isInteractive == true) && (km?.isKeyguardLocked == false)
        publishScreenState(isUnlocked = isUnlocked, force = false)

        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        // Bila aplikasi di-swipe dari Recent Apps, jadwalkan penghidupan ulang otomatis dalam 3 detik
        if (isConfiguredAndEnabled(this) && hasLocationPermission(this)) {
            scheduleWatchdogAlarm(this, 3_000L)
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(periodicHeartbeatRunnable)
        unregisterNetworkReconnectSensor()
        unregisterScreenStateReceiver()
        stopFusedLocationUpdates()
        pingListener?.remove()
        pingListener = null
        watchedPingUid = null
        releaseLocks()
        // Jika masih aktif berbagi lokasi, pastikan alarm watchdog tetap berdetak untuk membangunkan kembali
        if (isConfiguredAndEnabled(this) && hasLocationPermission(this)) {
            scheduleWatchdogAlarm(this, 15_000L)
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createChannelIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Us — Pelacakan Lokasi Aktif",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Menjaga sinkronisasi lokasi pasangan tetap aktif di latar belakang & semalaman"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildForegroundNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Us — Berbagi Lokasi Aktif")
            .setContentText("Lokasi Anda tetap tersinkronisasi secara real-time dengan pasangan.")
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun promoteToForeground() {
        try {
            val notification = buildForegroundNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            Log.w(TAG, "promoteToForeground gagal: ${e.message}")
        }
    }

    @SuppressLint("WakelockTimeout")
    private fun acquireLocks(durationMs: Long = WAKE_LOCK_BURST_MS) {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "UsApp:PersistentLocationWakeLock")?.apply {
                    setReferenceCounted(false)
                }
            }
            // Gunakan timed WakeLock agar tidak di-kill agresif oleh OEM (MIUI/ColorOS/Funtouch/OneUI)
            wakeLock?.acquire(durationMs.coerceIn(5_000L, 60_000L))
        } catch (_: Exception) {}
    }

    private fun acquireWifiLockBriefly() {
        try {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                val lockType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm?.createWifiLock(lockType, "UsApp:PersistentWifiLock")?.apply {
                    setReferenceCounted(false)
                }
            }
            if (wifiLock?.isHeld == false) {
                wifiLock?.acquire()
                mainHandler.removeCallbacks(releaseWifiLockRunnable)
                mainHandler.postDelayed(releaseWifiLockRunnable, WIFI_LOCK_BURST_MS)
            }
        } catch (_: Exception) {}
    }

    private val releaseWifiLockRunnable = Runnable {
        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (_: Exception) {}
    }

    private fun releaseLocks() {
        mainHandler.removeCallbacks(releaseWifiLockRunnable)
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {}
        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (_: Exception) {}
    }

    @SuppressLint("MissingPermission")
    private fun ensureFusedLocationUpdates(
        @Suppress("UNUSED_PARAMETER") wantHighPrecision: Boolean = true,
        forceReRegister: Boolean = false
    ) {
        if (!hasLocationPermission(this)) return
        if (isLocationCallbackRegistered && !forceReRegister) return
        if (forceReRegister && isLocationCallbackRegistered) {
            stopFusedLocationUpdates()
        }
        try {
            // minUpdateDistanceMeters = 6f + setMaxUpdateDelayMillis(20_000L):
            // menjaga Play Services tetap mengirimkan update segar saat bergerak maupun bangun dari Doze.
            val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 10_000L)
                .setMinUpdateIntervalMillis(5_000L)
                .setMinUpdateDistanceMeters(6f)
                .setMaxUpdateDelayMillis(20_000L)
                .setWaitForAccurateLocation(false)
                .build()
            fusedClient.requestLocationUpdates(request, locationCallback, Looper.getMainLooper())
            isLocationCallbackRegistered = true
            isHighPrecisionGear = true
            if (forceReRegister) {
                Log.i(TAG, "Callback FusedLocation didaftarkan ulang setelah lama idle.")
            }
        } catch (e: Exception) {
            Log.w(TAG, "Gagal mendaftarkan requestLocationUpdates: ${e.message}")
        }
    }

    private fun stopFusedLocationUpdates() {
        if (!isLocationCallbackRegistered) return
        try {
            fusedClient.removeLocationUpdates(locationCallback)
        } catch (_: Exception) {}
        isLocationCallbackRegistered = false
    }

    private fun ensurePingListener() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val uid = prefs.getString(KEY_UID, null) ?: return
        val authUid = try {
            FirebaseAuth.getInstance().currentUser?.uid
        } catch (_: Exception) {
            null
        }
        if (authUid == null || authUid != uid) return
        if (pingListener != null && watchedPingUid == uid) return

        pingListener?.remove()
        watchedPingUid = uid

        try {
            pingListener = FirebaseFirestore.getInstance()
                .collection("users")
                .document(uid)
                .collection("location")
                .document("ping")
                .addSnapshotListener { snap, err ->
                    if (err != null || snap == null || !snap.exists()) return@addSnapshotListener
                    val requestedBy = snap.getString("requestedBy") ?: return@addSnapshotListener
                    if (requestedBy == uid) return@addSnapshotListener
                    val reqTimestamp = snap.getTimestamp("requestedAt")?.toDate()?.time ?: System.currentTimeMillis()
                    val lastHandled = prefs.getLong(KEY_LAST_PING_MS, 0L)
                    val ageMs = kotlin.math.abs(System.currentTimeMillis() - reqTimestamp)
                    // Respons setiap ping baru dalam 30 menit terakhir
                    if (reqTimestamp > lastHandled && ageMs <= 30 * 60 * 1000L) {
                        prefs.edit().putLong(KEY_LAST_PING_MS, reqTimestamp).apply()
                        Log.i(TAG, "Ping lokasi diterima dari pasangan ($requestedBy), menyinkronkan GPS High-Accuracy sekarang...")
                        lastMovementOrPingMs = System.currentTimeMillis()
                        acquireLocks()
                        ensureFusedLocationUpdates(wantHighPrecision = true)
                        syncCurrentLocationAndTelemetry(forcePublish = true)
                    }
                }
        } catch (e: Exception) {
            Log.w(TAG, "Gagal memasang listener ping native: ${e.message}")
        }
    }

    @SuppressLint("MissingPermission")
    private fun syncCurrentLocationAndTelemetry(forcePublish: Boolean) {
        if (!hasLocationPermission(this) || !isConfiguredAndEnabled(this)) return
        acquireLocks(WAKE_LOCK_BURST_MS)

        try {
            val highCts = CancellationTokenSource()
            // Beri waktu 12 detik agar cold-start GPS setelah Doze sempat mengunci satelit
            mainHandler.postDelayed({ highCts.cancel() }, 12_000L)

            fusedClient.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, highCts.token)
                .addOnSuccessListener { loc ->
                    if (loc != null) {
                        handleNewLocation(loc, forcePublish = forcePublish, isSyntheticCache = false)
                    } else {
                        tryBalancedLocationFallback(forcePublish)
                    }
                }
                .addOnFailureListener {
                    tryBalancedLocationFallback(forcePublish)
                }
        } catch (_: Exception) {
            tryBalancedLocationFallback(forcePublish)
        }
    }

    @SuppressLint("MissingPermission")
    private fun tryBalancedLocationFallback(forcePublish: Boolean) {
        if (!hasLocationPermission(this)) return
        try {
            val balCts = CancellationTokenSource()
            // Fallback cepat Wi-Fi/Cell tower (andal di dalam gedung/kamar tertutup)
            mainHandler.postDelayed({ balCts.cancel() }, 5_000L)
            fusedClient.getCurrentLocation(Priority.PRIORITY_BALANCED_POWER_ACCURACY, balCts.token)
                .addOnSuccessListener { loc ->
                    if (loc != null) {
                        handleNewLocation(loc, forcePublish = forcePublish, isSyntheticCache = false)
                    } else {
                        fallbackToLastKnownLocation(forcePublish)
                    }
                }
                .addOnFailureListener {
                    fallbackToLastKnownLocation(forcePublish)
                }
        } catch (_: Exception) {
            fallbackToLastKnownLocation(forcePublish)
        }
    }

    @SuppressLint("MissingPermission")
    private fun fallbackToLastKnownLocation(forcePublish: Boolean) {
        if (!hasLocationPermission(this)) return
        try {
            fusedClient.lastLocation
                .addOnSuccessListener { loc ->
                    if (loc != null) {
                        handleNewLocation(loc, forcePublish = forcePublish, isSyntheticCache = false)
                    } else {
                        publishFromLocationManagerOrCache(forcePublish)
                    }
                }
                .addOnFailureListener {
                    publishFromLocationManagerOrCache(forcePublish)
                }
        } catch (_: Exception) {
            publishFromLocationManagerOrCache(forcePublish)
        }
    }

    @SuppressLint("MissingPermission")
    private fun publishFromLocationManagerOrCache(forcePublish: Boolean) {
        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            val gpsLoc = try { lm?.getLastKnownLocation(LocationManager.GPS_PROVIDER) } catch (_: Exception) { null }
            val netLoc = try { lm?.getLastKnownLocation(LocationManager.NETWORK_PROVIDER) } catch (_: Exception) { null }
            val bestLoc = when {
                gpsLoc != null && netLoc != null -> if (gpsLoc.time >= netLoc.time) gpsLoc else netLoc
                gpsLoc != null -> gpsLoc
                else -> netLoc
            }
            if (bestLoc != null) {
                val isVeryOld = (System.currentTimeMillis() - bestLoc.time) > 10 * 60 * 1000L
                handleNewLocation(bestLoc, forcePublish = forcePublish, isSyntheticCache = isVeryOld)
                return
            }
        } catch (_: Exception) {}

        // Fallback terakhir: heartbeat telemetri (baterai/jaringan) tanpa memalsukan pergerakan atau jam fix GPS
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val lat = getDoublePref(prefs, KEY_LAST_LAT_BITS, KEY_LAST_LAT)
        val lng = getDoublePref(prefs, KEY_LAST_LNG_BITS, KEY_LAST_LNG)
        val acc = prefs.getFloat(KEY_LAST_ACC, 15f).toDouble()
        val lastFixMs = prefs.getLong(KEY_LAST_REAL_FIX_MS, 0L)
        if (lat != null && lng != null && (lat != 0.0 || lng != 0.0)) {
            val synthetic = Location("cached").apply {
                latitude = lat
                longitude = lng
                accuracy = acc.toFloat()
                time = if (lastFixMs > 0L) lastFixMs else System.currentTimeMillis()
            }
            handleNewLocation(synthetic, forcePublish = forcePublish, isSyntheticCache = true)
        }
    }

    private fun handleNewLocation(
        location: Location,
        forcePublish: Boolean,
        isSyntheticCache: Boolean = false
    ) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val uid = prefs.getString(KEY_UID, null) ?: return
        val coupleId = prefs.getString(KEY_COUPLE_ID, null) ?: ""
        val sharingEnabled = prefs.getBoolean(KEY_SHARING_ENABLED, false)
        if (!sharingEnabled || uid.isBlank()) return

        val authUid = try {
            FirebaseAuth.getInstance().currentUser?.uid
        } catch (_: Exception) {
            null
        }
        if (authUid == null || authUid != uid) return

        val lat = location.latitude
        val lng = location.longitude
        if (lat.isNaN() || lng.isNaN() || (lat == 0.0 && lng == 0.0)) return
        val acc = if (location.hasAccuracy() && location.accuracy >= 0f) location.accuracy.toDouble() else 15.0

        val batteryInfo = readBatteryStatus()
        val networkInfo = readNetworkStatus()
        val placesJson = prefs.getString(KEY_PLACES_JSON, "[]") ?: "[]"
        val matchedPlace = findMatchingPlaceName(lat, lng, placesJson)

        val nowMs = System.currentTimeMillis()
        val fixTimeMs = if (location.time > 0L && kotlin.math.abs(nowMs - location.time) < 24 * 60 * 60 * 1000L) {
            location.time
        } else {
            nowMs
        }

        val lastLat = getDoublePref(prefs, KEY_LAST_LAT_BITS, KEY_LAST_LAT)
        val lastLng = getDoublePref(prefs, KEY_LAST_LNG_BITS, KEY_LAST_LNG)
        val prevFixLat = getDoublePref(prefs, KEY_LAST_REAL_FIX_LAT_BITS, KEY_LAST_LAT)
        val prevFixLng = getDoublePref(prefs, KEY_LAST_REAL_FIX_LNG_BITS, KEY_LAST_LNG)
        val prevFixMs = prefs.getLong(KEY_LAST_REAL_FIX_MS, 0L)

        val lastPlace = prefs.getString(KEY_LAST_PLACE, null)
        val lastBattery = prefs.getInt(KEY_LAST_BATTERY, -1)
        val lastCharging = prefs.getBoolean(KEY_LAST_CHARGING, false)
        val lastNetwork = prefs.getString(KEY_LAST_NETWORK, null)
        val lastWifi = prefs.getString(KEY_LAST_WIFI, null)
        val lastPublishedMs = prefs.getLong(KEY_LAST_PUBLISHED_MS, 0L)

        val distFromPrevFix = if (prevFixLat != null && prevFixLng != null) {
            distanceInMeters(prevFixLat, prevFixLng, lat, lng)
        } else {
            0.0
        }
        val elapsedFromPrevFixSec = if (prevFixMs > 0L) ((fixTimeMs - prevFixMs) / 1000.0) else 0.0

        // 1. Kecepatan efektif cerdas: gabungkan sensor hardware GPS & kecepatan perpindahan (displacement)
        val rawHasValidHwSpeed = location.hasSpeed() && location.speed >= 0f &&
                (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !location.hasSpeedAccuracy() || location.speedAccuracyMetersPerSecond <= 2.5f)
        val hwSpeedMps = if (rawHasValidHwSpeed) location.speed.toDouble() else -1.0

        var displacementSpeedMps = 0.0
        if (!isSyntheticCache && elapsedFromPrevFixSec in 3.0..300.0) {
            val noiseFloorMeters = kotlin.math.max(18.0, acc * 1.25)
            if (distFromPrevFix >= noiseFloorMeters) {
                val rawSpd = distFromPrevFix / elapsedFromPrevFixSec
                if (rawSpd <= 55.0) { // Abaikan glitch teleportasi > 198 km/jam
                    displacementSpeedMps = rawSpd
                }
            }
        }

        val effectiveSpeedMps = if (isSyntheticCache) {
            0.0
        } else if (hwSpeedMps >= 0.0) {
            kotlin.math.max(hwSpeedMps, if (displacementSpeedMps >= 1.5 && hwSpeedMps < 0.8) displacementSpeedMps else 0.0)
        } else {
            displacementSpeedMps
        }

        // 2. Hysteresis 2-status (stay vs moving) agar tidak mudah loncat di lampu merah / drift dalam ruangan
        val prevMotionState = prefs.getString(KEY_MOTION_STATE, "stationary") ?: "stationary"
        var movingStreak = prefs.getInt(KEY_MOVING_STREAK, 0)
        var stationaryStreak = prefs.getInt(KEY_STATIONARY_STREAK, 0)
        var isMovingState = prevMotionState == "moving"

        if (!isSyntheticCache) {
            val inSavedPlace = matchedPlace != null
            val onWifi = networkInfo.networkType == "Wi-Fi"
            val clearVehicle = effectiveSpeedMps >= 3.8 && acc <= 40.0
            val clearMovementSample = (!inSavedPlace && !onWifi && effectiveSpeedMps >= 1.1 && acc <= 35.0) ||
                    (!inSavedPlace && distFromPrevFix >= kotlin.math.max(40.0, acc * 1.6) && elapsedFromPrevFixSec in 3.0..180.0)
            val clearStationarySample = (inSavedPlace && effectiveSpeedMps < 4.0) ||
                    (onWifi && effectiveSpeedMps < 4.2 && distFromPrevFix < 35.0) ||
                    (effectiveSpeedMps < 0.85 && distFromPrevFix < 18.0)

            if (clearVehicle || clearMovementSample) {
                movingStreak += 1
                stationaryStreak = 0
                if (clearVehicle || movingStreak >= 2 || (lastPlace != null && matchedPlace == null)) {
                    isMovingState = true
                }
            } else if (clearStationarySample) {
                stationaryStreak += 1
                movingStreak = 0
                if (inSavedPlace || stationaryStreak >= 2) {
                    isMovingState = false
                }
            }
        }

        val activityEstimate = when {
            isSyntheticCache -> if (matchedPlace?.lowercase()?.contains("rumah") == true) "at_home" else "stationary"
            matchedPlace != null && !isMovingState -> if (matchedPlace.lowercase().contains("rumah")) "at_home" else "stationary"
            effectiveSpeedMps >= 3.8 && isMovingState -> "vehicle_likely"
            isMovingState && effectiveSpeedMps >= 0.9 -> "walking_likely"
            isMovingState -> "walking_likely"
            matchedPlace?.lowercase()?.contains("rumah") == true -> "at_home"
            else -> "stationary"
        }

        val elapsedMs = nowMs - lastPublishedMs
        val distMeters = if (lastLat != null && lastLng != null) {
            distanceInMeters(lastLat, lastLng, lat, lng)
        } else {
            Double.MAX_VALUE
        }

        val hasMoved = !isSyntheticCache && distMeters >= 10.0
        val hasPlaceChanged = matchedPlace != lastPlace
        val hasMotionChanged = (!isSyntheticCache) && ((if (isMovingState) "moving" else "stationary") != prevMotionState)
        val hasTelemetryChanged = batteryInfo.level != lastBattery ||
                batteryInfo.isCharging != lastCharging ||
                networkInfo.networkType != lastNetwork ||
                networkInfo.wifiName != lastWifi
        val isHeartbeatDue = elapsedMs >= HEARTBEAT_INTERVAL_MS

        if (hasMoved || hasPlaceChanged || isMovingState) {
            lastMovementOrPingMs = nowMs
        }

        // Tetap simpan update hysteresis & fix nyata walaupun tidak memenuhi ambang unggah
        if (!isSyntheticCache) {
            val fixEdit = prefs.edit()
                .putString(KEY_MOTION_STATE, if (isMovingState) "moving" else "stationary")
                .putInt(KEY_MOVING_STREAK, movingStreak)
                .putInt(KEY_STATIONARY_STREAK, stationaryStreak)
            putDoublePref(fixEdit, KEY_LAST_REAL_FIX_LAT_BITS, KEY_LAST_LAT, lat)
            putDoublePref(fixEdit, KEY_LAST_REAL_FIX_LNG_BITS, KEY_LAST_LNG, lng)
            fixEdit.putLong(KEY_LAST_REAL_FIX_MS, fixTimeMs)
            fixEdit.apply()
        }

        if (!forcePublish && !hasMoved && !hasPlaceChanged && !hasMotionChanged && !hasTelemetryChanged && !isHeartbeatDue) {
            return
        }

        // Simpan ke cache native dengan presisi Double penuh
        val edit = prefs.edit()
        putDoublePref(edit, KEY_LAST_LAT_BITS, KEY_LAST_LAT, lat)
        putDoublePref(edit, KEY_LAST_LNG_BITS, KEY_LAST_LNG, lng)
        edit.putFloat(KEY_LAST_ACC, acc.toFloat())
            .putString(KEY_LAST_PLACE, matchedPlace)
            .putInt(KEY_LAST_BATTERY, batteryInfo.level ?: -1)
            .putBoolean(KEY_LAST_CHARGING, batteryInfo.isCharging)
            .putString(KEY_LAST_NETWORK, networkInfo.networkType)
            .putString(KEY_LAST_WIFI, networkInfo.wifiName)
            .putLong(KEY_LAST_PUBLISHED_MS, nowMs)
            .apply()

        val payload = hashMapOf<String, Any?>(
            "uid" to uid,
            "coupleId" to coupleId.ifBlank { null },
            "latitude" to lat,
            "longitude" to lng,
            "horizontalAccuracyMeters" to acc,
            "speedMetersPerSecond" to (if (!isSyntheticCache && effectiveSpeedMps > 0.0) effectiveSpeedMps else if (rawHasValidHwSpeed) hwSpeedMps else null),
            "headingDegrees" to (if (!isSyntheticCache && location.hasBearing() && location.bearing in 0f..360f) location.bearing.toDouble() else null),
            "altitudeMeters" to (if (!isSyntheticCache && location.hasAltitude() && location.altitude != 0.0) location.altitude else null),
            "activityEstimate" to activityEstimate,
            "isPrecisionReduced" to (acc > 30.0),
            "isMocked" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) location.isMock else @Suppress("DEPRECATION") location.isFromMockProvider),
            "batteryLevel" to batteryInfo.level,
            "isCharging" to batteryInfo.isCharging,
            "networkType" to networkInfo.networkType,
            "wifiName" to networkInfo.wifiName,
            "currentPlaceName" to matchedPlace,
            "recordedAt" to Timestamp(Date(if (isSyntheticCache) fixTimeMs else nowMs)),
            "receivedAt" to FieldValue.serverTimestamp()
        )

        acquireWifiLockBriefly()
        try {
            FirebaseFirestore.getInstance()
                .collection("users")
                .document(uid)
                .collection("location")
                .document("current")
                .set(payload, SetOptions.merge())
                .addOnFailureListener { e ->
                    Log.w(TAG, "Gagal unggah lokasi latar belakang ke Firestore: ${e.message}")
                }
        } catch (e: Exception) {
            Log.w(TAG, "Exception unggah lokasi latar belakang: ${e.message}")
        }

        // Hanya catat riwayat singgah bila Riwayat 24 jam aktif, benar-benar DIAM, dan bukan koordinat cache lama
        val history24hEnabled = prefs.getBoolean(KEY_HISTORY_24H_ENABLED, true)
        val isConfidentlyStationary = !isSyntheticCache && !isMovingState &&
                (matchedPlace != null || stationaryStreak >= 2 || distFromPrevFix <= 20.0)
        if (history24hEnabled && !MainActivity.isFlutterEngineActive && coupleId.isNotBlank() && acc <= 100.0 && isConfidentlyStationary) {
            recordOfflineOrOnlineStayHistory(
                uid = uid,
                coupleId = coupleId,
                lat = lat,
                lng = lng,
                matchedPlace = matchedPlace,
                nowMs = nowMs
            )
        }
        UsCoupleWidgetProvider.updateAll(this)
    }

    @SuppressLint("MissingPermission")
    private fun registerNetworkReconnectSensor() {
        if (isNetworkCallbackRegistered) return
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
            cm.registerDefaultNetworkCallback(networkCallback)
            isNetworkCallbackRegistered = true
        } catch (_: Exception) {}
    }

    private fun unregisterNetworkReconnectSensor() {
        if (!isNetworkCallbackRegistered) return
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(networkCallback)
        } catch (_: Exception) {}
        isNetworkCallbackRegistered = false
    }

    private fun registerScreenStateReceiver() {
        if (isScreenReceiverRegistered) return
        try {
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_USER_PRESENT)
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            }
            registerReceiver(screenStateReceiver, filter)
            isScreenReceiverRegistered = true
        } catch (_: Exception) {}
    }

    private fun unregisterScreenStateReceiver() {
        if (!isScreenReceiverRegistered) return
        try {
            unregisterReceiver(screenStateReceiver)
        } catch (_: Exception) {}
        isScreenReceiverRegistered = false
    }

    private fun publishScreenState(isUnlocked: Boolean, force: Boolean = false) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_SHARE_SCREEN_STATUS, true)) return
        val uid = prefs.getString(KEY_UID, null) ?: return
        val coupleId = prefs.getString(KEY_COUPLE_ID, null) ?: return
        if (uid.isBlank() || coupleId.isBlank()) return

        val authUid = try { FirebaseAuth.getInstance().currentUser?.uid } catch (_: Exception) { null }
        if (authUid == null || authUid != uid) return

        val nextState = if (isUnlocked) "ON" else "OFF"
        val prevState = prefs.getString(KEY_LAST_SCREEN_STATE, null)
        val lastPushMs = prefs.getLong(KEY_LAST_SCREEN_PUSH_MS, 0L)
        val nowMs = System.currentTimeMillis()
        if (!force && prevState == nextState && (nowMs - lastPushMs) < 10_000L) {
            return
        }

        prefs.edit()
            .putString(KEY_LAST_SCREEN_STATE, nextState)
            .putLong(KEY_LAST_SCREEN_PUSH_MS, nowMs)
            .apply()

        val cal = java.util.Calendar.getInstance()
        val dateIso = String.format(
            java.util.Locale.US,
            "%04d-%02d-%02d",
            cal.get(java.util.Calendar.YEAR),
            cal.get(java.util.Calendar.MONTH) + 1,
            cal.get(java.util.Calendar.DAY_OF_MONTH)
        )
        val docId = "__screen_$uid"
        val payload = hashMapOf<String, Any?>(
            "dateId" to docId,
            "title" to "SCREEN:$nextState",
            "date" to dateIso,
            "category" to "custom",
            "note" to nowMs.toString(),
            "createdByUid" to uid,
            "isRecurringYearly" to false,
            "isArchived" to true,
            "reminderDaysBefore" to emptyList<Int>(),
            "createdAt" to FieldValue.serverTimestamp(),
            "updatedAt" to FieldValue.serverTimestamp()
        )
        try {
            FirebaseFirestore.getInstance()
                .collection("couples")
                .document(coupleId)
                .collection("importantDates")
                .document(docId)
                .set(payload)
        } catch (_: Exception) {}
    }

    /**
     * Perekam Kotak Hitam Offline (Offline Blackbox Stay History Recorder):
     * Menyimpan sesi singgah aktif beserta jam tiba & jam pergi asli di memori lokal (SharedPreferences)
     * sekaligus antrean sinkronisasi, sehingga walaupun internet mati total saat pasangan mampir di suatu tempat,
     * jam tiba dan jam perginya tetap tercatat 100% akurat dan otomatis terunggah begitu sinyal kembali.
     */
    private fun recordOfflineOrOnlineStayHistory(
        uid: String,
        coupleId: String,
        lat: Double,
        lng: Double,
        matchedPlace: String?,
        nowMs: Long
    ) {
        try {
            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val activeId = prefs.getString(KEY_ACTIVE_STAY_ID, null)
            val activeLat = getDoublePref(prefs, KEY_ACTIVE_STAY_LAT_BITS, KEY_ACTIVE_STAY_LAT) ?: 0.0
            val activeLng = getDoublePref(prefs, KEY_ACTIVE_STAY_LNG_BITS, KEY_ACTIVE_STAY_LNG) ?: 0.0
            val activePlace = prefs.getString(KEY_ACTIVE_STAY_PLACE, null)
            val activeArrivedMs = prefs.getLong(KEY_ACTIVE_STAY_ARRIVED_MS, 0L)
            val activeUpdatedMs = prefs.getLong(KEY_ACTIVE_STAY_UPDATED_MS, 0L)

            if (!activeId.isNullOrBlank() && activeArrivedMs > 0L) {
                val dist = distanceInMeters(lat, lng, activeLat, activeLng)
                val isSamePlace = (matchedPlace != null && matchedPlace == activePlace) || dist < 100.0

                if (isSamePlace) {
                    if (nowMs - activeUpdatedMs >= 3 * 60 * 1000L) {
                        prefs.edit().putLong(KEY_ACTIVE_STAY_UPDATED_MS, nowMs).apply()
                        enqueueAndPushStayRecord(
                            coupleId = coupleId,
                            stayId = activeId,
                            uid = uid,
                            placeName = activePlace ?: (matchedPlace ?: "Lokasi Terpantau"),
                            lat = activeLat,
                            lng = activeLng,
                            arrivedMs = activeArrivedMs,
                            departedMs = null,
                            updatedMs = nowMs
                        )
                    }
                    return
                } else if (matchedPlace != null || dist >= 120.0) {
                    // Berpindah tempat: kunci jam pergi (departedAt) sesuai waktu kejadian asli!
                    enqueueAndPushStayRecord(
                        coupleId = coupleId,
                        stayId = activeId,
                        uid = uid,
                        placeName = activePlace ?: "Lokasi Terpantau",
                        lat = activeLat,
                        lng = activeLng,
                        arrivedMs = activeArrivedMs,
                        departedMs = nowMs,
                        updatedMs = nowMs
                    )
                } else {
                    return
                }
            }

            // Buka sesi singgah baru dengan jam tiba (arrivedAt) sesuai waktu kejadian asli
            val newStayId = java.util.UUID.randomUUID().toString()
            val placeName = matchedPlace ?: "Lokasi Terpantau"
            val stayEdit = prefs.edit()
                .putString(KEY_ACTIVE_STAY_ID, newStayId)
            putDoublePref(stayEdit, KEY_ACTIVE_STAY_LAT_BITS, KEY_ACTIVE_STAY_LAT, lat)
            putDoublePref(stayEdit, KEY_ACTIVE_STAY_LNG_BITS, KEY_ACTIVE_STAY_LNG, lng)
            stayEdit.putString(KEY_ACTIVE_STAY_PLACE, placeName)
                .putLong(KEY_ACTIVE_STAY_ARRIVED_MS, nowMs)
                .putLong(KEY_ACTIVE_STAY_UPDATED_MS, nowMs)
                .apply()

            enqueueAndPushStayRecord(
                coupleId = coupleId,
                stayId = newStayId,
                uid = uid,
                placeName = placeName,
                lat = lat,
                lng = lng,
                arrivedMs = nowMs,
                departedMs = null,
                updatedMs = nowMs
            )
        } catch (e: Exception) {
            Log.w(TAG, "Gagal merekam stayHistory kotak hitam: ${e.message}")
        }
    }

    private fun enqueueAndPushStayRecord(
        coupleId: String,
        stayId: String,
        uid: String,
        placeName: String,
        lat: Double,
        lng: Double,
        arrivedMs: Long,
        departedMs: Long?,
        updatedMs: Long
    ) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val rawQueue = prefs.getString(KEY_OFFLINE_STAY_QUEUE_JSON, "[]") ?: "[]"
        val queueArr = try { JSONArray(rawQueue) } catch (_: Exception) { JSONArray() }

        val fullAddress = if (placeName != "Lokasi Terpantau") {
            "Area $placeName"
        } else {
            String.format(java.util.Locale.US, "%.4f, %.4f", lat, lng)
        }

        val itemObj = org.json.JSONObject().apply {
            put("coupleId", coupleId)
            put("stayId", stayId)
            put("uid", uid)
            put("placeName", placeName)
            put("fullAddress", fullAddress)
            put("latitude", lat)
            put("longitude", lng)
            put("arrivedMs", arrivedMs)
            if (departedMs != null) put("departedMs", departedMs) else put("departedMs", org.json.JSONObject.NULL)
            put("updatedMs", updatedMs)
        }

        val nextQueue = JSONArray()
        var replaced = false
        for (i in 0 until queueArr.length()) {
            val existing = queueArr.optJSONObject(i) ?: continue
            if (existing.optString("stayId") == stayId) {
                nextQueue.put(itemObj)
                replaced = true
            } else {
                // Batasi maksimal 30 entri terbaru di antrean kotak hitam
                if (nextQueue.length() < 30) nextQueue.put(existing)
            }
        }
        if (!replaced) {
            nextQueue.put(itemObj)
        }
        prefs.edit().putString(KEY_OFFLINE_STAY_QUEUE_JSON, nextQueue.toString()).apply()

        flushOfflineStayHistoryQueue()
    }

    private fun flushOfflineStayHistoryQueue() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val rawQueue = prefs.getString(KEY_OFFLINE_STAY_QUEUE_JSON, "[]") ?: "[]"
        val queueArr = try { JSONArray(rawQueue) } catch (_: Exception) { return }
        if (queueArr.length() == 0) return

        val netInfo = readNetworkStatus()
        if (netInfo.networkType == "Offline") return

        val authUid = try { FirebaseAuth.getInstance().currentUser?.uid } catch (_: Exception) { null }
        if (authUid == null) return

        val db = FirebaseFirestore.getInstance()
        for (i in 0 until queueArr.length()) {
            val obj = queueArr.optJSONObject(i) ?: continue
            val coupleId = obj.optString("coupleId", "")
            val stayId = obj.optString("stayId", "")
            val uid = obj.optString("uid", "")
            if (coupleId.isBlank() || stayId.isBlank() || uid != authUid) continue

            val placeName = obj.optString("placeName", "Lokasi Terpantau")
            val fullAddress = obj.optString("fullAddress", "")
            val lat = obj.optDouble("latitude", 0.0)
            val lng = obj.optDouble("longitude", 0.0)
            val arrivedMs = obj.optLong("arrivedMs", System.currentTimeMillis())
            val hasDeparted = !obj.isNull("departedMs") && obj.optLong("departedMs", 0L) > 0L
            val departedMs = if (hasDeparted) obj.optLong("departedMs") else null
            val updatedMs = obj.optLong("updatedMs", System.currentTimeMillis())

            val arrivedTs = Timestamp(Date(arrivedMs))
            val updatedTs = Timestamp(Date(updatedMs))
            val departedTs = if (departedMs != null) Timestamp(Date(departedMs)) else null

            val payload = hashMapOf<String, Any?>(
                "stayId" to stayId,
                "uid" to uid,
                "placeName" to placeName,
                "fullAddress" to fullAddress.ifBlank { String.format(java.util.Locale.US, "%.4f, %.4f", lat, lng) },
                "latitude" to lat,
                "longitude" to lng,
                "status" to "tinggal",
                "arrivedAt" to arrivedTs,
                "departedAt" to departedTs,
                "createdAt" to arrivedTs,
                "updatedAt" to updatedTs
            )

            db.collection("couples")
                .document(coupleId)
                .collection("stayHistory")
                .document(stayId)
                .set(payload)
                .addOnSuccessListener {
                    removeStayFromOfflineQueue(stayId, updatedMs)
                }
        }
    }

    private fun removeStayFromOfflineQueue(stayId: String, syncedUpdatedMs: Long) {
        try {
            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val rawQueue = prefs.getString(KEY_OFFLINE_STAY_QUEUE_JSON, "[]") ?: "[]"
            val queueArr = JSONArray(rawQueue)
            val remaining = JSONArray()
            for (i in 0 until queueArr.length()) {
                val obj = queueArr.optJSONObject(i) ?: continue
                if (obj.optString("stayId") == stayId && obj.optLong("updatedMs", 0L) <= syncedUpdatedMs) {
                    continue
                }
                remaining.put(obj)
            }
            prefs.edit().putString(KEY_OFFLINE_STAY_QUEUE_JSON, remaining.toString()).apply()
        } catch (_: Exception) {}
    }

    private data class BatteryInfo(val level: Int?, val isCharging: Boolean)
    private data class NetworkInfoResult(val networkType: String, val wifiName: String?)

    private fun readBatteryStatus(): BatteryInfo {
        return try {
            val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val rawLevel = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val rawScale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
            var level = if (rawLevel >= 0 && rawScale > 0) (rawLevel * 100) / rawScale else -1
            if (level !in 0..100) {
                val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                val prop = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                if (prop in 0..100) level = prop
            }
            val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
            val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                    status == BatteryManager.BATTERY_STATUS_FULL
            BatteryInfo(if (level in 0..100) level else null, isCharging)
        } catch (_: Exception) {
            BatteryInfo(null, false)
        }
    }

    @SuppressLint("MissingPermission")
    private fun readNetworkStatus(): NetworkInfoResult {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val net = cm?.activeNetwork
            val caps = if (net != null) cm.getNetworkCapabilities(net) else null
            when {
                caps == null -> NetworkInfoResult("Offline", null)
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> {
                    var ssid: String? = null
                    try {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        @Suppress("DEPRECATION")
                        val rawSsid = wm?.connectionInfo?.ssid?.replace("\"", "")?.trim()
                        if (!rawSsid.isNullOrEmpty() && rawSsid != "<unknown ssid>") {
                            ssid = if (rawSsid.length > 64) rawSsid.substring(0, 64) else rawSsid
                        }
                    } catch (_: Exception) {}
                    NetworkInfoResult("Wi-Fi", ssid)
                }
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> NetworkInfoResult("Seluler", null)
                else -> NetworkInfoResult("Online", null)
            }
        } catch (_: Exception) {
            NetworkInfoResult("Online", null)
        }
    }

    private fun findMatchingPlaceName(lat: Double, lng: Double, placesJson: String): String? {
        return try {
            val arr = JSONArray(placesJson)
            var bestName: String? = null
            var bestScore = Double.POSITIVE_INFINITY
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val name = obj.optString("name", "").trim()
                if (name.isEmpty()) continue
                val pLat = obj.optDouble("latitude", Double.NaN)
                val pLng = obj.optDouble("longitude", Double.NaN)
                val radius = obj.optDouble("radiusMeters", 100.0).coerceAtLeast(20.0)
                if (pLat.isNaN() || pLng.isNaN()) continue
                val dist = distanceInMeters(lat, lng, pLat, pLng)
                if (dist <= radius) {
                    val depthRatio = dist / radius
                    val score = dist * (0.6 + 0.4 * depthRatio) * (1.0 + (radius / 1000.0))
                    if (score < bestScore) {
                        bestScore = score
                        bestName = if (name.length > 100) name.substring(0, 100) else name
                    }
                }
            }
            bestName
        } catch (_: Exception) {
            null
        }
    }

    private fun distanceInMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val r = 6371000.0
        val dLat = Math.toRadians(lat2 - lat1)
        val dLon = Math.toRadians(lon2 - lon1)
        val a = sin(dLat / 2) * sin(dLat / 2) +
                cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) *
                sin(dLon / 2) * sin(dLon / 2)
        val c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return r * c
    }
}
