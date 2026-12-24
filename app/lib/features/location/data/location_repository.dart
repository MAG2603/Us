import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:battery_plus/battery_plus.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_backend_config.dart';
import '../../../core/logging/safe_logger.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../moments/data/moments_repository.dart';
import '../domain/location_models.dart';

/// Status izin lokasi perangkat pada sistem operasi (Android / iOS).
enum DeviceLocationPermissionState {
  serviceDisabled('Layanan GPS Nonaktif'),
  denied('Izin Lokasi Belum Diberikan'),
  deniedForever('Izin Lokasi Ditolak Permanen'),
  whileInUse('Diizinkan Saat Aplikasi Dibuka'),
  always('Diizinkan Sepanjang Waktu (Latar Belakang)');

  final String label;
  const DeviceLocationPermissionState(this.label);

  bool get isGranted =>
      this == DeviceLocationPermissionState.whileInUse ||
      this == DeviceLocationPermissionState.always;
}

/// Ringkasan status kesehatan izin & layanan pelacakan di perangkat saat ini.
class TrackingHealthStatus {
  final bool hasLocationPermission;
  final bool hasBackgroundLocationPermission;
  final bool isBatteryOptimizationIgnored;
  final bool hasNotificationPermission;
  final bool isGpsEnabled;
  final int lastRealFixMs;

  const TrackingHealthStatus({
    required this.hasLocationPermission,
    required this.hasBackgroundLocationPermission,
    required this.isBatteryOptimizationIgnored,
    required this.hasNotificationPermission,
    required this.isGpsEnabled,
    this.lastRealFixMs = 0,
  });

  bool get allHealthy =>
      hasLocationPermission &&
      hasBackgroundLocationPermission &&
      isBatteryOptimizationIgnored &&
      hasNotificationPermission &&
      isGpsEnabled;
}

/// Repository yang mengelola:
/// 1. Pemeriksaan & permintaan izin lokasi native (Android Fused Location & iOS Core Location).
/// 2. Pengaturan privasi berbagi lokasi (`users/{uid}/location/settings`) — mati secara bawaan (*opt-in*).
/// 3. Pembaruan lokasi adaptif & hemat kuota (`users/{uid}/location/current` — selalu di-*overwrite*).
/// 4. Pemantauan lokasi pasangan secara real-time.
class LocationRepository {
  final bool isFirebaseAvailable;
  final SharedPreferences _prefs;

  StreamSubscription<Position>? _positionSub;
  StreamSubscription<BatteryState>? _batteryStateSub;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _pingSub;
  Timer? _batteryHeartbeatTimer;
  Timer? _streamRetryTimer;
  LocationSample? _lastPublishedSample;
  String? _activeTrackingUid;
  String? _activeTrackingCoupleId;
  int _lastHandledPingMs = 0;
  int _lastPartnerAutoPingMs = 0;
  bool _isForegroundMapOpen = false;
  bool _isLowBatteryMode = false;
  int _sessionWriteCount = 0;

  final StreamController<UserLocationSettings> _localMySettingsController =
      StreamController<UserLocationSettings>.broadcast();
  final StreamController<LocationSample?> _localMyLocationController =
      StreamController<LocationSample?>.broadcast();
  final StreamController<LocationSample?> _localPartnerLocationController =
      StreamController<LocationSample?>.broadcast();

  static const _kLocalLocSettingsPrefix = 'us_local_loc_settings_';
  static const _kLocalLocCurrentPrefix = 'us_local_loc_current_';
  static const _kLocalPlacesPrefix = 'us_places_';

  List<SavedPlace> _cachedPlaces = [];
  List<SavedPlace> get cachedPlaces => List.unmodifiable(_cachedPlaces);

  LocationRepository({
    required this.isFirebaseAvailable,
    required SharedPreferences prefs,
  }) : _prefs = prefs;

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  int get sessionWriteCount => _sessionWriteCount;

  /// Memeriksa status izin lokasi dari sistem operasi saat ini.
  Future<({DeviceLocationPermissionState state, bool isReducedAccuracy})>
  checkDevicePermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return (
          state: DeviceLocationPermissionState.serviceDisabled,
          isReducedAccuracy: false,
        );
      }

      final permission = await Geolocator.checkPermission();
      bool reduced = false;
      try {
        final accuracyStatus = await Geolocator.getLocationAccuracy();
        reduced = accuracyStatus == LocationAccuracyStatus.reduced;
      } catch (_) {}

      return (state: _mapPermission(permission), isReducedAccuracy: reduced);
    } catch (e) {
      SafeLogger.warn('LocationPerm', 'Gagal memeriksa izin lokasi perangkat');
      return (
        state: DeviceLocationPermissionState.denied,
        isReducedAccuracy: false,
      );
    }
  }

  /// Meminta izin lokasi secara eksplisit setelah pengguna melihat penjelasan privasi (LOC-04).
  Future<({DeviceLocationPermissionState state, bool isReducedAccuracy})>
  requestDevicePermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        await Geolocator.openLocationSettings();
        return checkDevicePermission();
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      bool reduced = false;
      try {
        final accuracyStatus = await Geolocator.getLocationAccuracy();
        reduced = accuracyStatus == LocationAccuracyStatus.reduced;
      } catch (_) {}

      return (state: _mapPermission(permission), isReducedAccuracy: reduced);
    } catch (e) {
      SafeLogger.warn('LocationPerm', 'Permintaan izin lokasi gagal');
      return (
        state: DeviceLocationPermissionState.denied,
        isReducedAccuracy: false,
      );
    }
  }

  bool _isEnsuringAccess = false;
  bool _askedBatteryThisSession = false;

  /// Mengurus izin lokasi secara otomatis begitu aplikasi dibuka dengan gaya Love8
  /// (cukup 1x pop-up sistem standar "Saat aplikasi digunakan" + 1x pop-up inline hemat baterai,
  /// TANPA melempar pengguna ke halaman Pengaturan Android berlapis-lapis secara manual).
  /// Foreground Service (`foregroundServiceType="location"`) menjamin pelacakan latar belakang
  /// tetap berjalan penuh dengan izin `whileInUse`.
  Future<bool> ensureLocationAccessAutomatically() async {
    if (_isEnsuringAccess) return false;
    _isEnsuringAccess = true;
    try {
      var perm = await checkDevicePermission();
      if (perm.state == DeviceLocationPermissionState.denied) {
        perm = await requestDevicePermission();
      }
      if (!perm.state.isGranted) return false;

      // Minta pengecualian penghemat baterai lewat pop-up dialog 1-ketukan (tanpa buka menu Settings).
      if (!_askedBatteryThisSession && !kIsWeb) {
        _askedBatteryThisSession = true;
        if (!await isBatteryOptimizationIgnored()) {
          await requestIgnoreBatteryOptimizations();
        }
      }
      return perm.state.isGranted;
    } catch (e) {
      SafeLogger.warn('LocationPerm', 'ensureLocationAccessAutomatically gagal: $e');
      return false;
    } finally {
      _isEnsuringAccess = false;
    }
  }

  Future<void> openAppPermissionSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  /// Memantau pengaturan lokasi milik pengguna (`users/{uid}/location/settings`).
  Stream<UserLocationSettings> watchUserSettings(String? uid) {
    if (uid == null || uid.isEmpty) {
      return Stream.value(
        UserLocationSettings(uid: '', updatedAt: DateTime.now()),
      );
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('users')
          .doc(uid)
          .collection('location')
          .doc('settings')
          .snapshots()
          .map((snap) {
            if (!snap.exists || snap.data() == null) {
              return UserLocationSettings(
                uid: uid,
                sharingEnabled: true,
                updatedAt: DateTime.now(),
              );
            }
            return UserLocationSettings.fromMap(snap.data()!);
          });
    }

    Future.microtask(() {
      _localMySettingsController.add(getUserSettingsSync(uid));
    });
    return _localMySettingsController.stream;
  }

  UserLocationSettings getUserSettingsSync(String uid) {
    final raw = _prefs.getString('$_kLocalLocSettingsPrefix$uid');
    if (raw == null || raw.isEmpty) {
      return UserLocationSettings(
        uid: uid,
        sharingEnabled: true,
        updatedAt: DateTime.now(),
      );
    }
    try {
      return UserLocationSettings.fromMap(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return UserLocationSettings(
        uid: uid,
        sharingEnabled: false,
        updatedAt: DateTime.now(),
      );
    }
  }

  /// Mengubah status aktif/jeda berbagi lokasi atau mengatur Home Geofence (LOC-01, LOC-03, LOC-12).
  Future<UserLocationSettings> updateLocationSettings({
    required String uid,
    required String? coupleId,
    required bool sharingEnabled,
    String? homeLabel,
    double? homeLatitude,
    double? homeLongitude,
    bool clearHome = false,
    double? homeRadiusMeters,
  }) async {
    final current = getUserSettingsSync(uid);
    final updated = current.copyWith(
      coupleId: coupleId,
      sharingEnabled: sharingEnabled,
      homeLabel: homeLabel,
      homeLatitude: homeLatitude,
      homeLongitude: homeLongitude,
      clearHome: clearHome,
      homeRadiusMeters: homeRadiusMeters,
      updatedAt: DateTime.now(),
    );

    if (isFirebaseAvailable) {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('location')
          .doc('settings')
          .set({
            'uid': uid,
            'coupleId': coupleId,
            'sharingEnabled': updated.sharingEnabled,
            'homeLabel': updated.homeLabel,
            'homeLatitude': updated.homeLatitude,
            'homeLongitude': updated.homeLongitude,
            'homeRadiusMeters': updated.homeRadiusMeters,
            'updatedAt': FieldValue.serverTimestamp(),
          });
    }

    await _prefs.setString(
      '$_kLocalLocSettingsPrefix$uid',
      jsonEncode(updated.toMap()),
    );
    _localMySettingsController.add(updated);

    if (!sharingEnabled) {
      await stopAdaptiveTracking(disableNativeService: true);
    } else if (coupleId != null && coupleId.isNotEmpty) {
      unawaited(
        _syncNativeTrackingConfig(
          uid: uid,
          coupleId: coupleId,
          sharingEnabled: true,
        ),
      );
    }

    return updated;
  }

  /// Menghapus dokumen lokasi terakhir milik pengguna dari server/penyimpanan (`security.md` Section 16.4).
  Future<void> clearStoredLocation(String uid) async {
    await stopAdaptiveTracking(disableNativeService: true);
    if (isFirebaseAvailable) {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('location')
          .doc('current')
          .delete();
    }
    await _prefs.remove('$_kLocalLocCurrentPrefix$uid');
    _localMyLocationController.add(null);
  }

  /// Memantau lokasi terkini milik pengguna sendiri (`users/{uid}/location/current`).
  Stream<LocationSample?> watchMyLocation(String? uid) {
    if (uid == null || uid.isEmpty) return Stream.value(null);

    if (isFirebaseAvailable) {
      return _firestore
          .collection('users')
          .doc(uid)
          .collection('location')
          .doc('current')
          .snapshots()
          .map((snap) {
            if (!snap.exists || snap.data() == null) return null;
            return LocationSample.fromMap(snap.data()!);
          });
    }

    Future.microtask(() {
      _localMyLocationController.add(_readLocalLocation(uid));
    });
    return _localMyLocationController.stream;
  }

  /// Memantau lokasi terkini pasangan (`users/{partnerUid}/location/current`).
  /// Hanya berlangganan saat diperlukan untuk menghemat kuota baca Firestore (PRD Section 16.4).
  Stream<LocationSample?> watchPartnerLocation(String? partnerUid) {
    if (partnerUid == null || partnerUid.isEmpty) {
      return Stream.value(null);
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('users')
          .doc(partnerUid)
          .collection('location')
          .doc('current')
          .snapshots()
          .handleError((Object err) {
            // Jika pasangan mematikan berbagi lokasi, Security Rules menolak baca.
            SafeLogger.info(
              'Location',
              'Lokasi pasangan tidak dapat diakses (berbagi lokasi mungkin dijeda).',
            );
          })
          .map((snap) {
            if (!snap.exists || snap.data() == null) return null;
            final partnerSample = LocationSample.fromMap(snap.data()!);
            // Jika data lokasi pasangan sudah berusia >= 4 menit (misal habis tidak dibuka semalaman),
            // kirimkan sinyal ping otomatis (dibatasi maks 1x per 60 detik) untuk membangunkan layanan lokasi pasangan.
            final myUid = _auth.currentUser?.uid ?? _activeTrackingUid;
            if (myUid != null && myUid.isNotEmpty && myUid != partnerUid) {
              final recAgeMin = DateTime.now().difference(partnerSample.recordedAt).inMinutes;
              final rcvAgeMin = DateTime.now().difference(partnerSample.receivedAt).inMinutes;
              if (recAgeMin >= 4 && rcvAgeMin >= 4) {
                unawaited(
                  autoPingPartnerIfStale(
                    partnerUid: partnerUid,
                    myUid: myUid,
                  ),
                );
              }
            }
            // Riwayat singgah pasangan dicatat oleh HP pasangan sendiri (bukan di sini)
            // agar tidak terjadi catatan ganda dari dua perangkat.
            return partnerSample;
          });
    }

    Future.microtask(() {
      _localPartnerLocationController.add(_readLocalLocation(partnerUid));
    });
    return _localPartnerLocationController.stream;
  }

  /// Mengatur mode adaptif (apakah layar peta sedang dibuka di foreground atau mode hemat daya aktif).
  void configureAdaptivePolicy({
    bool? isForegroundMapOpen,
    bool? isLowBatteryMode,
  }) {
    if (isForegroundMapOpen != null) {
      _isForegroundMapOpen = isForegroundMapOpen;
    }
    if (isLowBatteryMode != null) {
      _isLowBatteryMode = isLowBatteryMode;
    }
  }

  /// Dipanggil otomatis saat aplikasi kembali dibuka (resumed) setelah layar mati atau semalaman.
  /// Memastikan stream pelacakan hidup kembali, menyegarkan lokasi sendiri, dan membangunkan lokasi pasangan.
  Future<void> onAppResumed({
    required String? uid,
    required String? coupleId,
    String? partnerUid,
  }) async {
    final effectiveUid = uid ?? _activeTrackingUid;
    final effectiveCoupleId = coupleId ?? _activeTrackingCoupleId;
    if (effectiveUid == null ||
        effectiveUid.isEmpty ||
        effectiveCoupleId == null ||
        effectiveCoupleId.isEmpty) {
      return;
    }

    final settings = getUserSettingsSync(effectiveUid);
    if (!settings.sharingEnabled) return;

    unawaited(
      _syncNativeTrackingConfig(
        uid: effectiveUid,
        coupleId: effectiveCoupleId,
        sharingEnabled: true,
      ),
    );

    if (_positionSub == null) {
      try {
        await startAdaptiveTracking(
          uid: effectiveUid,
          coupleId: effectiveCoupleId,
        );
      } catch (_) {}
    } else {
      unawaited(
        refreshCurrentLocationNow(
          uid: effectiveUid,
          coupleId: effectiveCoupleId,
          forcePublish: true,
        ),
      );
      unawaited(
        updateBatteryAndConnectivityNow(
          uid: effectiveUid,
          coupleId: effectiveCoupleId,
        ),
      );
    }

    if (partnerUid != null &&
        partnerUid.isNotEmpty &&
        partnerUid != effectiveUid) {
      unawaited(
        autoPingPartnerIfStale(
          partnerUid: partnerUid,
          myUid: effectiveUid,
        ),
      );
    }
  }

  /// Memulai pelacakan lokasi adaptif berbasis izin OS (Android Fused Location / iOS Core Location).
  Future<void> startAdaptiveTracking({
    required String uid,
    required String coupleId,
  }) async {
    await stopAdaptiveTracking(disableNativeService: false);

    _activeTrackingUid = uid;
    _activeTrackingCoupleId = coupleId;

    final settings = getUserSettingsSync(uid);
    if (!settings.sharingEnabled) {
      await _stopNativeTrackingService();
      return;
    }

    final perm = await checkDevicePermission();
    if (!perm.state.isGranted) {
      throw StateError(
        'Izin lokasi belum diberikan (${perm.state.label}). Aktifkan izin lokasi terlebih dahulu.',
      );
    }

    // Aktifkan / sinkronkan Native Android Persistent Service 24/7 (tahan semalaman & Doze mode)
    unawaited(
      _syncNativeTrackingConfig(
        uid: uid,
        coupleId: coupleId,
        sharingEnabled: true,
      ),
    );

    LocationSettings platformSettings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      platformSettings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: _isLowBatteryMode ? 15 : 5,
        intervalDuration: Duration(seconds: _isForegroundMapOpen ? 4 : 8),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Us — Berbagi Lokasi Aktif',
          notificationText:
              'Lokasi terkini Anda sedang dibagikan kepada pasangan Anda. Ketuk untuk membuka aplikasi.',
          enableWakeLock: true,
        ),
      );
    } else if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      platformSettings = AppleSettings(
        accuracy: _isLowBatteryMode
            ? LocationAccuracy.medium
            : LocationAccuracy.best,
        activityType: ActivityType.other,
        distanceFilter: _isLowBatteryMode ? 20 : 8,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    } else {
      platformSettings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 8,
      );
    }

    // Ambil sampel pertama sekarang juga agar pengguna langsung melihat pembaruan
    try {
      await refreshCurrentLocationNow(
        uid: uid,
        coupleId: coupleId,
        forcePublish: true,
      );
    } catch (e) {
      SafeLogger.warn('Location', 'refreshCurrentLocationNow saat startAdaptiveTracking gagal: $e');
    }

    _positionSub = Geolocator.getPositionStream(
      locationSettings: platformSettings,
    ).listen(
      (pos) async {
        await _handleIncomingPosition(
          uid: uid,
          coupleId: coupleId,
          position: pos,
          isReducedPrecision: perm.isReducedAccuracy,
          forcePublish: false,
        );
      },
      onError: (Object err) {
        SafeLogger.warn('LocationStream', 'Stream lokasi perangkat terhenti ($err), menjadwalkan pemulihan otomatis...');
        _scheduleStreamRecovery(uid: uid, coupleId: coupleId);
      },
      onDone: () {
        SafeLogger.warn('LocationStream', 'Stream lokasi selesai, menjadwalkan pemulihan otomatis...');
        _scheduleStreamRecovery(uid: uid, coupleId: coupleId);
      },
    );

    _startBatteryHeartbeatIfNeeded(uid: uid, coupleId: coupleId);

    // Segera kirim status baterai & jaringan detik ini juga
    unawaited(updateBatteryAndConnectivityNow(uid: uid, coupleId: coupleId));
  }

  void _scheduleStreamRecovery({
    required String uid,
    required String coupleId,
  }) {
    _streamRetryTimer?.cancel();
    _streamRetryTimer = Timer(const Duration(seconds: 6), () async {
      final settings = getUserSettingsSync(uid);
      if (!settings.sharingEnabled) return;
      try {
        await startAdaptiveTracking(uid: uid, coupleId: coupleId);
      } catch (_) {}
    });
  }

  void _startBatteryHeartbeatIfNeeded({
    required String uid,
    required String coupleId,
  }) {
    _startListeningToPingsIfNeeded(uid: uid, coupleId: coupleId);

    _batteryStateSub ??= Battery().onBatteryStateChanged.listen((_) {
      updateBatteryAndConnectivityNow(uid: uid, coupleId: coupleId);
    });

    _connectivitySub ??= Connectivity().onConnectivityChanged.listen((results) {
      final isOnlineNow = results.any(
        (r) => r == ConnectivityResult.wifi || r == ConnectivityResult.mobile,
      );
      if (isOnlineNow) {
        // Detik pertama internet menyala kembali setelah offline: langsung kirim posisi GPS terbaru!
        unawaited(
          refreshCurrentLocationNow(
            uid: uid,
            coupleId: coupleId,
            forcePublish: true,
          ),
        );
      }
      updateBatteryAndConnectivityNow(uid: uid, coupleId: coupleId);
    });

    _batteryHeartbeatTimer ??= Timer.periodic(const Duration(minutes: 3), (_) {
      updateBatteryAndConnectivityNow(uid: uid, coupleId: coupleId);
    });
  }

  void _startListeningToPingsIfNeeded({
    required String uid,
    required String coupleId,
  }) {
    if (!isFirebaseAvailable || uid.isEmpty) return;
    final currentAuthUid = _auth.currentUser?.uid;
    // Hanya pantau stream jika pengguna saat ini benar-benar terautentikasi sebagai pemilik uid
    if (currentAuthUid == null || currentAuthUid != uid) return;

    _pingSub ??= _firestore
        .collection('users')
        .doc(uid)
        .collection('location')
        .doc('ping')
        .snapshots()
        .listen((snap) async {
      if (!snap.exists || snap.data() == null) return;
      final data = snap.data()!;
      final requestedBy = data['requestedBy'] as String?;
      final requestedAt = data['requestedAt'] as Timestamp?;
      if (requestedBy != null && requestedBy != uid) {
        final reqTime = requestedAt?.toDate() ?? DateTime.now();
        final reqMs = reqTime.millisecondsSinceEpoch;
        final ageMinutes = DateTime.now().difference(reqTime).inMinutes.abs();
        // Respons setiap ping baru dalam 30 menit terakhir (agar ping saat HP bangun dari mode Doze semalaman tetap dieksekusi)
        if (reqMs > _lastHandledPingMs && ageMinutes <= 30) {
          _lastHandledPingMs = reqMs;
          SafeLogger.info(
            'LocationPing',
            'Menerima permintaan pembaruan lokasi seketika dari pasangan ($requestedBy)',
          );
          await refreshCurrentLocationNow(
            uid: uid,
            coupleId: coupleId,
            forcePublish: true,
          );
          await updateBatteryAndConnectivityNow(
            uid: uid,
            coupleId: coupleId,
          );
        }
      }
    }, onError: (Object err) {
      SafeLogger.info('LocationPing', 'Stream ping dijeda atau ditutup: $err');
    });
  }

  /// Mengirim ping otomatis dengan pembatas laju (rate-limit 60 detik) bila lokasi pasangan sudah basi.
  Future<void> autoPingPartnerIfStale({
    required String partnerUid,
    required String myUid,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastPartnerAutoPingMs < 60 * 1000) return;
    _lastPartnerAutoPingMs = nowMs;
    await pingPartnerForLocation(partnerUid: partnerUid, myUid: myUid);
  }

  /// Mengirim ping ke pasangan untuk meminta pembaruan lokasi seketika (Love8 instant refresh).
  Future<bool> pingPartnerForLocation({
    required String partnerUid,
    required String myUid,
  }) async {
    if (!isFirebaseAvailable || partnerUid.isEmpty || myUid.isEmpty) {
      return false;
    }
    try {
      await _firestore
          .collection('users')
          .doc(partnerUid)
          .collection('location')
          .doc('ping')
          .set({
        'requestedBy': myUid,
        'requestedAt': FieldValue.serverTimestamp(),
      });
      SafeLogger.info('LocationPing', 'Berhasil mengirim ping lokasi ke $partnerUid');
      return true;
    } catch (e) {
      SafeLogger.warn('LocationPing', 'Gagal mengirim ping lokasi ke pasangan: $e');
      return false;
    }
  }

  /// Memeriksa apakah aplikasi sudah masuk daftar pengecualian penghemat baterai (Unrestricted).
  Future<bool> isBatteryOptimizationIgnored() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final res = await _nativeChannel
            .invokeMethod<bool>('isIgnoringBatteryOptimizations');
        return res ?? false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  /// Membuka dialog izin / pengaturan sistem untuk mematikan pembatasan baterai latar belakang.
  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _nativeChannel
            .invokeMethod('requestIgnoreBatteryOptimizations');
      } catch (_) {}
    }
  }

  /// Mengambil sampel lokasi terbaru satu kali (misal saat tombol Refresh ditekan).
  Future<LocationSample?> refreshCurrentLocationNow({
    required String uid,
    required String coupleId,
    bool forcePublish = true,
  }) async {
    final perm = await checkDevicePermission();
    if (!perm.state.isGranted) {
      return null;
    }

    // 1. Coba ambil posisi terakhir perangkat terlebih dahulu untuk respon instan
    try {
      final lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null) {
        await _handleIncomingPosition(
          uid: uid,
          coupleId: coupleId,
          position: lastPos,
          isReducedPrecision: perm.isReducedAccuracy,
          forcePublish: forcePublish,
        );
      }
    } catch (_) {}

    // 2. Ambil posisi GPS akurat saat ini (High accuracy -> Fallback Fused Medium jika terhalang di dalam ruangan)
    Position? pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
    } catch (eHigh) {
      SafeLogger.info('Location', 'High accuracy GPS timeout ($eHigh), mencoba mode Fused Medium...');
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 5),
          ),
        );
      } catch (eMedium) {
        SafeLogger.warn('Location', 'Medium accuracy juga timeout: $eMedium');
      }
    }

    if (pos != null) {
      return await _handleIncomingPosition(
        uid: uid,
        coupleId: coupleId,
        position: pos,
        isReducedPrecision: perm.isReducedAccuracy,
        forcePublish: forcePublish,
      );
    }

    return _lastPublishedSample;
  }

  /// Simulasi sampel lokasi untuk pengujian di simulator atau saat pasangan berada di perangkat yang sama (Mode Lokal).
  Future<LocationSample> publishSimulatedSample({
    required String targetUid,
    required String coupleId,
    required double latitude,
    required double longitude,
    required double accuracyMeters,
    required double speedMps,
    required double headingDegrees,
    required bool isPartnerSimulation,
  }) async {
    final now = DateTime.now();
    final settings = getUserSettingsSync(targetUid);
    final activity = LocationIntelligence.classifyActivity(
      latitude: latitude,
      longitude: longitude,
      horizontalAccuracyMeters: accuracyMeters,
      speedMetersPerSecond: speedMps,
      previousSample: _readLocalLocation(targetUid),
      settings: settings,
    );

    final sample = LocationSample(
      uid: targetUid,
      coupleId: coupleId,
      latitude: latitude,
      longitude: longitude,
      horizontalAccuracyMeters: accuracyMeters,
      speedMetersPerSecond: speedMps,
      headingDegrees: headingDegrees,
      activityEstimate: activity,
      isPrecisionReduced: accuracyMeters > 25,
      isMocked: false,
      recordedAt: now,
      receivedAt: now,
    );

    await _persistSample(sample, isPartner: isPartnerSimulation);
    return sample;
  }

  Future<void> stopAdaptiveTracking({bool disableNativeService = false}) async {
    _streamRetryTimer?.cancel();
    _streamRetryTimer = null;
    await _positionSub?.cancel();
    _positionSub = null;
    await _batteryStateSub?.cancel();
    _batteryStateSub = null;
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    await _pingSub?.cancel();
    _pingSub = null;
    _batteryHeartbeatTimer?.cancel();
    _batteryHeartbeatTimer = null;
    if (disableNativeService) {
      await _stopNativeTrackingService();
    }
  }

  static const MethodChannel _nativeChannel =
      MethodChannel('com.uscompanion.us_app/custom_notification');

  /// Menyinkronkan konfigurasi pengguna & daftar tempat geofence ke Native Android Persistent Service
  /// agar pelacakan lokasi, heartbeat, dan respons ping tetap jalan 24/7 meskipun aplikasi ditutup semalaman.
  static const _kSurpriseModeKey = 'us_surprise_mode_enabled';
  static const _kHistory24hEnabledKey = 'us_history_24h_enabled';
  static const _kShareScreenStatusKey = 'us_share_screen_status';

  bool get isShareScreenStatusEnabled =>
      _prefs.getBool(_kShareScreenStatusKey) ?? true;

  Future<void> setShareScreenStatusEnabled(bool enabled) async {
    await _prefs.setBool(_kShareScreenStatusKey, enabled);
    final uid = _activeTrackingUid;
    final coupleId = _activeTrackingCoupleId;
    if (uid != null && uid.isNotEmpty) {
      final settings = getUserSettingsSync(uid);
      await _syncNativeTrackingConfig(
        uid: uid,
        coupleId: coupleId ?? settings.coupleId ?? '',
        sharingEnabled: settings.sharingEnabled,
      );
    }
  }

  bool get isSurpriseModeEnabled => _prefs.getBool(_kSurpriseModeKey) ?? false;

  Future<void> setSurpriseModeEnabled({
    required String uid,
    String? coupleId,
    required bool enabled,
  }) async {
    await _prefs.setBool(_kSurpriseModeKey, enabled);
    await updateLocationSettings(
      uid: uid,
      coupleId: coupleId,
      sharingEnabled: !enabled,
    );
  }

  bool get isHistory24hEnabled => _prefs.getBool(_kHistory24hEnabledKey) ?? true;

  Future<void> setHistory24hEnabled(bool enabled) async {
    await _prefs.setBool(_kHistory24hEnabledKey, enabled);
    final uid = _activeTrackingUid;
    final coupleId = _activeTrackingCoupleId;
    if (uid != null && uid.isNotEmpty) {
      final settings = getUserSettingsSync(uid);
      await _syncNativeTrackingConfig(
        uid: uid,
        coupleId: coupleId ?? settings.coupleId ?? '',
        sharingEnabled: settings.sharingEnabled,
      );
    }
  }

  Future<TrackingHealthStatus> getTrackingHealthStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      final perm = await checkDevicePermission();
      return TrackingHealthStatus(
        hasLocationPermission: perm.state.isGranted,
        hasBackgroundLocationPermission:
            perm.state == DeviceLocationPermissionState.always,
        isBatteryOptimizationIgnored: true,
        hasNotificationPermission: true,
        isGpsEnabled:
            perm.state != DeviceLocationPermissionState.serviceDisabled,
      );
    }
    try {
      final map = await _nativeChannel
          .invokeMapMethod<String, dynamic>('getTrackingHealthStatus');
      if (map != null) {
        return TrackingHealthStatus(
          hasLocationPermission: map['hasLocationPermission'] as bool? ?? false,
          hasBackgroundLocationPermission:
              map['hasBackgroundLocationPermission'] as bool? ?? false,
          isBatteryOptimizationIgnored:
              map['isBatteryOptimizationIgnored'] as bool? ?? false,
          hasNotificationPermission:
              map['hasNotificationPermission'] as bool? ?? false,
          isGpsEnabled: map['isGpsEnabled'] as bool? ?? false,
          lastRealFixMs: (map['lastRealFixMs'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (_) {}
    final perm = await checkDevicePermission();
    return TrackingHealthStatus(
      hasLocationPermission: perm.state.isGranted,
      hasBackgroundLocationPermission:
          perm.state == DeviceLocationPermissionState.always,
      isBatteryOptimizationIgnored: false,
      hasNotificationPermission: true,
      isGpsEnabled:
          perm.state != DeviceLocationPermissionState.serviceDisabled,
    );
  }

  Future<void> syncHomeWidgetData({
    required String coupleNames,
    required String daysTogether,
    required String partnerPlace,
    required String distanceText,
    String name1 = '',
    String name2 = '',
    bool isMale1 = true,
    String batteryText = '',
    String updatedText = '',
    String subtitleText = '',
    String? avatar1,
    String? avatar2,
    String screenLabel = '',
    bool isScreenOn = false,
    String moodMessage = '',
    String moodSender = '',
    String sinceText = '',
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod('updateCoupleWidget', {
        'coupleNames': coupleNames,
        'name1': name1,
        'name2': name2,
        'isMale1': isMale1,
        'daysTogether': daysTogether,
        'sinceText': sinceText,
        'partnerPlace': partnerPlace,
        'distanceText': distanceText,
        'batteryText': batteryText,
        'updatedText': updatedText,
        'subtitleText': subtitleText,
        'avatar1': avatar1 ?? '',
        'avatar2': avatar2 ?? '',
        'screenLabel': screenLabel,
        'isScreenOn': isScreenOn,
        'moodMessage': moodMessage,
        'moodSender': moodSender,
      });
    } catch (_) {}
  }

  Future<void> _syncNativeTrackingConfig({
    required String uid,
    required String coupleId,
    required bool sharingEnabled,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final placesList = _cachedPlaces
          .map((p) => {
                'name': p.name,
                'latitude': p.latitude,
                'longitude': p.longitude,
                'radiusMeters': p.radiusMeters,
              })
          .toList();
      await _nativeChannel.invokeMethod('syncNativeLocationConfig', {
        'uid': uid,
        'coupleId': coupleId,
        'sharingEnabled': sharingEnabled,
        'history24hEnabled': isHistory24hEnabled,
        'shareScreenStatus': isShareScreenStatusEnabled,
        'placesJson': jsonEncode(placesList),
      });
    } catch (_) {}
  }

  Future<void> _stopNativeTrackingService() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod('stopNativeLocationService');
    } catch (_) {}
  }

  /// Mengambil informasi level baterai (%) dan status pengisian daya secara akurat
  /// menggunakan Android Native BatteryManager (prioritas) atau plugin fallback.
  Future<({int? level, bool isCharging})> _getBatteryStatus() async {
    // 1. Coba lewat Native Android MethodChannel langsung ke BatteryManager
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final result = await _nativeChannel
            .invokeMapMethod<String, dynamic>('getBatteryInfo');
        if (result != null) {
          final level = (result['batteryLevel'] as num?)?.toInt();
          final isCharging = result['isCharging'] as bool? ?? false;
          if (level != null && level >= 0 && level <= 100) {
            return (level: level, isCharging: isCharging);
          }
        }
      } catch (e) {
        SafeLogger.warn(
          'Battery',
          'Native battery info failed, fallback ke plugin: $e',
        );
      }
    }

    // 2. Fallback ke plugin battery_plus
    try {
      final level = await Battery().batteryLevel;
      final state = await Battery().batteryState;
      return (
        level: (level >= 0 && level <= 100) ? level : null,
        isCharging: state == BatteryState.charging,
      );
    } catch (_) {
      return (level: null, isCharging: false);
    }
  }

  /// Memperbarui informasi baterai dan status konektivitas secara langsung ke Firestore
  /// bahkan saat posisi fisik perangkat sedang diam / stasioner (termasuk saat tidur semalaman).
  Future<void> updateBatteryAndConnectivityNow({
    required String uid,
    required String coupleId,
  }) async {
    _startBatteryHeartbeatIfNeeded(uid: uid, coupleId: coupleId);

    final battery = await _getBatteryStatus();
    final batteryLevel = battery.level;
    final isCharging = battery.isCharging;

    String networkType = 'Online';
    String? wifiName;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.contains(ConnectivityResult.wifi)) {
        networkType = 'Wi-Fi';
        try {
          wifiName = await NetworkInfo().getWifiName();
          if (wifiName != null) {
            wifiName = wifiName.replaceAll('"', '').trim();
            if (wifiName.isEmpty || wifiName == '<unknown ssid>') {
              wifiName = null;
            }
          }
        } catch (_) {}
      } else if (connectivity.contains(ConnectivityResult.mobile)) {
        networkType = 'Seluler';
      }
    } catch (_) {}

    var currentSample = _lastPublishedSample ?? _readLocalLocation(uid);

    // 1. Coba ambil dari Firestore jika di memori/lokal belum tersedia
    if (currentSample == null && isFirebaseAvailable) {
      try {
        final doc = await _firestore
            .collection('users')
            .doc(uid)
            .collection('location')
            .doc('current')
            .get();
        if (doc.exists && doc.data() != null) {
          currentSample = LocationSample.fromMap(doc.data()!);
        }
      } catch (e) {
        SafeLogger.warn('Battery', 'Gagal membaca current doc Firestore: $e');
      }
    }

    // 2. Periksa apakah OS memiliki koordinat GPS terbaru atau sampel sudah berusia >= 5 menit (misal stasioner semalaman)
    final isSampleStale = currentSample == null ||
        DateTime.now().difference(currentSample.recordedAt).inMinutes >= 5;
    Position? freshPos;
    try {
      freshPos = await Geolocator.getLastKnownPosition();
      if (isSampleStale) {
        try {
          freshPos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 4),
            ),
          );
        } catch (_) {}
      }
      if (freshPos != null) {
        final age = DateTime.now().difference(freshPos.timestamp);
        final dist = currentSample != null
            ? LocationIntelligence.distanceInMeters(
                currentSample.latitude,
                currentSample.longitude,
                freshPos.latitude,
                freshPos.longitude,
              )
            : double.infinity;
        if (isSampleStale || (age.inMinutes < 15 && dist >= 15.0)) {
          final matchingPlace = LocationIntelligence.findMatchingPlaceName(
            latitude: freshPos.latitude,
            longitude: freshPos.longitude,
            places: _cachedPlaces,
          );
          currentSample = LocationSample(
            uid: uid,
            coupleId: coupleId,
            latitude: freshPos.latitude,
            longitude: freshPos.longitude,
            horizontalAccuracyMeters: freshPos.accuracy,
            speedMetersPerSecond: freshPos.speed >= 0 ? freshPos.speed : null,
            headingDegrees: freshPos.heading >= 0 ? freshPos.heading : null,
            altitudeMeters: freshPos.altitude != 0 ? freshPos.altitude : null,
            activityEstimate: freshPos.speed > 3.5
                ? ActivityEstimate.vehicleLikely
                : (matchingPlace != null
                    ? ActivityEstimate.stationary
                    : (currentSample?.activityEstimate ?? ActivityEstimate.stationary)),
            isPrecisionReduced: freshPos.accuracy > 30,
            isMocked: freshPos.isMocked,
            batteryLevel: batteryLevel,
            isCharging: isCharging,
            networkType: networkType,
            wifiName: wifiName,
            currentPlaceName: matchingPlace,
            recordedAt: DateTime.now(),
            receivedAt: DateTime.now(),
          );
        }
      }
    } catch (_) {}

    // 3. Jika masih null, coba dapatkan posisi GPS cepat (3 detik)
    if (currentSample == null) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 3),
          ),
        );
        currentSample = LocationSample(
          uid: uid,
          coupleId: coupleId,
          latitude: pos.latitude,
          longitude: pos.longitude,
          horizontalAccuracyMeters: pos.accuracy,
          activityEstimate: ActivityEstimate.stationary,
          recordedAt: DateTime.now(),
          receivedAt: DateTime.now(),
        );
      } catch (_) {}
    }

    // Jika belum ada rekaman koordinat sama sekali, jangan tulis sampel palsu Jakarta!
    if (currentSample == null) {
      return;
    }

    final now = DateTime.now();
    final hasBatteryOrNetworkChanged = _lastPublishedSample == null ||
        _lastPublishedSample!.batteryLevel != batteryLevel ||
        _lastPublishedSample!.isCharging != isCharging ||
        _lastPublishedSample!.networkType != networkType ||
        _lastPublishedSample!.wifiName != wifiName;

    final hasLocationChanged = _lastPublishedSample == null ||
        LocationIntelligence.distanceInMeters(
          _lastPublishedSample!.latitude,
          _lastPublishedSample!.longitude,
          currentSample.latitude,
          currentSample.longitude,
        ) >= 15.0 ||
        _lastPublishedSample!.currentPlaceName != currentSample.currentPlaceName;

    // Detak jantung (heartbeat) wajib dipublikasikan minimal setiap 3 menit walaupun HP diam semalaman
    // di charger (baterai 100% tetap & koordinat tetap) agar pasangan tidak pernah tampak Offline / terputus.
    final isHeartbeatDue = _lastPublishedSample == null ||
        now.difference(_lastPublishedSample!.receivedAt).inMinutes >= 3;

    final updated = currentSample.copyWith(
      batteryLevel: batteryLevel,
      isCharging: isCharging,
      networkType: networkType,
      wifiName: wifiName,
      recordedAt: isHeartbeatDue ? now : currentSample.recordedAt,
      receivedAt: now,
    );

    await _saveLocalSample(updated, isPartner: false);

    final settings = getUserSettingsSync(uid);
    if (!settings.sharingEnabled) return;

    if (hasBatteryOrNetworkChanged || hasLocationChanged || isHeartbeatDue) {
      await _publishSampleToFirestore(updated);
      _lastPublishedSample = updated;

      if (hasLocationChanged) {
        unawaited(
          recordStayUpdate(
            uid: uid,
            coupleId: coupleId,
            sample: updated,
            places: _cachedPlaces,
          ),
        );
      }
    }
  }

  Future<LocationSample?> _handleIncomingPosition({
    required String uid,
    required String coupleId,
    required Position position,
    required bool isReducedPrecision,
    required bool forcePublish,
  }) async {
    final settings = getUserSettingsSync(uid);
    final now = DateTime.now();
    final recordedAt = position.timestamp;
    final activity = LocationIntelligence.classifyActivity(
      latitude: position.latitude,
      longitude: position.longitude,
      horizontalAccuracyMeters: position.accuracy,
      speedMetersPerSecond: position.speed,
      previousSample: _lastPublishedSample,
      settings: settings,
      recordedAt: recordedAt,
    );

    final battery = await _getBatteryStatus();
    final batteryLevel = battery.level;
    final isCharging = battery.isCharging;

    String networkType = 'Online';
    String? wifiName;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.contains(ConnectivityResult.wifi)) {
        networkType = 'Wi-Fi';
        try {
          wifiName = await NetworkInfo().getWifiName();
          if (wifiName != null) {
            wifiName = wifiName.replaceAll('"', '').trim();
          }
        } catch (_) {}
      } else if (connectivity.contains(ConnectivityResult.mobile)) {
        networkType = 'Seluler';
      } else if (connectivity.contains(ConnectivityResult.none)) {
        networkType = 'Offline';
      }
    } catch (_) {}

    final matchingPlace = LocationIntelligence.findMatchingPlaceName(
      latitude: position.latitude,
      longitude: position.longitude,
      places: _cachedPlaces,
    );

    // Jika sensor speed hilang/0 namun koordinat nyata berpindah signifikan, hitung kecepatan efektif
    double? effectiveSpeedMps = position.speed >= 0 ? position.speed : null;
    final prevSample = _lastPublishedSample;
    if (prevSample != null && (effectiveSpeedMps == null || effectiveSpeedMps < 0.8)) {
      final elapsedSec = recordedAt.difference(prevSample.recordedAt).inSeconds.abs();
      if (elapsedSec >= 3 && elapsedSec <= 300) {
        final dist = LocationIntelligence.distanceInMeters(
          prevSample.latitude,
          prevSample.longitude,
          position.latitude,
          position.longitude,
        );
        final noiseFloor = position.accuracy * 1.25;
        if (dist >= 18.0 && dist >= noiseFloor) {
          final derived = dist / elapsedSec;
          if (derived <= 55.0) {
            effectiveSpeedMps = derived;
          }
        }
      }
    }

    // Jika pengguna berada di dalam tempat tersimpan (Kost, Rumah, Kampus) atau terhubung Wi-Fi
    // dan tidak sedang melaju di kendaraan (kecepatan < 4.2 m/s / 15 km/jam), maka pengguna diam di tempat.
    final bool isPlaceStationary =
        (matchingPlace != null || networkType == 'Wi-Fi') &&
            ((effectiveSpeedMps ?? 0.0) < 4.2);
    final effectiveActivity = isPlaceStationary
        ? (matchingPlace?.toLowerCase().contains('rumah') == true
            ? ActivityEstimate.atHome
            : ActivityEstimate.stationary)
        : activity;

    final candidate = LocationSample(
      uid: uid,
      coupleId: coupleId,
      latitude: position.latitude,
      longitude: position.longitude,
      horizontalAccuracyMeters: position.accuracy,
      speedMetersPerSecond: effectiveSpeedMps,
      headingDegrees: position.heading >= 0 ? position.heading : null,
      altitudeMeters: position.altitude != 0 ? position.altitude : null,
      activityEstimate: effectiveActivity,
      isPrecisionReduced: isReducedPrecision,
      isMocked: position.isMocked,
      batteryLevel: batteryLevel,
      isCharging: isCharging,
      networkType: networkType,
      wifiName: wifiName,
      currentPlaceName: matchingPlace,
      recordedAt: recordedAt,
      receivedAt: now,
    );

    // 1. Simpan di cache lokal & stream seketika agar UI perangkat sendiri responsif seketika
    await _saveLocalSample(candidate, isPartner: false);

    if (!settings.sharingEnabled) {
      return candidate;
    }

    // 2. Evaluasi apakah sampel layak dipublikasikan ke Firestore (gerakan nyata / heartbeat)
    final shouldPublish =
        forcePublish ||
        _lastPublishedSample == null ||
        LocationIntelligence.shouldPublishSample(
          candidate: candidate,
          lastPublished: _lastPublishedSample,
          isForegroundMapOpen: _isForegroundMapOpen,
          isLowBatteryMode: _isLowBatteryMode,
        );

    if (!shouldPublish) {
      return candidate;
    }

    // 3. Publikasikan ke Firestore saat ada pergerakan nyata atau heartbeat waktu
    await _publishSampleToFirestore(candidate);
    _lastPublishedSample = candidate;

    // Catat / perbarui sesi singgah 24 jam (stay history)
    unawaited(
      recordStayUpdate(
        uid: uid,
        coupleId: coupleId,
        sample: candidate,
        places: _cachedPlaces,
      ),
    );

    return candidate;
  }

  Future<void> _saveLocalSample(
    LocationSample sample, {
    required bool isPartner,
  }) async {
    if (!sample.isValidSample) return;
    await _prefs.setString(
      '$_kLocalLocCurrentPrefix${sample.uid}',
      jsonEncode(sample.toMap()),
    );

    if (isPartner) {
      _localPartnerLocationController.add(sample);
    } else {
      _localMyLocationController.add(sample);
    }
  }

  Future<void> _publishSampleToFirestore(LocationSample sample) async {
    if (!sample.isValidSample) return;
    if (!isFirebaseAvailable) return;
    _sessionWriteCount++;
    try {
      await _firestore
          .collection('users')
          .doc(sample.uid)
          .collection('location')
          .doc('current')
          .set({
            'uid': sample.uid,
            'coupleId': sample.coupleId,
            'latitude': sample.latitude,
            'longitude': sample.longitude,
            'horizontalAccuracyMeters': sample.horizontalAccuracyMeters,
            'speedMetersPerSecond': sample.speedMetersPerSecond,
            'headingDegrees': sample.headingDegrees,
            'altitudeMeters': sample.altitudeMeters,
            'activityEstimate': sample.activityEstimate.value,
            'isPrecisionReduced': sample.isPrecisionReduced,
            'isMocked': sample.isMocked,
            'batteryLevel': sample.batteryLevel,
            'isCharging': sample.isCharging,
            'networkType': sample.networkType,
            'wifiName': sample.wifiName,
            'currentPlaceName': sample.currentPlaceName,
            'recordedAt': Timestamp.fromDate(sample.recordedAt),
            'receivedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    } catch (e) {
      SafeLogger.warn('LocationPublish', 'Gagal mempublikasikan sampel ke Firestore: $e');
    }
  }

  Future<void> _persistSample(
    LocationSample sample, {
    required bool isPartner,
  }) async {
    await _saveLocalSample(sample, isPartner: isPartner);
    if (!isPartner) {
      await _publishSampleToFirestore(sample);
    }
  }

  LocationSample? _readLocalLocation(String uid) {
    final raw = _prefs.getString('$_kLocalLocCurrentPrefix$uid');
    if (raw == null || raw.isEmpty) return null;
    try {
      return LocationSample.fromMap(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  /// Memantau daftar tempat penting tersimpan / geofence bersama (`couples/{coupleId}/places`).
  Stream<List<SavedPlace>> watchSavedPlaces(String? coupleId) {
    if (coupleId == null || coupleId.isEmpty) {
      return Stream.value(const []);
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('places')
          .snapshots()
          .map((snapshot) {
            final places = snapshot.docs
                .map((d) => SavedPlace.fromMap(d.data(), d.id))
                .toList();
            _cachedPlaces = places;
            _prefs.setString(
              '$_kLocalPlacesPrefix$coupleId',
              jsonEncode(places.map((p) => p.toMap()).toList()),
            );
            final activeUid = _activeTrackingUid;
            if (activeUid != null && activeUid.isNotEmpty) {
              final settings = getUserSettingsSync(activeUid);
              if (settings.sharingEnabled) {
                unawaited(
                  _syncNativeTrackingConfig(
                    uid: activeUid,
                    coupleId: coupleId,
                    sharingEnabled: true,
                  ),
                );
              }
            }
            return places;
          });
    }

    final cached = _readLocalPlaces(coupleId);
    _cachedPlaces = cached;
    return Stream.value(cached);
  }

  /// Menambahkan atau memperbarui tempat geofence bersama
  Future<void> saveSavedPlace({
    required String coupleId,
    required SavedPlace place,
  }) async {
    final placeDocId = place.id.isNotEmpty ? place.id : const Uuid().v4();
    final updated = SavedPlace(
      id: placeDocId,
      name: place.name,
      latitude: place.latitude,
      longitude: place.longitude,
      radiusMeters: place.radiusMeters,
      iconName: place.iconName,
      createdByUid: place.createdByUid,
      createdAt: place.createdAt,
    );

    if (isFirebaseAvailable) {
      await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('places')
          .doc(placeDocId)
          .set({
            'placeId': placeDocId,
            'name': updated.name,
            'latitude': updated.latitude,
            'longitude': updated.longitude,
            'radiusMeters': updated.radiusMeters,
            'iconName': updated.iconName,
            'createdByUid': updated.createdByUid,
            'createdAt': Timestamp.fromDate(updated.createdAt),
            'updatedAt': FieldValue.serverTimestamp(),
          });
    }

    final localList = _readLocalPlaces(coupleId)
        .where((p) => p.id != placeDocId)
        .toList();
    localList.add(updated);
    _cachedPlaces = localList;
    await _prefs.setString(
      '$_kLocalPlacesPrefix$coupleId',
      jsonEncode(localList.map((p) => p.toMap()).toList()),
    );
  }

  /// Menghapus tempat geofence bersama
  Future<void> deleteSavedPlace({
    required String coupleId,
    required String placeId,
  }) async {
    if (isFirebaseAvailable) {
      await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('places')
          .doc(placeId)
          .delete();
    }

    final localList = _readLocalPlaces(coupleId)
        .where((p) => p.id != placeId)
        .toList();
    _cachedPlaces = localList;
    await _prefs.setString(
      '$_kLocalPlacesPrefix$coupleId',
      jsonEncode(localList.map((p) => p.toMap()).toList()),
    );
  }

  List<SavedPlace> _readLocalPlaces(String coupleId) {
    final raw = _prefs.getString('$_kLocalPlacesPrefix$coupleId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map(
            (m) => SavedPlace.fromMap(
              Map<String, dynamic>.from(m as Map),
              m['placeId'] as String? ?? '',
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  static const _kLocalStayHistoryPrefix = 'us_stay_history_';

  /// Memantau riwayat singgah lokasi 24 jam pasangan (`couples/{coupleId}/stayHistory`).
  /// Menggunakan pola offline-first dengan `async*`: langsung menyajikan cache lokal,
  /// menyinkronkan dengan Firestore jika tersedia, dan menangkap error akses/izin secara elegan.
  Stream<List<LocationStay>> watch24hStayHistory({
    required String? coupleId,
    required String? uid,
  }) async* {
    if (coupleId == null || coupleId.isEmpty || uid == null || uid.isEmpty) {
      yield const [];
      return;
    }

    final cutoff = DateTime.now().subtract(const Duration(hours: 24));

    // 1. Langsung sajikan cache lokal agar UI tidak pernah blank/error
    final initialLocal = _readLocalStayHistory(coupleId, uid, cutoff);
    yield mergeConsecutiveStays(initialLocal);

    // 2. Jika Firebase aktif, dengarkan perubahan Firestore dengan penanganan error tangguh
    if (isFirebaseAvailable) {
      try {
        final stream = _firestore
            .collection('couples')
            .doc(coupleId)
            .collection('stayHistory')
            .where('uid', isEqualTo: uid)
            .snapshots();

        await for (final snapshot in stream) {
          try {
            final list = snapshot.docs
                .map((d) => LocationStay.fromMap(d.data(), d.id))
                .where((s) => s.arrivedAt.isAfter(cutoff) || s.isOngoing)
                .toList()
              ..sort((a, b) => b.arrivedAt.compareTo(a.arrivedAt));

            if (list.isNotEmpty) {
              _prefs.setString(
                '$_kLocalStayHistoryPrefix${coupleId}_$uid',
                jsonEncode(list.map((s) => s.toMap()).toList()),
              );
              yield mergeConsecutiveStays(list);
            } else {
              // Jika di Firestore belum ada data singgah, tetap sajikan data lokal yang ada
              final local = _readLocalStayHistory(coupleId, uid, cutoff);
              yield mergeConsecutiveStays(local);
            }

            unawaited(
              _pruneExpiredStays(
                coupleId: coupleId,
                uid: uid,
                cutoff: cutoff,
              ),
            );
          } catch (_) {
            yield _readLocalStayHistory(coupleId, uid, cutoff);
          }
        }
      } catch (err) {
        // Jika Security Rules di Firebase Console belum dideploy atau dibatasi izinnya,
        // tangkap error dengan aman dan tetap sajikan data lokal tanpa memutus aliran data atau crash.
        SafeLogger.warn(
          'LocationHistory',
          'Sinkronisasi stayHistory Firestore dibatasi/gagal ($err). Menggunakan data lokal.',
        );
        yield _readLocalStayHistory(coupleId, uid, cutoff);
      }
    }
  }

  /// Menggabungkan singgah berurutan di tempat yang sama (nama sama & < 150 m) menjadi satu,
  /// sehingga catatan ganda lama tidak tampil sebagai spam. Input harus urut terbaru dulu.
  static List<LocationStay> mergeConsecutiveStays(List<LocationStay> stays) {
    final result = <LocationStay>[];
    for (final s in stays) {
      if (result.isNotEmpty) {
        final newer = result.last;
        final samePlace = newer.placeName == s.placeName &&
            LocationIntelligence.distanceInMeters(
                  newer.latitude,
                  newer.longitude,
                  s.latitude,
                  s.longitude,
                ) <
                150.0;
        if (samePlace) {
          result[result.length - 1] = newer.copyWith(arrivedAt: s.arrivedAt);
          continue;
        }
      }
      result.add(s);
    }
    return result;
  }

  /// Otomatis menghapus entri singgah yang sudah lewat dari 24 jam dari database
  Future<void> _pruneExpiredStays({
    required String coupleId,
    required String uid,
    required DateTime cutoff,
  }) async {
    if (!isFirebaseAvailable) return;
    try {
      final oldDocs = await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('stayHistory')
          .where('uid', isEqualTo: uid)
          .get();

      final toDelete = oldDocs.docs.where((d) {
        final data = d.data();
        final rawArrivedAt = data['arrivedAt'];
        if (rawArrivedAt is Timestamp) {
          final arrivedDate = rawArrivedAt.toDate();
          final isExpired = arrivedDate.isBefore(cutoff);
          final hasDeparted = data['departedAt'] != null;
          return isExpired && hasDeparted;
        }
        return false;
      }).toList();

      if (toDelete.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in toDelete) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    } catch (_) {}
  }

  final Map<String, Future<void>> _stayLocks = {};
  final Set<String> _staySyncedKeys = {};
  final Map<String, ({double lat, double lon, DateTime since})> _pendingStayMove =
      {};

  /// Mencatat atau memperbarui sesi singgah (*stay history*) saat lokasi diperbarui.
  /// Diserialkan per pengguna agar pemanggilan bersamaan tidak membuat entri ganda.
  Future<void> recordStayUpdate({
    required String uid,
    required String coupleId,
    required LocationSample sample,
    required List<SavedPlace> places,
  }) async {
    final key = '${coupleId}_$uid';
    final prev = _stayLocks[key];
    final completer = Completer<void>();
    _stayLocks[key] = completer.future;
    try {
      if (prev != null) await prev;
      await _recordStayUpdateLocked(
        uid: uid,
        coupleId: coupleId,
        sample: sample,
        places: places,
      );
    } catch (e) {
      SafeLogger.warn('StayHistory', 'recordStayUpdate gagal: $e');
    } finally {
      completer.complete();
      if (identical(_stayLocks[key], completer.future)) {
        _stayLocks.remove(key);
      }
    }
  }

  /// Sinkronisasi sekali per sesi: memuat singgah dari Firestore ke cache lokal dan
  /// menutup singgah "berjalan" ganda (sisa spam) sehingga hanya satu yang aktif.
  Future<void> _syncOngoingStays(String coupleId, String uid) async {
    final key = '${coupleId}_$uid';
    if (_staySyncedKeys.contains(key)) return;
    if (!isFirebaseAvailable) {
      _staySyncedKeys.add(key);
      return;
    }
    try {
      final snap = await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('stayHistory')
          .where('uid', isEqualTo: uid)
          .get();
      final stays = snap.docs
          .map((d) => LocationStay.fromMap(d.data(), d.id))
          .toList()
        ..sort((a, b) => b.arrivedAt.compareTo(a.arrivedAt));

      var seenOngoing = false;
      for (var i = 0; i < stays.length; i++) {
        final s = stays[i];
        if (!s.isOngoing) continue;
        if (!seenOngoing) {
          seenOngoing = true;
          continue;
        }
        final closed = s.copyWith(departedAt: s.updatedAt);
        stays[i] = closed;
        try {
          await _firestore
              .collection('couples')
              .doc(coupleId)
              .collection('stayHistory')
              .doc(s.id)
              .update({'departedAt': Timestamp.fromDate(closed.departedAt!)});
        } catch (_) {}
      }

      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      final fresh =
          stays.where((s) => s.arrivedAt.isAfter(cutoff) || s.isOngoing).toList();
      await _prefs.setString(
        '$_kLocalStayHistoryPrefix${coupleId}_$uid',
        jsonEncode(fresh.map((s) => s.toMap()).toList()),
      );
      _staySyncedKeys.add(key);
    } catch (e) {
      SafeLogger.warn('StayHistory', 'Sinkronisasi singgah gagal: $e');
    }
  }

  Future<void> _recordStayUpdateLocked({
    required String uid,
    required String coupleId,
    required LocationSample sample,
    required List<SavedPlace> places,
  }) async {
    if (!sample.isValidSample || !isHistory24hEnabled) return;

    final key = '${coupleId}_$uid';
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(hours: 24));

    await _syncOngoingStays(coupleId, uid);

    final currentStays = _readLocalStayHistory(coupleId, uid, cutoff);
    final activeStay = currentStays.where((s) => s.isOngoing).firstOrNull;

    final matchingPlace = LocationIntelligence.findMatchingPlace(
      latitude: sample.latitude,
      longitude: sample.longitude,
      places: places,
    );

    final isInTransit = sample.isMoving || (sample.speedMetersPerSecond ?? 0.0) > 1.8;

    DateTime arrivalTime = sample.recordedAt;
    DateTime departureTime = now;

    if (activeStay != null) {
      // Terlalu tidak presisi untuk memutuskan berpindah: abaikan sampel ini.
      if (sample.horizontalAccuracyMeters > 100) return;

      final dist = LocationIntelligence.distanceInMeters(
        sample.latitude,
        sample.longitude,
        activeStay.latitude,
        activeStay.longitude,
      );
      final sameRadius = math.max(100.0, sample.horizontalAccuracyMeters * 2);
      final isSamePlace =
          (matchingPlace != null && activeStay.placeName == matchingPlace.name) ||
              dist < sameRadius;

      if (isSamePlace) {
        // Tetap di tempat yang sama: JANGAN buat catatan baru, cukup segarkan updatedAt.
        _pendingStayMove.remove(key);
        if (now.difference(activeStay.updatedAt).inMinutes >= 3) {
          _updateLocalStay(coupleId, uid, activeStay.copyWith(updatedAt: now));
          if (isFirebaseAvailable) {
            try {
              await _firestore
                  .collection('couples')
                  .doc(coupleId)
                  .collection('stayHistory')
                  .doc(activeStay.id)
                  .update({'updatedAt': Timestamp.fromDate(now)});
            } catch (_) {}
          }
        }
        return;
      }

      // Sedang di perjalanan: tunggu sampai benar-benar berhenti di tempat baru.
      if (isInTransit) {
        _pendingStayMove.remove(key);
        return;
      }

      // Konfirmasi berpindah: harus stabil di tempat baru beberapa saat (anti GPS melompat).
      final pending = _pendingStayMove[key];
      if (pending == null ||
          LocationIntelligence.distanceInMeters(
                pending.lat,
                pending.lon,
                sample.latitude,
                sample.longitude,
              ) >
              100) {
        _pendingStayMove[key] = (
          lat: sample.latitude,
          lon: sample.longitude,
          since: now,
        );
      }
      final anchor = _pendingStayMove[key]!;
      // Tempat tersimpan (Kost/Kampus): langsung sah. Tempat lain: harus stabil >= 2 menit.
      if (matchingPlace == null &&
          now.difference(anchor.since) < const Duration(seconds: 120)) {
        return;
      }

      arrivalTime = anchor.since;
      departureTime = anchor.since;
      _pendingStayMove.remove(key);

      // Tutup singgah sebelumnya.
      final closedStay = activeStay.copyWith(
        departedAt: departureTime,
        updatedAt: now,
      );
      _updateLocalStay(coupleId, uid, closedStay);
      if (isFirebaseAvailable) {
        try {
          await _firestore
              .collection('couples')
              .doc(coupleId)
              .collection('stayHistory')
              .doc(activeStay.id)
              .update({
                'departedAt': Timestamp.fromDate(departureTime),
                'updatedAt': Timestamp.fromDate(now),
              });
        } catch (_) {}
      }
    } else if (isInTransit) {
      // Belum ada singgah & masih melaju: jangan catat sebagai singgah.
      return;
    }

    // Buat sesi singgah baru
    String detailedAddress =
        await _reverseGeocodeAddress(sample.latitude, sample.longitude);
    if (detailedAddress.isEmpty) {
      detailedAddress = matchingPlace != null
          ? 'Area ${matchingPlace.name}'
          : '${sample.latitude.toStringAsFixed(4)}, ${sample.longitude.toStringAsFixed(4)}';
    }

    String placeDisplayName;
    if (matchingPlace != null) {
      placeDisplayName = matchingPlace.name;
    } else if (sample.currentPlaceName != null &&
        sample.currentPlaceName!.trim().isNotEmpty) {
      placeDisplayName = sample.currentPlaceName!;
    } else if (detailedAddress.isNotEmpty && detailedAddress.contains(',')) {
      final firstPart = detailedAddress.split(',').first.trim();
      placeDisplayName =
          firstPart.length > 50 ? firstPart.substring(0, 50).trim() : firstPart;
    } else if (detailedAddress.isNotEmpty &&
        !detailedAddress.startsWith('-') &&
        !detailedAddress.startsWith('Area')) {
      placeDisplayName = detailedAddress.length > 50
          ? detailedAddress.substring(0, 50).trim()
          : detailedAddress;
    } else {
      placeDisplayName = 'Lokasi Terpantau';
    }

    if (detailedAddress.length > 250) {
      detailedAddress = detailedAddress.substring(0, 250).trim();
    }
    if (placeDisplayName.length > 80) {
      placeDisplayName = placeDisplayName.substring(0, 80).trim();
    }

    final newStayId = const Uuid().v4();
    final newStay = LocationStay(
      id: newStayId,
      uid: uid,
      placeName: placeDisplayName,
      fullAddress: detailedAddress,
      latitude: sample.latitude,
      longitude: sample.longitude,
      status: 'tinggal',
      arrivedAt: arrivalTime,
      departedAt: null,
      createdAt: now,
      updatedAt: now,
    );

    // Simpan lokal DULU agar pemanggilan berikutnya langsung melihat singgah aktif.
    _appendLocalStay(coupleId, uid, newStay);

    if (isFirebaseAvailable) {
      try {
        await _firestore
            .collection('couples')
            .doc(coupleId)
            .collection('stayHistory')
            .doc(newStayId)
            .set({
              'stayId': newStayId,
              'uid': uid,
              'placeName': newStay.placeName,
              'fullAddress': newStay.fullAddress,
              'latitude': newStay.latitude,
              'longitude': newStay.longitude,
              'status': newStay.status,
              'arrivedAt': Timestamp.fromDate(newStay.arrivedAt),
              'departedAt': null,
              'createdAt': Timestamp.fromDate(newStay.createdAt),
              'updatedAt': Timestamp.fromDate(newStay.updatedAt),
            });
      } catch (e) {
        SafeLogger.warn('StayHistory', 'Gagal menulis stay ke Firestore: $e');
      }
    }
  }

  Future<String> _reverseGeocodeAddress(double lat, double lon) async {
    if (kIsWeb) return '';
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 3);
      final req = await client.getUrl(
        Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&zoom=18&addressdetails=1',
        ),
      );
      req.headers.set('User-Agent', 'UsApp/1.0 (com.uscompanion.us_app)');
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final displayName = data['display_name'] as String?;
        if (displayName != null && displayName.isNotEmpty) {
          return displayName;
        }
      }
    } catch (_) {}
    return '';
  }

  List<LocationStay> _readLocalStayHistory(
    String coupleId,
    String uid,
    DateTime cutoff,
  ) {
    final raw = _prefs.getString('$_kLocalStayHistoryPrefix${coupleId}_$uid');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map(
            (m) => LocationStay.fromMap(
              Map<String, dynamic>.from(m as Map),
              m['stayId'] as String? ?? '',
            ),
          )
          .where((s) => s.arrivedAt.isAfter(cutoff) || s.isOngoing)
          .toList()
        ..sort((a, b) => b.arrivedAt.compareTo(a.arrivedAt));
    } catch (_) {
      return [];
    }
  }

  void _updateLocalStay(String coupleId, String uid, LocationStay updatedStay) {
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    final current = _readLocalStayHistory(coupleId, uid, cutoff);
    final idx = current.indexWhere((s) => s.id == updatedStay.id);
    if (idx != -1) {
      current[idx] = updatedStay;
    } else {
      current.insert(0, updatedStay);
    }
    _prefs.setString(
      '$_kLocalStayHistoryPrefix${coupleId}_$uid',
      jsonEncode(current.map((s) => s.toMap()).toList()),
    );
  }

  void _appendLocalStay(String coupleId, String uid, LocationStay stay) {
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    final current = _readLocalStayHistory(coupleId, uid, cutoff)
        .where((s) => s.id != stay.id)
        .toList();
    current.insert(0, stay);
    _prefs.setString(
      '$_kLocalStayHistoryPrefix${coupleId}_$uid',
      jsonEncode(current.map((s) => s.toMap()).toList()),
    );
  }

  static const _kLastPartnerPlacePrefix = 'us_last_place_';
  static const _kGeofenceAlertsEnabledKey = 'us_geofence_alerts_enabled';

  bool get isGeofenceAlertsEnabled =>
      _prefs.getBool(_kGeofenceAlertsEnabledKey) ?? true;

  Future<void> setGeofenceAlertsEnabled(bool enabled) async {
    await _prefs.setBool(_kGeofenceAlertsEnabledKey, enabled);
  }

  /// Mengevaluasi transisi geofence pasangan (Masuk/Sampai atau Keluar/Meninggalkan).
  /// Dilengkapi hysteresis buffer (+25 meter) dan filter akurasi GPS untuk mencegah spam notifikasi.
  Future<void> checkPartnerGeofenceTransition({
    required String partnerUid,
    required String partnerName,
    required LocationSample? sample,
    required List<SavedPlace> places,
  }) async {
    if (sample == null || places.isEmpty) return;
    if (!isGeofenceAlertsEnabled) return;

    // Filter akurasi GPS: Jangan trigger jika akurasi GPS terlalu buruk (> 80 meter)
    // untuk mencegah lonjakan titik sesaat akibat GPS glitch.
    if (sample.horizontalAccuracyMeters > 80.0) return;

    // Cari tempat geofence yang paling cocok saat ini dengan algoritma disambiguasi presisi
    final matchedPlace = LocationIntelligence.findMatchingPlace(
      latitude: sample.latitude,
      longitude: sample.longitude,
      places: places,
    );

    final lastPlaceIdKey = '$_kLastPartnerPlacePrefix${partnerUid}_id';
    final lastPlaceNameKey = '$_kLastPartnerPlacePrefix${partnerUid}_name';
    final lastPlaceId = _prefs.getString(lastPlaceIdKey);
    final lastPlaceName = _prefs.getString(lastPlaceNameKey);

    // Kasus 1: Belum pernah ada state tersimpan (Inisialisasi awal saat login/pertama kali)
    if (!_prefs.containsKey(lastPlaceIdKey)) {
      if (matchedPlace != null) {
        await _prefs.setString(lastPlaceIdKey, matchedPlace.id);
        await _prefs.setString(lastPlaceNameKey, matchedPlace.name);
      } else {
        await _prefs.setString(lastPlaceIdKey, '');
        await _prefs.setString(lastPlaceNameKey, '');
      }
      return;
    }

    // Kasus 2: Pasangan saat ini berada di dalam salah satu tempat geofence
    if (matchedPlace != null) {
      if (lastPlaceId != matchedPlace.id) {
        // TRANSISI: Sampai di tempat baru!
        await _prefs.setString(lastPlaceIdKey, matchedPlace.id);
        await _prefs.setString(lastPlaceNameKey, matchedPlace.name);

        final emoji = LocalReminderService.getIconEmojiForPlace(matchedPlace.name);
        await LocalReminderService.showGeofenceAlertNotification(
          partnerName: partnerName,
          placeName: matchedPlace.name,
          isArriving: true,
          iconEmoji: emoji,
        );
      }
    } else {
      // Kasus 3: Pasangan saat ini berada di luar seluruh tempat geofence
      if (lastPlaceId != null &&
          lastPlaceId.isNotEmpty &&
          lastPlaceName != null &&
          lastPlaceName.isNotEmpty) {
        // Cek Hysteresis buffer: Pastikan jarak benar-benar melebihi radius + toleransi 25 meter
        // agar tidak terjadi spam fluktuasi GPS saat beraktivitas di dekat batas radius.
        final previousPlace = places.where((p) => p.id == lastPlaceId).firstOrNull;
        if (previousPlace != null) {
          final dist = LocationIntelligence.distanceInMeters(
            sample.latitude,
            sample.longitude,
            previousPlace.latitude,
            previousPlace.longitude,
          );
          if (dist <= (previousPlace.radiusMeters + 25.0)) {
            // Masih di dalam zona batas toleransi fluktuasi GPS, jangan kirim notifikasi keluar dulu
            return;
          }
        }

        // TRANSISI: Meninggalkan tempat!
        await _prefs.setString(lastPlaceIdKey, '');
        await _prefs.setString(lastPlaceNameKey, '');

        final emoji = LocalReminderService.getIconEmojiForPlace(lastPlaceName);
        await LocalReminderService.showGeofenceAlertNotification(
          partnerName: partnerName,
          placeName: lastPlaceName,
          isArriving: false,
          iconEmoji: emoji,
        );
      }
    }

    // Kasus 4: Notifikasi saat pasangan mulai bergerak / sedang di jalan (anti-spam cooldown 15 menit)
    final movingKey = 'us_last_partner_moving_$partnerUid';
    final movingNotifMsKey = 'us_last_partner_moving_notif_ms_$partnerUid';
    final wasMoving = _prefs.getBool(movingKey) ?? false;
    final isNowMoving = sample.isMoving;
    await _prefs.setBool(movingKey, isNowMoving);

    if (!wasMoving && isNowMoving && matchedPlace == null) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final lastNotifMs = _prefs.getInt(movingNotifMsKey) ?? 0;
      if (nowMs - lastNotifMs >= 15 * 60 * 1000) {
        await _prefs.setInt(movingNotifMsKey, nowMs);
        final speedKmh = sample.validSpeedKmh?.round();
        final isVehicle = sample.isVehicleMoving;
        final title = isVehicle
            ? '🛵 $partnerName sedang di jalan'
            : '🚶 $partnerName sedang berjalan';
        final body = (speedKmh != null && speedKmh >= 4)
            ? '$partnerName terpantau bergerak sekitar $speedKmh km/jam.'
            : '$partnerName sedang dalam perjalanan.';
        await LocalReminderService.showPartnerActivityNotification(
          id: 3100 + (partnerUid.hashCode.abs() % 500),
          title: title,
          body: body,
          subText: 'Us • Perjalanan',
        );
      }
    }
  }

  /// Membuka Google Street View 360° Panorama langsung di aplikasi Google Maps / Browser eksternal
  Future<bool> openStreetView({
    required double latitude,
    required double longitude,
  }) async {
    // 1. Pada platform Android, prioritaskan native intent untuk membuka aplikasi Google Maps langsung
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _nativeChannel.invokeMethod<bool>('openStreetView', {
          'latitude': latitude,
          'longitude': longitude,
        });
        if (ok == true) return true;
      } catch (e) {
        SafeLogger.warn('StreetView', 'Native intent openStreetView gagal, mencoba fallback: $e');
      }
    }

    // 2. Coba skema native google.streetview
    final streetViewUri = Uri.parse(
      'google.streetview:cbll=$latitude,$longitude',
    );
    try {
      if (await canLaunchUrl(streetViewUri)) {
        final ok = await launchUrl(
          streetViewUri,
          mode: LaunchMode.externalApplication,
        );
        if (ok) return true;
      }
    } catch (_) {}

    // 3. Buka URL resmi Google Street View Panorama langsung secara eksternal (aplikasi Maps / Browser luar)
    final panoUrl = Uri.parse(
      'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=$latitude,$longitude',
    );
    try {
      final ok = await launchUrl(
        panoUrl,
        mode: LaunchMode.externalApplication,
      );
      if (ok) return true;
    } catch (_) {}

    // 4. Fallback ke pencarian Google Maps eksternal
    final mapsUrl = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude',
    );
    try {
      return await launchUrl(
        mapsUrl,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}

    return false;
  }

  /// Membuka aplikasi Google Maps untuk navigasi atau melihat detail lokasi
  Future<bool> openGoogleMaps({
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    final encodedLabel = Uri.encodeComponent(label);
    final geoUri = Uri.parse(
      'geo:$latitude,$longitude?q=$latitude,$longitude($encodedLabel)',
    );
    try {
      if (await canLaunchUrl(geoUri)) {
        final ok = await launchUrl(
          geoUri,
          mode: LaunchMode.externalApplication,
        );
        if (ok) return true;
      }
    } catch (_) {}

    final mapsUrl = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude',
    );
    try {
      final ok = await launchUrl(
        mapsUrl,
        mode: LaunchMode.externalApplication,
      );
      if (ok) return true;
    } catch (_) {}

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _nativeChannel.invokeMethod<bool>('openGoogleMaps', {
          'latitude': latitude,
          'longitude': longitude,
          'label': label,
        });
        return ok ?? false;
      } catch (e) {
        SafeLogger.warn('GoogleMaps', 'Gagal memanggil native Google Maps: $e');
      }
    }

    return false;
  }

  DeviceLocationPermissionState _mapPermission(LocationPermission perm) {
    switch (perm) {
      case LocationPermission.always:
        return DeviceLocationPermissionState.always;
      case LocationPermission.whileInUse:
        return DeviceLocationPermissionState.whileInUse;
      case LocationPermission.deniedForever:
        return DeviceLocationPermissionState.deniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return DeviceLocationPermissionState.denied;
    }
  }
}

final locationRepositoryProvider = Provider<LocationRepository>((ref) {
  final config = ref.watch(appBackendConfigProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  return LocationRepository(
    isFirebaseAvailable: config.isFirebaseAvailable,
    prefs: prefs,
  );
});

final savedPlacesStreamProvider = StreamProvider<List<SavedPlace>>((ref) {
  final coupleAsync = ref.watch(activeCoupleStreamProvider);
  final couple = coupleAsync.value;
  final repo = ref.watch(locationRepositoryProvider);
  return repo.watchSavedPlaces(couple?.coupleId);
});

final myLocationSettingsStreamProvider = StreamProvider<UserLocationSettings>((
  ref,
) {
  final userAsync = ref.watch(currentUserStreamProvider);
  final uid = userAsync.value?.uid;
  final repo = ref.watch(locationRepositoryProvider);
  return repo.watchUserSettings(uid);
});

final myLocationStreamProvider = StreamProvider<LocationSample?>((ref) {
  final userAsync = ref.watch(currentUserStreamProvider);
  final uid = userAsync.value?.uid;
  final repo = ref.watch(locationRepositoryProvider);
  return repo.watchMyLocation(uid);
});

final partnerLocationStreamProvider = StreamProvider<LocationSample?>((ref) {
  final userAsync = ref.watch(currentUserStreamProvider);
  final coupleAsync = ref.watch(activeCoupleStreamProvider);
  final myUid = userAsync.value?.uid;
  final couple = coupleAsync.value;
  final partnerUid = myUid != null ? couple?.partnerUidOf(myUid) : null;
  final repo = ref.watch(locationRepositoryProvider);
  return repo.watchPartnerLocation(partnerUid);
});

final partnerLocationSettingsStreamProvider =
    StreamProvider<UserLocationSettings>((ref) {
      final userAsync = ref.watch(currentUserStreamProvider);
      final coupleAsync = ref.watch(activeCoupleStreamProvider);
      final myUid = userAsync.value?.uid;
      final couple = coupleAsync.value;
      final partnerUid = myUid != null ? couple?.partnerUidOf(myUid) : null;
      final repo = ref.watch(locationRepositoryProvider);
      return repo.watchUserSettings(partnerUid);
    });
