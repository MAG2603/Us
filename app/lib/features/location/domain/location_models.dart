import 'dart:math' as math;

/// Tingkat kesegaran lokasi berdasarkan selisih waktu sejak sampel diambil (`recordedAt`).
/// Sesuai PRD Section 7.4:
/// - Fresh: <= 30 detik
/// - Delayed: 31 - 120 detik
/// - Stale: > 120 detik
/// - Unavailable: tidak ada sampel atau berbagi lokasi dimatikan
enum LocationFreshness {
  fresh('Baru Saja'),
  delayed('Tertunda'),
  stale('Kedaluwarsa'),
  unavailable('Tidak Tersedia');

  final String label;
  const LocationFreshness(this.label);

  static LocationFreshness evaluate(
    DateTime? recordedAt, {
    required bool sharingEnabled,
    DateTime? now,
  }) {
    if (!sharingEnabled || recordedAt == null) {
      return LocationFreshness.unavailable;
    }
    final current = now ?? DateTime.now();
    final ageSeconds = current.difference(recordedAt).inSeconds;
    if (ageSeconds <= 30) {
      return LocationFreshness.fresh;
    }
    if (ageSeconds <= 120) {
      return LocationFreshness.delayed;
    }
    return LocationFreshness.stale;
  }
}

/// Klasifikasi kualitas akurasi horizontal sesuai PRD Section 5.2.2.
enum AccuracyQuality {
  excellent('Sangat Akurat (≤5m)'),
  good('Akurasi Baik (≤15m)'),
  approximate('Perkiraan (≤50m)'),
  poor('Akurasi Rendah (>50m)'),
  unknown('Akurasi Tidak Diketahui');

  final String label;
  const AccuracyQuality(this.label);

  static AccuracyQuality evaluate(double? accuracyMeters) {
    if (accuracyMeters == null ||
        accuracyMeters.isNaN ||
        accuracyMeters.isInfinite ||
        accuracyMeters < 0) {
      return AccuracyQuality.unknown;
    }
    if (accuracyMeters <= 5.0) return AccuracyQuality.excellent;
    if (accuracyMeters <= 15.0) return AccuracyQuality.good;
    if (accuracyMeters <= 50.0) return AccuracyQuality.approximate;
    return AccuracyQuality.poor;
  }
}

/// Estimasi status pergerakan konservatif sesuai PRD Section 5.2.4 & Implementation Plan Section 7.5.
/// DILARANG menebak sepeda motor vs mobil hanya dari kecepatan.
enum ActivityEstimate {
  atHome('at_home', 'Di Rumah'),
  stationary('stationary', 'Diam di Tempat'),
  walkingLikely('walking_likely', 'Kemungkinan Berjalan'),
  vehicleLikely('vehicle_likely', 'Kemungkinan di Kendaraan'),
  unknown('unknown', 'Status Gerak Belum Pasti');

  final String value;
  final String label;
  const ActivityEstimate(this.value, this.label);

  static ActivityEstimate fromString(String raw) {
    return ActivityEstimate.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => ActivityEstimate.unknown,
    );
  }
}

/// Pengaturan privasi berbagi lokasi dan Home Geofence (`users/{uid}/location/settings`).
class UserLocationSettings {
  final String uid;
  final String? coupleId;
  final bool sharingEnabled;
  final String? homeLabel;
  final double? homeLatitude;
  final double? homeLongitude;
  final double homeRadiusMeters;
  final DateTime updatedAt;

  const UserLocationSettings({
    required this.uid,
    this.coupleId,
    this.sharingEnabled = false,
    this.homeLabel,
    this.homeLatitude,
    this.homeLongitude,
    this.homeRadiusMeters = 100.0,
    required this.updatedAt,
  });

  bool get hasHomeGeofence => homeLatitude != null && homeLongitude != null;

  UserLocationSettings copyWith({
    String? coupleId,
    bool? sharingEnabled,
    String? homeLabel,
    double? homeLatitude,
    double? homeLongitude,
    bool clearHome = false,
    double? homeRadiusMeters,
    DateTime? updatedAt,
  }) {
    return UserLocationSettings(
      uid: uid,
      coupleId: coupleId ?? this.coupleId,
      sharingEnabled: sharingEnabled ?? this.sharingEnabled,
      homeLabel: clearHome ? null : (homeLabel ?? this.homeLabel),
      homeLatitude: clearHome ? null : (homeLatitude ?? this.homeLatitude),
      homeLongitude: clearHome ? null : (homeLongitude ?? this.homeLongitude),
      homeRadiusMeters: homeRadiusMeters ?? this.homeRadiusMeters,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'coupleId': coupleId,
      'sharingEnabled': sharingEnabled,
      'homeLabel': homeLabel,
      'homeLatitude': homeLatitude,
      'homeLongitude': homeLongitude,
      'homeRadiusMeters': homeRadiusMeters,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory UserLocationSettings.fromMap(Map<String, dynamic> map) {
    return UserLocationSettings(
      uid: map['uid'] as String? ?? '',
      coupleId: map['coupleId'] as String?,
      sharingEnabled: map['sharingEnabled'] as bool? ?? false,
      homeLabel: map['homeLabel'] as String?,
      homeLatitude: (map['homeLatitude'] as num?)?.toDouble(),
      homeLongitude: (map['homeLongitude'] as num?)?.toDouble(),
      homeRadiusMeters: (map['homeRadiusMeters'] as num?)?.toDouble() ?? 100.0,
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  static DateTime _parseDate(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    try {
      return (value as dynamic).toDate() as DateTime;
    } catch (_) {
      return DateTime.now();
    }
  }
}

/// Sampel lokasi pengguna (`users/{uid}/location/current`).
class LocationSample {
  final String uid;
  final String coupleId;
  final double latitude;
  final double longitude;
  final double horizontalAccuracyMeters;
  final double? speedMetersPerSecond;
  final double? headingDegrees;
  final double? altitudeMeters;
  final ActivityEstimate activityEstimate;
  final bool isPrecisionReduced;
  final bool isMocked;
  final int? batteryLevel;
  final bool? isCharging;
  final String? networkType;
  final String? wifiName;
  final String? currentPlaceName;
  final DateTime recordedAt;
  final DateTime receivedAt;

  const LocationSample({
    required this.uid,
    required this.coupleId,
    required this.latitude,
    required this.longitude,
    required this.horizontalAccuracyMeters,
    this.speedMetersPerSecond,
    this.headingDegrees,
    this.altitudeMeters,
    required this.activityEstimate,
    this.isPrecisionReduced = false,
    this.isMocked = false,
    this.batteryLevel,
    this.isCharging,
    this.networkType,
    this.wifiName,
    this.currentPlaceName,
    required this.recordedAt,
    required this.receivedAt,
  });

  /// Mengonversi m/detik ke km/jam hanya jika kecepatan valid (>= 1.0 m/s dan akurasi memadai).
  /// Kecepatan di bawah 1.0 m/s (3.6 km/jam) ditekan menjadi 0.0 untuk memfilter noise/drift GPS dalam ruangan.
  double? get validSpeedKmh {
    final spd = speedMetersPerSecond;
    if (spd == null || spd.isNaN || spd.isInfinite || spd < 0) return null;
    if (horizontalAccuracyMeters > 50) return null;
    if (spd < 1.0) return 0.0;
    return spd * 3.6;
  }

  /// Label arah mata angin jika sedang bergerak dan arah valid.
  String? get compassDirectionLabel {
    final h = headingDegrees;
    if (h == null || h.isNaN || h < 0 || h > 360) return null;
    final spd = speedMetersPerSecond ?? 0;
    if (spd < 1.0) return null;
    const dirs = ['U', 'TL', 'T', 'TG', 'S', 'BD', 'B', 'BL'];
    final idx = ((h + 22.5) % 360 / 45).floor();
    return '${dirs[idx]} (${h.round()}°)';
  }

  /// Apakah sedang bergerak / di perjalanan (kecepatan valid >= 4.0 km/jam di luar tempat tersimpan & Wi-Fi).
  bool get isMoving {
    // 1. Jika berada di dalam Zona Tempat Tersimpan (misal: Kost, Rumah, Kampus):
    // Status utama adalah DI TEMPAT TERSEBUT, BUKAN "sedang di jalan".
    // Hanya dianggap bergerak jika melaju kencang dengan kendaraan nyata (>= 15 km/jam).
    final hasPlace = currentPlaceName != null && currentPlaceName!.trim().isNotEmpty;
    final isOnWifi = networkType == 'Wi-Fi';
    final spd = validSpeedKmh;

    if (hasPlace) {
      if (spd != null && spd >= 15.0) return true;
      return false; // Di Kost / Rumah / Tempat Tersimpan = diam di tempat
    }

    // 2. Jika terhubung ke jaringan Wi-Fi lokal:
    // Jangkauan Wi-Fi hanya ~25 meter di dalam gedung. Noise GPS dalam ruangan diabaikan.
    if (isOnWifi) {
      if (spd != null && spd >= 18.0) return true;
      return false;
    }

    // 3. Di luar tempat tersimpan dan tanpa Wi-Fi:
    // Kecepatan minimal 4.0 km/jam untuk berjalan di jalan, atau 15.0 km/jam untuk kendaraan.
    if (spd != null) {
      return spd >= 4.0;
    }

    // 4. Jika sensor kecepatan tidak tersedia, andalkan estimasi kendaraan secara konservatif
    return activityEstimate == ActivityEstimate.vehicleLikely;
  }

  /// Apakah kemungkinan sedang di kendaraan (kecepatan >= 15 km/jam atau vehicleLikely).
  bool get isVehicleMoving {
    final spd = validSpeedKmh;
    if (spd != null && spd >= 15.0) return true;
    final hasPlace = currentPlaceName != null && currentPlaceName!.trim().isNotEmpty;
    if (hasPlace || networkType == 'Wi-Fi') {
      return false;
    }
    return activityEstimate == ActivityEstimate.vehicleLikely;
  }

  /// Badge teks singkat untuk di atas avatar pin saat di jalan atau diam.
  String get motionBadgeText {
    final spd = validSpeedKmh;
    if (isVehicleMoving) {
      final speedInt = (spd ?? 25.0).round().clamp(10, 180);
      final icon = speedInt < 45 ? '🛵' : '🚗';
      return '$icon $speedInt km/jam';
    }
    if (isMoving) {
      final speedInt = (spd ?? 5.0).round().clamp(4, 14);
      return '🚶 $speedInt km/jam';
    }
    if (currentPlaceName != null && currentPlaceName!.isNotEmpty) {
      return '📍 Di $currentPlaceName';
    }
    if (activityEstimate == ActivityEstimate.atHome) {
      return '🏠 Di Rumah';
    }
    return 'Diam di Tempat';
  }

  /// Teks status komprehensif untuk panel bawah / dialog.
  String get motionStatusDescription {
    final spd = validSpeedKmh;
    final dir = compassDirectionLabel;
    if (isVehicleMoving) {
      final speedInt = (spd ?? 25.0).round().clamp(10, 180);
      final icon = speedInt < 45 ? '🛵' : '🚗';
      final dirText = dir != null ? ' • Menuju $dir' : '';
      return '$icon $speedInt km/jam$dirText';
    }
    if (isMoving) {
      final speedInt = (spd ?? 5.0).round().clamp(4, 14);
      final dirText = dir != null ? ' • Menuju $dir' : '';
      return '🚶 Berjalan $speedInt km/jam$dirText';
    }
    if (currentPlaceName != null && currentPlaceName!.isNotEmpty) {
      return 'Di $currentPlaceName';
    }
    if (activityEstimate == ActivityEstimate.atHome) {
      return 'Di Rumah';
    }
    return 'Diam di Tempat';
  }

  AccuracyQuality get accuracyQuality =>
      AccuracyQuality.evaluate(horizontalAccuracyMeters);

  LocationFreshness evaluateFreshness({
    required bool sharingEnabled,
    DateTime? now,
  }) {
    return LocationFreshness.evaluate(
      recordedAt,
      sharingEnabled: sharingEnabled,
      now: now,
    );
  }

  LocationSample copyWith({
    double? latitude,
    double? longitude,
    double? horizontalAccuracyMeters,
    double? speedMetersPerSecond,
    double? headingDegrees,
    double? altitudeMeters,
    ActivityEstimate? activityEstimate,
    bool? isPrecisionReduced,
    bool? isMocked,
    int? batteryLevel,
    bool? isCharging,
    String? networkType,
    String? wifiName,
    String? currentPlaceName,
    bool clearCurrentPlace = false,
    DateTime? recordedAt,
    DateTime? receivedAt,
  }) {
    return LocationSample(
      uid: uid,
      coupleId: coupleId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      horizontalAccuracyMeters:
          horizontalAccuracyMeters ?? this.horizontalAccuracyMeters,
      speedMetersPerSecond: speedMetersPerSecond ?? this.speedMetersPerSecond,
      headingDegrees: headingDegrees ?? this.headingDegrees,
      altitudeMeters: altitudeMeters ?? this.altitudeMeters,
      activityEstimate: activityEstimate ?? this.activityEstimate,
      isPrecisionReduced: isPrecisionReduced ?? this.isPrecisionReduced,
      isMocked: isMocked ?? this.isMocked,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      isCharging: isCharging ?? this.isCharging,
      networkType: networkType ?? this.networkType,
      wifiName: wifiName ?? this.wifiName,
      currentPlaceName: clearCurrentPlace
          ? null
          : (currentPlaceName ?? this.currentPlaceName),
      recordedAt: recordedAt ?? this.recordedAt,
      receivedAt: receivedAt ?? this.receivedAt,
    );
  }

  /// Memvalidasi apakah sampel koordinat masuk akal sesuai `security.md` Section 6.3.
  bool get isValidSample {
    if (latitude.isNaN ||
        latitude.isInfinite ||
        latitude < -90 ||
        latitude > 90) {
      return false;
    }
    if (longitude.isNaN ||
        longitude.isInfinite ||
        longitude < -180 ||
        longitude > 180) {
      return false;
    }
    if (horizontalAccuracyMeters.isNaN ||
        horizontalAccuracyMeters.isInfinite ||
        horizontalAccuracyMeters < 0) {
      return false;
    }
    return true;
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'coupleId': coupleId,
      'latitude': latitude,
      'longitude': longitude,
      'horizontalAccuracyMeters': horizontalAccuracyMeters,
      'speedMetersPerSecond': speedMetersPerSecond,
      'headingDegrees': headingDegrees,
      'altitudeMeters': altitudeMeters,
      'activityEstimate': activityEstimate.value,
      'isPrecisionReduced': isPrecisionReduced,
      'isMocked': isMocked,
      'batteryLevel': batteryLevel,
      'isCharging': isCharging,
      'networkType': networkType,
      'wifiName': wifiName,
      'currentPlaceName': currentPlaceName,
      'recordedAt': recordedAt.toIso8601String(),
      'receivedAt': receivedAt.toIso8601String(),
    };
  }

  factory LocationSample.fromMap(Map<String, dynamic> map) {
    return LocationSample(
      uid: map['uid'] as String? ?? '',
      coupleId: map['coupleId'] as String? ?? '',
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      horizontalAccuracyMeters:
          (map['horizontalAccuracyMeters'] as num).toDouble(),
      speedMetersPerSecond: (map['speedMetersPerSecond'] as num?)?.toDouble(),
      headingDegrees: (map['headingDegrees'] as num?)?.toDouble(),
      altitudeMeters: (map['altitudeMeters'] as num?)?.toDouble(),
      activityEstimate: ActivityEstimate.fromString(
        map['activityEstimate'] as String? ?? 'unknown',
      ),
      isPrecisionReduced: map['isPrecisionReduced'] as bool? ?? false,
      isMocked: map['isMocked'] as bool? ?? false,
      batteryLevel: (map['batteryLevel'] as num?)?.toInt(),
      isCharging: map['isCharging'] as bool?,
      networkType: map['networkType'] as String?,
      wifiName: map['wifiName'] as String?,
      currentPlaceName: map['currentPlaceName'] as String?,
      recordedAt: UserLocationSettings._parseDate(map['recordedAt']),
      receivedAt: UserLocationSettings._parseDate(map['receivedAt']),
    );
  }
}

/// Klasifikasi pergerakan dan kebijakan throttling adaptif (PRD Section 5.2.3 & 5.2.4).
class LocationIntelligence {
  LocationIntelligence._();

  /// Menghitung jarak permukaan bumi dalam meter menggunakan rumus Haversine.
  static double distanceInMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  /// Mengklasifikasikan status aktivitas secara konservatif dan cerdas (gabungan kecepatan sensor +
  /// perpindahan antar titik + hysteresis agar tidak mudah loncat di lampu merah / drift dalam ruangan).
  static ActivityEstimate classifyActivity({
    required double latitude,
    required double longitude,
    required double horizontalAccuracyMeters,
    double? speedMetersPerSecond,
    LocationSample? previousSample,
    UserLocationSettings? settings,
    DateTime? recordedAt,
  }) {
    // Jika akurasi terlalu buruk (> 60m), jangan menebak status gerak atau geofence rumah.
    if (horizontalAccuracyMeters > 60.0) {
      return ActivityEstimate.unknown;
    }

    // 1. Cek Home Geofence terlebih dahulu jika pengguna mengaktifkannya
    if (settings != null && settings.hasHomeGeofence) {
      final distToHome = distanceInMeters(
        latitude,
        longitude,
        settings.homeLatitude!,
        settings.homeLongitude!,
      );
      if (distToHome <= settings.homeRadiusMeters &&
          horizontalAccuracyMeters <= settings.homeRadiusMeters) {
        return ActivityEstimate.atHome;
      }
    }

    // 2. Hitung kecepatan efektif dari sensor GPS atau perpindahan sampel terhadap timestamp asli
    double effectiveSpeedMps =
        (speedMetersPerSecond != null && !speedMetersPerSecond.isNaN && speedMetersPerSecond >= 0)
            ? speedMetersPerSecond
            : -1.0;

    double? displacementSpeedMps;
    double distFromPrev = 0.0;
    if (previousSample != null) {
      final sampleTime = recordedAt ?? DateTime.now();
      final elapsedSeconds =
          sampleTime.difference(previousSample.recordedAt).inSeconds.abs();
      if (elapsedSeconds >= 3 && elapsedSeconds <= 300) {
        distFromPrev = distanceInMeters(
          previousSample.latitude,
          previousSample.longitude,
          latitude,
          longitude,
        );
        final noiseFloor = math.max(18.0, horizontalAccuracyMeters * 1.25);
        if (distFromPrev >= noiseFloor) {
          final rawSpd = distFromPrev / elapsedSeconds;
          if (rawSpd <= 55.0) {
            displacementSpeedMps = rawSpd;
          }
        } else {
          displacementSpeedMps = 0.0;
        }
      }
    }

    if (effectiveSpeedMps < 0) {
      effectiveSpeedMps = displacementSpeedMps ?? -1.0;
    } else if (displacementSpeedMps != null &&
        displacementSpeedMps >= 1.5 &&
        effectiveSpeedMps < 0.8) {
      // Sensor speed terlambat/0 padahal koordinat nyata sudah berpindah jauh
      effectiveSpeedMps = displacementSpeedMps;
    }

    if (effectiveSpeedMps < 0) {
      return ActivityEstimate.unknown;
    }

    // 3. Hysteresis ringan: jika sampel sebelumnya sedang bergerak, perlambatan singkat (lampu merah)
    // tidak langsung diubah menjadi diam jika baru melambat sedikit.
    final prevWasMoving = previousSample != null &&
        (previousSample.activityEstimate == ActivityEstimate.vehicleLikely ||
            previousSample.activityEstimate == ActivityEstimate.walkingLikely);
    if (prevWasMoving && effectiveSpeedMps >= 0.6 && effectiveSpeedMps < 1.0 && distFromPrev >= 8.0) {
      return previousSample.activityEstimate;
    }

    if (effectiveSpeedMps < 0.95) {
      return ActivityEstimate.stationary;
    }
    if (effectiveSpeedMps <= 3.7) {
      return ActivityEstimate.walkingLikely;
    }
    return ActivityEstimate.vehicleLikely;
  }

  /// Menentukan apakah sampel baru layak diunggah ke Firestore (Adaptive Quota Guard).
  /// Mencegah penulisan berulang untuk koordinat yang sama dan menghemat kuota 20.000 writes/hari.
  static bool shouldPublishSample({
    required LocationSample candidate,
    LocationSample? lastPublished,
    required bool isForegroundMapOpen,
    required bool isLowBatteryMode,
  }) {
    if (!candidate.isValidSample) return false;
    if (lastPublished == null) return true;

    // Jangan menimpa sampel yang lebih baru dengan sampel lama
    if (candidate.recordedAt.isBefore(lastPublished.recordedAt)) {
      return false;
    }

    final elapsedSeconds = candidate.recordedAt
        .difference(lastPublished.recordedAt)
        .inSeconds;
    final displacementMeters = distanceInMeters(
      lastPublished.latitude,
      lastPublished.longitude,
      candidate.latitude,
      candidate.longitude,
    );

    // Jika zona geofence atau nama tempat berubah (misal keluar kost atau tiba di kampus)
    if (candidate.currentPlaceName != lastPublished.currentPlaceName) {
      return true;
    }

    // Jika status aktivitas berubah (misal baru sampai di rumah atau mulai berkendara)
    if (candidate.activityEstimate != lastPublished.activityEstimate &&
        elapsedSeconds >= 4) {
      return true;
    }

    // Jika sedang melaju di jalan (kendaraan / bergerak cepat), perbarui lebih responsif agar rute tampak real-time
    if (candidate.isVehicleMoving && elapsedSeconds >= 5 && displacementMeters >= 10.0) {
      return true;
    }

    if (isLowBatteryMode) {
      // Mode hemat baterai: minimal 45 detik & berpindah > 25m, atau heartbeat 4 menit
      return (elapsedSeconds >= 45 && displacementMeters >= 25.0) ||
          elapsedSeconds >= 240;
    }

    if (isForegroundMapOpen) {
      // Layar peta sedang dibuka: sangat responsif saat bergerak (>= 4 detik & >= 6 meter), atau heartbeat 45 detik
      return (elapsedSeconds >= 4 && displacementMeters >= 6.0) ||
          elapsedSeconds >= 45;
    }

    // Background / normal: responsif saat berpindah >= 12 meter & >= 10 detik, atau heartbeat stasioner 2.5 menit (150 dtk)
    return (elapsedSeconds >= 10 && displacementMeters >= 12.0) ||
        elapsedSeconds >= 150;
  }

  /// Menemukan objek SavedPlace yang paling cocok untuk koordinat saat ini.
  /// Jika koordinat berada di dalam lebih dari satu tempat (geofence beririsan/tumpang tindih,
  /// seperti Kost yang berdekatan dengan Kampus), fungsi ini melakukan disambiguasi presisi:
  ///
  /// 1. Tempat kandidat harus memenuhi: jarak <= radiusMeters.
  /// 2. Jika ada beberapa kandidat yang tumpang-tindih:
  ///    Pilih tempat dengan skor kesesuaian terbaik (skor terendah):
  ///    - Jarak ke titik pusat (center pin): Pengguna menandai pin tepat di atas bangunannya.
  ///      Makin dekat jarak ke pin pusat, makin tinggi tingkat kepastian posisi pengguna.
  ///    - Rasio Kedalaman (dist / radius): Menandakan seberapa dalam pengguna berada di dalam zona.
  ///    - Penalti Luas Radius: Tempat spesifik (kost/rumah: radius 50-100m) lebih diprioritaskan
  ///      daripada kawasan luas (kampus/kawasan: radius 150-300m) yang tepinya menyenggol tempat lain.
  static SavedPlace? findMatchingPlace({
    required double latitude,
    required double longitude,
    required List<SavedPlace> places,
  }) {
    if (places.isEmpty) return null;

    SavedPlace? bestMatch;
    double bestScore = double.infinity;

    for (final place in places) {
      final dist = distanceInMeters(
        latitude,
        longitude,
        place.latitude,
        place.longitude,
      );

      // Hanya pertimbangkan tempat jika posisi berada di dalam radius geofence
      if (dist <= place.radiusMeters) {
        // Rasio kedalaman posisi di dalam lingkaran geofence (0.0 = pas di pusat, 1.0 = di batas luar)
        final depthRatio = dist / place.radiusMeters;

        // Bobot Skor (Makin kecil makin akurat & spesifik):
        // Formula: dist * (0.6 + 0.4 * depthRatio) * (1.0 + (place.radiusMeters / 1000.0))
        final score = dist *
            (0.6 + 0.4 * depthRatio) *
            (1.0 + (place.radiusMeters / 1000.0));

        if (score < bestScore) {
          bestScore = score;
          bestMatch = place;
        }
      }
    }

    return bestMatch;
  }

  /// Menemukan nama tempat geofence yang cocok dengan koordinat saat ini.
  static String? findMatchingPlaceName({
    required double latitude,
    required double longitude,
    required List<SavedPlace> places,
  }) {
    return findMatchingPlace(
      latitude: latitude,
      longitude: longitude,
      places: places,
    )?.name;
  }
}

/// Model tempat penting tersimpan / geofence bersama (`couples/{coupleId}/places/{placeId}`).
class SavedPlace {
  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final int radiusMeters;
  final String iconName;
  final String createdByUid;
  final DateTime createdAt;

  const SavedPlace({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    this.iconName = 'place',
    required this.createdByUid,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'placeId': id,
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'radiusMeters': radiusMeters,
      'iconName': iconName,
      'createdByUid': createdByUid,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory SavedPlace.fromMap(Map<String, dynamic> map, String docId) {
    DateTime parsedCreatedAt = DateTime.now();
    final rawCreatedAt = map['createdAt'];
    if (rawCreatedAt != null) {
      parsedCreatedAt = UserLocationSettings._parseDate(rawCreatedAt);
    }

    return SavedPlace(
      id: docId.isNotEmpty ? docId : (map['placeId'] as String? ?? ''),
      name: map['name'] as String? ?? 'Tempat',
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
      radiusMeters: (map['radiusMeters'] as num?)?.toInt() ?? 100,
      iconName: map['iconName'] as String? ?? 'place',
      createdByUid: map['createdByUid'] as String? ?? '',
      createdAt: parsedCreatedAt,
    );
  }

  SavedPlace copyWith({
    String? name,
    double? latitude,
    double? longitude,
    int? radiusMeters,
    String? iconName,
  }) {
    return SavedPlace(
      id: id,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      radiusMeters: radiusMeters ?? this.radiusMeters,
      iconName: iconName ?? this.iconName,
      createdByUid: createdByUid,
      createdAt: createdAt,
    );
  }
}

/// Model rekaman singgah tempat / kunjungan lokasi harian 24 jam (sesuai Love8 Stay Timeline)
class LocationStay {
  final String id;
  final String uid;
  final String placeName;
  final String fullAddress;
  final double latitude;
  final double longitude;
  final String status; // 'tinggal' atau 'perjalanan'
  final DateTime arrivedAt;
  final DateTime? departedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const LocationStay({
    required this.id,
    required this.uid,
    required this.placeName,
    required this.fullAddress,
    required this.latitude,
    required this.longitude,
    this.status = 'tinggal',
    required this.arrivedAt,
    this.departedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isOngoing => departedAt == null;

  Duration get duration =>
      (departedAt ?? DateTime.now()).difference(arrivedAt);

  /// Format durasi persis Love8: misal "13h" atau "26h6min" atau "45min"
  String get formattedDuration {
    final dur = duration;
    final hours = dur.inHours;
    final minutes = dur.inMinutes.remainder(60);
    if (hours > 0 && minutes > 0) {
      return '${hours}h${minutes}min';
    } else if (hours > 0) {
      return '${hours}h';
    } else {
      return '${minutes.clamp(1, 59)}min';
    }
  }

  /// Format rentang jam: misal "00:00-13:00 | 13h" atau "08:36-Sekarang | 4h"
  String get formattedTimeRange {
    final startStr =
        '${arrivedAt.hour.toString().padLeft(2, '0')}:${arrivedAt.minute.toString().padLeft(2, '0')}';
    if (departedAt != null) {
      final endStr =
          '${departedAt!.hour.toString().padLeft(2, '0')}:${departedAt!.minute.toString().padLeft(2, '0')}';
      final dayDiff = departedAt!.day - arrivedAt.day;
      final daySuffix = dayDiff > 0 ? '(+${dayDiff}d)' : '';
      return '$startStr-$endStr$daySuffix | $formattedDuration';
    } else {
      return '$startStr-Sekarang | $formattedDuration';
    }
  }

  /// Format waktu kedatangan di sisi kiri timeline: misal "00.00" atau "08.36"
  String get arrivalTimeFormatted =>
      '${arrivedAt.hour.toString().padLeft(2, '0')}.${arrivedAt.minute.toString().padLeft(2, '0')}';

  Map<String, dynamic> toMap() {
    return {
      'stayId': id,
      'uid': uid,
      'placeName': placeName,
      'fullAddress': fullAddress,
      'latitude': latitude,
      'longitude': longitude,
      'status': status,
      'arrivedAt': arrivedAt.toIso8601String(),
      'departedAt': departedAt?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory LocationStay.fromMap(Map<String, dynamic> map, String docId) {
    return LocationStay(
      id: docId.isNotEmpty ? docId : (map['stayId'] as String? ?? ''),
      uid: map['uid'] as String? ?? '',
      placeName: map['placeName'] as String? ?? 'tinggal',
      fullAddress: map['fullAddress'] as String? ?? '',
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
      status: map['status'] as String? ?? 'tinggal',
      arrivedAt: UserLocationSettings._parseDate(map['arrivedAt']),
      departedAt: map['departedAt'] != null
          ? UserLocationSettings._parseDate(map['departedAt'])
          : null,
      createdAt: UserLocationSettings._parseDate(map['createdAt']),
      updatedAt: UserLocationSettings._parseDate(map['updatedAt']),
    );
  }

  LocationStay copyWith({
    String? placeName,
    String? fullAddress,
    double? latitude,
    double? longitude,
    String? status,
    DateTime? arrivedAt,
    DateTime? departedAt,
    DateTime? updatedAt,
  }) {
    return LocationStay(
      id: id,
      uid: uid,
      placeName: placeName ?? this.placeName,
      fullAddress: fullAddress ?? this.fullAddress,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      status: status ?? this.status,
      arrivedAt: arrivedAt ?? this.arrivedAt,
      departedAt: departedAt ?? this.departedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

