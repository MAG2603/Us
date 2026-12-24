import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../../couple/data/couple_status_service.dart';
import '../../couple/presentation/couple_mood_sheet.dart';
import '../data/location_repository.dart';
import '../domain/location_models.dart';
import '../../moments/data/moments_repository.dart';
import '../../moments/domain/important_date_model.dart';
import 'place_picker_dialog.dart';
import 'in_app_street_view_screen.dart';

/// Mode tampilan peta yang 100% bebas biaya dan dapat digunakan tanpa API key.
enum MapDisplayMode {
  standard(
    label: 'Standar',
    subtitle: 'Peta jalan OpenStreetMap',
    icon: Icons.map_rounded,
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    previewColor: Color(0xFFE2E8F0),
  ),
  satellite(
    label: 'Satelit',
    subtitle: 'Foto udara bumi nyata',
    icon: Icons.satellite_alt_rounded,
    urlTemplate:
        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    previewColor: Color(0xFF1E293B),
  );

  final String label;
  final String subtitle;
  final IconData icon;
  final String urlTemplate;
  final Color previewColor;

  const MapDisplayMode({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.urlTemplate,
    required this.previewColor,
  });
}

/// Layar "Peta Lokasi" sesuai desain Lovable UI v1 (`media_1794074662809_47f2a48a.jpg`):
/// - Bagian Atas: Kanvas Peta Live (`FlutterMap`) dengan kapsul putih mengambang
///   `● Live • diperbarui 1 menit lalu`, tombol layer di kanan atas, tombol fokus lokasi di kanan bawah,
///   garis putus-putus pink penghubung antara pin kamu & pin pasangan beserta lingkaran geofence.
/// - Bagian Bawah: Panel Putih Melengkung (`Bottom Sheet Card`) berisi:
///   - Handle bar abu-abu di tengah atas
///   - Header Pasangan (Avatar pink + Nama Pasangan + Lokasi Terkini + tombol navigasi bulat gradien Biru-ke-Pink)
///   - 4 Kotak Statistik (Jarak | Estimasi Waktu | Baterai | Sinyal)
///   - Kartu Sakelar `Riwayat 24 jam` (`Tampilkan jejak perjalanan`)
///   - Baris chip tempat tersimpan / geofence.
class LocationScreen extends ConsumerStatefulWidget {
  const LocationScreen({super.key});

  @override
  ConsumerState<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends ConsumerState<LocationScreen> {
  final MapController _mapController = MapController();
  late final LocationRepository _locRepo;
  Timer? _freshnessTicker;
  MapDisplayMode _selectedMapMode = MapDisplayMode.standard;
  bool _isRefreshing = false;
  bool _hasAutoFittedBoth = false;
  final ValueNotifier<MapCamera?> _cameraNotifier =
      ValueNotifier<MapCamera?>(null);
  String? _lastNotifiedDistance;
  String? _lastNotifiedPlace;
  bool _showMyHistory = false;

  // Cache stream riwayat singgah agar tidak re-subscribe atau ngeglitch saat peta digeser
  Stream<List<LocationStay>>? _cachedStayStream;
  String? _cachedStayCoupleId;
  String? _cachedStayUid;
  final ValueNotifier<List<LocationStay>> _stayTrailNotifier =
      ValueNotifier<List<LocationStay>>(const []);

  Stream<List<LocationStay>> _getStayHistoryStream({
    required String coupleId,
    required String uid,
  }) {
    if (_cachedStayStream != null &&
        _cachedStayCoupleId == coupleId &&
        _cachedStayUid == uid) {
      return _cachedStayStream!;
    }
    _cachedStayCoupleId = coupleId;
    _cachedStayUid = uid;
    _cachedStayStream = _locRepo
        .watch24hStayHistory(
          coupleId: coupleId,
          uid: uid,
        )
        .map((stays) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _cachedStayCoupleId == coupleId &&
                _cachedStayUid == uid) {
              _stayTrailNotifier.value = stays;
            }
          });
          return stays;
        });
    return _cachedStayStream!;
  }

  // Koordinat default supaya visual peta menampilkan jarak proporsional ketika belum ada sampel
  static const LatLng _defaultMyPos = LatLng(-6.3685, 106.8245);

  bool _hasStartedTracking = false;

  void _ensureTrackingStarted(UserProfile user, CoupleSpace couple) {
    if (!_hasStartedTracking) {
      _hasStartedTracking = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          var perm = await _locRepo.checkDevicePermission();
          if (perm.state == DeviceLocationPermissionState.denied) {
            perm = await _locRepo.requestDevicePermission();
          }
          if (perm.state.isGranted) {
            await _locRepo.startAdaptiveTracking(
              uid: user.uid,
              coupleId: couple.coupleId,
            );
          }
          await _locRepo.updateBatteryAndConnectivityNow(
            uid: user.uid,
            coupleId: couple.coupleId,
          );
          final partnerUid = couple.partnerUidOf(user.uid);
          if (partnerUid != null && partnerUid.isNotEmpty) {
            unawaited(
              _locRepo.autoPingPartnerIfStale(
                partnerUid: partnerUid,
                myUid: user.uid,
              ),
            );
          }
        } catch (_) {}
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _locRepo = ref.read(locationRepositoryProvider);

    final isWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isWidgetTest) {
      _freshnessTicker = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && TickerMode.of(context)) {
          setState(() {});
        }
      });
    }
  }

  @override
  void dispose() {
    _freshnessTicker?.cancel();
    _cameraNotifier.dispose();
    _stayTrailNotifier.dispose();
    super.dispose();
  }

  Future<void> _refreshMyLocation(UserProfile user, CoupleSpace couple) async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final perm = await _locRepo.checkDevicePermission();
      if (!perm.state.isGranted) {
        await _locRepo.requestDevicePermission();
      }
      await _locRepo.refreshCurrentLocationNow(
        uid: user.uid,
        coupleId: couple.coupleId,
        forcePublish: true,
      );
      // Selalu perbarui persentase baterai saat refresh
      await _locRepo.updateBatteryAndConnectivityNow(
        uid: user.uid,
        coupleId: couple.coupleId,
      );
      // Minta juga lokasi pasangan agar kedua titik di peta terbarukan serentak
      final partnerUid = couple.partnerUidOf(user.uid);
      if (partnerUid != null) {
        unawaited(_locRepo.pingPartnerForLocation(
          partnerUid: partnerUid,
          myUid: user.uid,
        ));
      }
    } catch (_) {
      // Tetap aman apabila izin GPS di perangkat ditolak
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  void _fitBothMarkers(LatLng myPoint, LatLng partnerPoint) {
    final distance = Geolocator.distanceBetween(
      myPoint.latitude,
      myPoint.longitude,
      partnerPoint.latitude,
      partnerPoint.longitude,
    );
    if (distance < 50) {
      _mapController.move(myPoint, 16.0);
      return;
    }
    final bounds = LatLngBounds.fromPoints([myPoint, partnerPoint]);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.fromLTRB(60, 80, 60, 114),
        minZoom: 5.0,
        maxZoom: 16.5,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).value;
    final couple = ref.watch(activeCoupleStreamProvider).value;
    final myLoc = ref.watch(myLocationStreamProvider).value;
    final partnerLoc = ref.watch(partnerLocationStreamProvider).value;
    final mySettings = ref.watch(myLocationSettingsStreamProvider).value;

    if (user == null || couple == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    _ensureTrackingStarted(user, couple);

    final isPartnerConnected = couple.memberUids.length >= 2;
    final partnerName = isPartnerConnected
        ? couple.partnerNameOf(user.uid)
        : 'Menunggu Pasangan';
    final partnerUid = couple.partnerUidOf(user.uid) ?? '';
    final myInitial = user.displayName.trim().isNotEmpty
        ? user.displayName.trim()[0].toUpperCase()
        : 'U';
    final partnerInitial = isPartnerConnected && partnerName.trim().isNotEmpty
        ? partnerName.trim()[0].toUpperCase()
        : '?';

    final hasMyLoc = myLoc != null;
    final hasPartnerLoc = partnerLoc != null;
    final hasBothLocations = hasMyLoc && hasPartnerLoc;

    final myPoint = myLoc != null
        ? LatLng(myLoc.latitude, myLoc.longitude)
        : _defaultMyPos;
    final partnerPoint = partnerLoc != null
        ? LatLng(partnerLoc.latitude, partnerLoc.longitude)
        : null;

    final centerPoint = (partnerPoint != null)
        ? LatLng(
            (myPoint.latitude + partnerPoint.latitude) / 2,
            (myPoint.longitude + partnerPoint.longitude) / 2,
          )
        : myPoint;

    final distanceMeters = (hasBothLocations && partnerPoint != null)
        ? Geolocator.distanceBetween(
            myPoint.latitude,
            myPoint.longitude,
            partnerPoint.latitude,
            partnerPoint.longitude,
          )
        : null;
    final isTogether = hasBothLocations &&
        partnerPoint != null &&
        (distanceMeters != null && distanceMeters < 50.0);
    final distanceKm = distanceMeters != null ? distanceMeters / 1000.0 : 0.0;
    final distanceLabel = distanceMeters != null
        ? (isTogether
            ? 'Bersama'
            : (distanceMeters < 1000
                ? '${distanceMeters.round()} m'
                : '${distanceKm.toStringAsFixed(1)} km'))
        : '—';
    final latestPartnerActivityAt = partnerLoc != null
        ? (partnerLoc.receivedAt.isAfter(partnerLoc.recordedAt)
            ? partnerLoc.receivedAt
            : partnerLoc.recordedAt)
        : null;
    final updatedText = latestPartnerActivityAt != null
        ? Formatters.formatRelativeAge(latestPartnerActivityAt)
        : '—';

    final partnerAgeDiff = partnerLoc != null
        ? DateTime.now().difference(partnerLoc.recordedAt)
        : null;
    final partnerTelemetryAge = partnerLoc != null
        ? DateTime.now().difference(partnerLoc.receivedAt)
        : null;
    final isHeartbeatRecent =
        partnerTelemetryAge != null && partnerTelemetryAge.inMinutes < 15;
    final isLiveActive =
        isHeartbeatRecent || (partnerAgeDiff != null && partnerAgeDiff.inMinutes < 10);
    final isRecentActive =
        isHeartbeatRecent || (partnerAgeDiff != null && partnerAgeDiff.inMinutes < 30);

    final savedPlaces = ref.watch(savedPlacesStreamProvider).value ?? const [];

    // Deteksi apakah posisi saya atau pasangan sedang berada di salah satu zona geofence
    final myCurrentPlace = myLoc?.currentPlaceName ??
        (myLoc != null
            ? LocationIntelligence.findMatchingPlaceName(
                latitude: myLoc.latitude,
                longitude: myLoc.longitude,
                places: savedPlaces,
              )
            : null);

    final partnerCurrentPlace = partnerLoc?.currentPlaceName ??
        (partnerLoc != null
            ? LocationIntelligence.findMatchingPlaceName(
                latitude: partnerLoc.latitude,
                longitude: partnerLoc.longitude,
                places: savedPlaces,
              )
            : null);

    final bool isPartnerAtSavedPlace =
        partnerCurrentPlace != null && partnerCurrentPlace.trim().isNotEmpty;
    final bool isMyAtSavedPlace =
        myCurrentPlace != null && myCurrentPlace.trim().isNotEmpty;

    // Pasangan dianggap bergerak di jalan HANYA jika:
    // 1) Model menandai isMoving, DAN
    // 2) Tidak berada di dalam tempat tersimpan (Kost/Rumah/Kampus) KECUALI sedang melaju kencang di kendaraan (>= 15 km/jam)
    final bool isPartnerMoving = (partnerLoc?.isMoving ?? false) &&
        (!isPartnerAtSavedPlace || (partnerLoc?.isVehicleMoving ?? false));
    final bool isMyMoving = (myLoc?.isMoving ?? false) &&
        (!isMyAtSavedPlace || (myLoc?.isVehicleMoving ?? false));

    final Color pillStatusColor;
    final String pillStatusText;
    if (partnerLoc == null) {
      pillStatusColor = const Color(0xFF94A3B8);
      pillStatusText = isPartnerConnected ? 'Menunggu lokasi' : 'Belum terhubung';
    } else if (isTogether) {
      pillStatusColor = const Color(0xFFEC4899);
      pillStatusText = 'Sedang Bersama • diperbarui $updatedText';
    } else if (isPartnerMoving) {
      // Status aktif sedang melaju di jalan
      pillStatusColor = const Color(0xFF10B981);
      final speedInt = (partnerLoc.validSpeedKmh != null && partnerLoc.validSpeedKmh! > 0)
          ? partnerLoc.validSpeedKmh!.round()
          : (partnerLoc.isVehicleMoving ? 25 : 5);
      final icon = partnerLoc.isVehicleMoving ? (speedInt < 45 ? '🛵' : '🚗') : '🚶';
      pillStatusText = 'Sedang di Jalan $icon • $speedInt km/jam';
    } else if (isPartnerAtSavedPlace) {
      // Prioritas Utama: Berada di Kost / Kampus / Rumah (Diam di Tempat)
      pillStatusColor = UsColors.primaryPink;
      pillStatusText = 'Di $partnerCurrentPlace • diperbarui $updatedText';
    } else if (isLiveActive) {
      pillStatusColor = UsColors.success;
      pillStatusText = 'Live • diperbarui $updatedText';
    } else if (isRecentActive) {
      pillStatusColor = const Color(0xFFF59E0B);
      pillStatusText = 'Aktif $updatedText';
    } else {
      pillStatusColor = const Color(0xFF94A3B8);
      pillStatusText = 'Terakhir aktif $updatedText';
    }

    final partnerPlace = isTogether
        ? (partnerCurrentPlace != null
            ? 'Di $partnerCurrentPlace • Bersama Kamu'
            : 'Sedang Bersama Kamu')
        : ((isPartnerMoving && !isPartnerAtSavedPlace)
            ? partnerLoc!.motionStatusDescription
            : (partnerCurrentPlace != null
                ? 'Di $partnerCurrentPlace'
                : (partnerLoc != null
                    ? (isPartnerMoving
                        ? partnerLoc.motionStatusDescription
                        : partnerLoc.activityEstimate.label)
                    : (isPartnerConnected
                        ? 'Menunggu pembaruan lokasi'
                        : 'Menunggu pasangan terhubung'))));

    final partnerBadge = isPartnerMoving
        ? partnerLoc!.motionBadgeText
        : (partnerCurrentPlace != null ? 'Di $partnerCurrentPlace' : null);

    final myBadge = isMyMoving
        ? myLoc!.motionBadgeText
        : (myCurrentPlace != null ? 'Di $myCurrentPlace' : null);

    final partnerBatteryText = partnerLoc?.batteryLevel != null
        ? '${partnerLoc!.batteryLevel}%${partnerLoc.isCharging == true ? ' ⚡' : ''}'
        : '—';

    // Pasangan dianggap Online jika telemetri (baterai/Wi-Fi) aktif dalam 15 menit terakhir,
    // atau jika titik koordinat GPS baru masuk dalam 30 menit terakhir.
    final isPartnerOnline = isHeartbeatRecent ||
        (partnerAgeDiff != null && partnerAgeDiff.inMinutes < 30);
    // Bersihkan nama WiFi agar ringkas dan tidak memanjang ke samping
    final rawWifi = partnerLoc?.wifiName;
    String? cleanWifi;
    if (rawWifi != null && rawWifi.isNotEmpty) {
      cleanWifi = rawWifi
          .replaceAll(RegExp(r'^(wi-?fi|wifi)[:\s\-_]*', caseSensitive: false), '')
          .replaceAll(RegExp(r'[:\s\-_]*(wi-?fi|wifi)$', caseSensitive: false), '')
          .trim();
      if (cleanWifi.isEmpty) {
        cleanWifi = rawWifi.trim();
      }
    }

    final partnerNetworkText = !isPartnerOnline
        ? (partnerLoc != null ? 'Offline' : '—')
        : (partnerLoc?.networkType != null
            ? ((partnerLoc!.networkType == 'Wi-Fi' &&
                    cleanWifi != null &&
                    cleanWifi.isNotEmpty)
                ? cleanWifi
                : partnerLoc.networkType!)
            : 'Online');

    final isUserMale = user.isMale;
    final myColor = isUserMale ? UsColors.primaryBlue : UsColors.primaryPink;
    final partnerColor = isUserMale ? UsColors.primaryPink : UsColors.primaryBlue;
    final partnerIsBlue = !isUserMale;

    // Titik kurva halus di antara pasangan untuk garis putus-putus pink
    final midCurvePoint = partnerPoint != null
        ? LatLng(
            centerPoint.latitude + 0.0012,
            centerPoint.longitude - 0.0008,
          )
        : myPoint;

    // Otomatis arahkan pandangan kamera peta untuk menampilkan kedua pasangan saat pertama dibuka
    if (!_hasAutoFittedBoth && hasBothLocations && partnerPoint != null) {
      _hasAutoFittedBoth = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _fitBothMarkers(myPoint, partnerPoint);
        }
      });
    }

    // Hitung hari bersama untuk notifikasi
    final hasStartDate = couple.hasRelationshipStartDate;
    final startDate = hasStartDate
        ? Formatters.parseCalendarDate(couple.relationshipStartDate!)
        : couple.createdAt;
    final daysTogether = Formatters.calculateDaysTogether(startDate);

    // Perbarui notifikasi status di bilah notifikasi HP hanya jika data berubah
    // (Mencegah flooding platform channel Android saat dragging / panning peta)
    final currentDistanceText = (hasBothLocations && distanceLabel != '—')
        ? distanceLabel
        : '—';
    final currentLocationDetail = partnerPlace != 'Menunggu pembaruan lokasi' &&
            partnerPlace != 'Menunggu pasangan terhubung'
        ? partnerPlace
        : null;

    if (_lastNotifiedDistance != currentDistanceText ||
        _lastNotifiedPlace != currentLocationDetail) {
      _lastNotifiedDistance = currentDistanceText;
      _lastNotifiedPlace = currentLocationDetail;
      LocalReminderService.updateOngoingDistanceNotification(
        partnerName: partnerName,
        myName: user.displayName,
        distanceText: currentDistanceText,
        daysTogetherText: '$daysTogether Hari',
        locationDetail: currentLocationDetail,
        updatedText: updatedText != '—' ? updatedText : null,
        isConnected: isPartnerConnected,
        isMale1: isUserMale,
        isMale2: !isUserMale,
        isOngoing: true,
      );
      final wScreen = ref.read(partnerScreenStatusStreamProvider).value;
      final wMood = ref.read(partnerMoodStatusStreamProvider).value;
      _locRepo.syncHomeWidgetData(
        coupleNames: '${user.displayName} & $partnerName',
        name1: user.displayName,
        name2: partnerName,
        isMale1: isUserMale,
        daysTogether: '$daysTogether Hari',
        sinceText: hasStartDate
            ? 'Sejak ${Formatters.formatReadableDate(startDate)}'
            : 'Hari bersama kita',
        partnerPlace: currentLocationDetail ?? partnerPlace,
        distanceText: currentDistanceText,
        batteryText: partnerBatteryText != '—' ? partnerBatteryText : '—',
        updatedText: updatedText != '—' ? updatedText : 'Sinkron',
        subtitleText: isTogether ? 'Sedang berdua 💕' : 'Jarak kita berdua',
        avatar1: user.avatarUrl,
        avatar2: couple.partnerAvatarOf(user.uid),
        screenLabel: wScreen?.formatLabel() ?? '',
        isScreenOn: wScreen != null &&
            wScreen.isScreenOn &&
            DateTime.now().difference(wScreen.updatedAt).inMinutes < 20,
        moodMessage: (wMood != null && wMood.isFresh) ? wMood.message : '',
        moodSender: (wMood != null && wMood.isFresh) ? partnerName : '',
      );
    }

    const double sheetOverlap = 34.0;

    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final sheetTop = outerConstraints.maxHeight * 0.52;
            final mapContainerHeight = sheetTop + sheetOverlap;

            return Stack(
              children: [
                // 1. BAGIAN ATAS: LIVE MAP MEMANJANG DI BELAKANG SUDUT MELENGKUNG PANEL BAWAH
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: mapContainerHeight,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final mapWidth = constraints.maxWidth;
                      final mapHeight = constraints.maxHeight;
                      final visibleMapHeight =
                          math.max(0.0, mapHeight - sheetOverlap);

                      return Stack(
                        children: [
                          FlutterMap(
                            mapController: _mapController,
                            options: MapOptions(
                              initialCenter: centerPoint,
                              minZoom: 4.5,
                              maxZoom: 18.5,
                              cameraConstraint: const CameraConstraint.containLatitude(),
                              initialCameraFit: (hasBothLocations &&
                                      partnerPoint != null &&
                                      (distanceMeters ?? 0) >= 50)
                                  ? CameraFit.bounds(
                                      bounds: LatLngBounds.fromPoints(
                                        [myPoint, partnerPoint],
                                      ),
                                      padding: const EdgeInsets.fromLTRB(60, 80, 60, 114),
                                      minZoom: 5.0,
                                      maxZoom: 16.5,
                                    )
                                  : null,
                          initialZoom: (hasBothLocations &&
                                  partnerPoint != null &&
                                  (distanceMeters ?? 0) < 50)
                              ? 16.5
                              : (hasBothLocations && partnerPoint != null)
                                  ? 11.0
                                  : 15.0,
                          onMapReady: () {
                            try {
                              _cameraNotifier.value = _mapController.camera;
                            } catch (_) {}
                          },
                          onPositionChanged: (camera, hasGesture) {
                            // Perbarui camera notifier secara terisolasi tanpa memicu setState()
                            // pada seluruh layar agar Riwayat Lokasi di bawah tidak ngeglitch saat map digeser
                            _cameraNotifier.value = camera;
                          },
                        ),
                    children: [
                      TileLayer(
                        key: ValueKey(_selectedMapMode),
                        urlTemplate: _selectedMapMode.urlTemplate,
                        userAgentPackageName: 'com.uscompanion.us_app',
                        keepBuffer: 2,
                        panBuffer: 1,
                        evictErrorTileStrategy:
                            EvictErrorTileStrategy.notVisibleRespectMargin,
                        maxZoom: 19,
                      ),

                      // Jejak Rute Perjalanan 24 Jam (Polyline dari riwayat singgah kronologis — satu subscription)
                      ValueListenableBuilder<List<LocationStay>>(
                        valueListenable: _stayTrailNotifier,
                        builder: (context, stays, _) {
                          if (stays.length < 2) {
                            return const SizedBox.shrink();
                          }
                          final sorted = List<LocationStay>.from(stays)
                            ..sort((a, b) => a.arrivedAt.compareTo(b.arrivedAt));
                          final points = sorted
                              .map((s) => LatLng(s.latitude, s.longitude))
                              .toList();
                          final trailColor = _showMyHistory
                              ? myColor.withValues(alpha: 0.65)
                              : partnerColor.withValues(alpha: 0.65);
                          return PolylineLayer(
                            key: const ValueKey('history_trail_polyline_layer'),
                            polylines: [
                              Polyline(
                                points: points,
                                color: trailColor,
                                strokeWidth: 3.0,
                                pattern: StrokePattern.dashed(
                                  segments: [6, 6],
                                ),
                              ),
                            ],
                          );
                        },
                      ),

                      // Lingkaran Akurasi GPS Saya & Pasangan (Peta Bersih Tanpa Polusi Lingkaran Geofence)
                      CircleLayer(
                        key: const ValueKey('location_circle_layer'),
                        circles: [
                          if (isTogether)
                            CircleMarker(
                              point: centerPoint,
                              radius: 35.0,
                              useRadiusInMeter: true,
                              color: const Color(0xFFF43F5E).withValues(alpha: 0.14),
                              borderColor: const Color(0xFFEC4899).withValues(alpha: 0.45),
                              borderStrokeWidth: 2.0,
                            )
                          else ...[
                            // Lingkaran Akurasi Horizontal GPS Saya (Biru Lembut / Hijau saat di jalan)
                            CircleMarker(
                              point: myPoint,
                              radius: (myLoc?.horizontalAccuracyMeters ?? 20.0)
                                  .clamp(10.0, 80.0),
                              useRadiusInMeter: true,
                              color: isMyMoving
                                  ? const Color(0xFF10B981).withValues(alpha: 0.16)
                                  : UsColors.primaryBlue.withValues(alpha: 0.12),
                              borderColor: isMyMoving
                                  ? const Color(0xFF10B981).withValues(alpha: 0.45)
                                  : UsColors.primaryBlue.withValues(alpha: 0.35),
                              borderStrokeWidth: isMyMoving ? 2.0 : 1.5,
                            ),
                            if (partnerPoint != null)
                              CircleMarker(
                                point: partnerPoint,
                                radius: (partnerLoc?.horizontalAccuracyMeters ?? 20.0)
                                    .clamp(10.0, 80.0),
                                useRadiusInMeter: true,
                                color: isPartnerMoving
                                    ? const Color(0xFF10B981).withValues(alpha: 0.16)
                                    : UsColors.primaryPink.withValues(alpha: 0.12),
                                borderColor: isPartnerMoving
                                    ? const Color(0xFF10B981).withValues(alpha: 0.45)
                                    : UsColors.primaryPink.withValues(alpha: 0.35),
                                borderStrokeWidth: isPartnerMoving ? 2.0 : 1.5,
                              ),
                          ],
                        ],
                      ),

                      // Garis putus-putus Pink antara pasangan (hanya saat kedua lokasi aktif dan SEDANG TERPISAH)
                      if (hasBothLocations && partnerPoint != null && !isTogether)
                        PolylineLayer(
                          key: const ValueKey('location_polyline_layer'),
                          polylines: [
                            Polyline(
                              points: [myPoint, midCurvePoint, partnerPoint],
                              color: UsColors.primaryPink,
                              strokeWidth: 3.5,
                              pattern: StrokePattern.dashed(
                                segments: [8, 8],
                              ),
                            ),
                          ],
                        ),

                      // Pin Avatar Saya & Pasangan (Peta Bersih Tanpa Polusi Pin Persegi Panjang Geofence)
                      MarkerLayer(
                        key: const ValueKey('location_marker_layer'),
                        markers: [
                          if (isTogether)
                            Marker(
                              key: const ValueKey('together_location_pin'),
                              point: centerPoint,
                              width: 140,
                              height: 125,
                              alignment: Alignment.topCenter,
                              child: GestureDetector(
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  _mapController.move(centerPoint, 17.5);
                                  _showTogetherDetailSheet(
                                    context: context,
                                    myName: user.displayName,
                                    partnerName: partnerName,
                                    point: centerPoint,
                                    placeName: partnerCurrentPlace ?? myCurrentPlace,
                                    myBattery:
                                        '${(ref.watch(myLocationStreamProvider).value?.batteryLevel ?? 100)}%',
                                    partnerBattery: partnerBatteryText != '—'
                                        ? partnerBatteryText
                                        : null,
                                  );
                                },
                                onLongPress: () {
                                  HapticFeedback.heavyImpact();
                                  _showTogetherDetailSheet(
                                    context: context,
                                    myName: user.displayName,
                                    partnerName: partnerName,
                                    point: centerPoint,
                                    placeName: partnerCurrentPlace ?? myCurrentPlace,
                                    myBattery:
                                        '${(ref.watch(myLocationStreamProvider).value?.batteryLevel ?? 100)}%',
                                    partnerBattery: partnerBatteryText != '—'
                                        ? partnerBatteryText
                                        : null,
                                  );
                                },
                                child: _buildTogetherPin(
                                  myName: user.displayName,
                                  partnerName: partnerName,
                                  myAvatarUrl: user.avatarUrl,
                                  partnerAvatarUrl: couple.partnerAvatarOf(user.uid),
                                  myInitial: myInitial,
                                  partnerInitial: partnerInitial,
                                  isMyColorBlue: myColor == UsColors.primaryBlue,
                                ),
                              ),
                            )
                          else ...[
                            // Keterangan Jarak Mengambang di Garis Penghubung (hanya saat terpisah)
                            if (hasBothLocations && partnerPoint != null)
                              Marker(
                                key: const ValueKey('distance_badge_marker'),
                                point: midCurvePoint,
                                width: 130,
                                height: 44,
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(
                                          color: const Color(0xFFFCE7F3),
                                          width: 1.2,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: UsColors.primaryPink
                                                .withValues(alpha: 0.22),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const UsAppLogo(size: 16),
                                          const SizedBox(width: 5),
                                          Text(
                                            distanceLabel,
                                            style: const TextStyle(
                                              color: UsColors.textPrimary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -0.2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // Pin Avatar Saya (Tekan untuk langsung zoom ke lokasi saya)
                            Marker(
                              key: const ValueKey('my_location_pin'),
                              point: myPoint,
                              width: 100,
                              height: 112,
                              alignment: Alignment.topCenter,
                              child: GestureDetector(
                                onTap: () {
                                  _mapController.move(myPoint, 17.0);
                                },
                                onLongPress: () => _showPointDetailSheet(
                                  context: context,
                                  name: 'Lokasi Saya (${user.displayName})',
                                  point: myPoint,
                                  placeName: myCurrentPlace != null
                                      ? 'Di $myCurrentPlace'
                                      : null,
                                  motionStatus: isMyMoving
                                      ? myLoc?.motionStatusDescription
                                      : null,
                                  battery:
                                      '${(ref.watch(myLocationStreamProvider).value?.batteryLevel ?? 100)}%',
                                  isMe: true,
                                  pointColor: myColor,
                                ),
                                child: _buildCircleAvatarPin(
                                  initial: myInitial,
                                  color: myColor,
                                  subLabel: myBadge,
                                  avatarUrl: user.avatarUrl,
                                  isMoving: isMyMoving,
                                  headingDegrees: myLoc?.headingDegrees,
                                ),
                              ),
                            ),
                            // Pin Avatar Pasangan (Tekan untuk langsung zoom ke lokasi pasangan)
                            if (partnerPoint != null)
                              Marker(
                                key: const ValueKey('partner_location_pin'),
                                point: partnerPoint,
                                width: 100,
                                height: 112,
                                alignment: Alignment.topCenter,
                                child: GestureDetector(
                                  onTap: () {
                                    _mapController.move(partnerPoint, 17.0);
                                  },
                                  onLongPress: () => _showPointDetailSheet(
                                    context: context,
                                    name: partnerName,
                                    point: partnerPoint,
                                    placeName: partnerCurrentPlace != null
                                        ? 'Di $partnerCurrentPlace'
                                        : null,
                                    motionStatus: isPartnerMoving
                                        ? partnerLoc?.motionStatusDescription
                                        : null,
                                    battery: partnerBatteryText != '—'
                                        ? partnerBatteryText
                                        : null,
                                    isMe: false,
                                    pointColor: partnerColor,
                                  ),
                                  child: _buildCircleAvatarPin(
                                    initial: partnerInitial,
                                    color: partnerColor,
                                    subLabel: partnerBadge,
                                    avatarUrl: couple.partnerAvatarOf(user.uid),
                                    isMoving: isPartnerMoving,
                                    headingDegrees: partnerLoc?.headingDegrees,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),

                  // Kapsul Kiri Atas: "● Live • diperbarui 1 menit lalu"
                  Positioned(
                    left: 18,
                    top: 16,
                    right: 76,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        onTap: () async {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Menyinkronkan data lokasi & baterai...'),
                              duration: Duration(seconds: 1),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          await _locRepo.updateBatteryAndConnectivityNow(
                            uid: user.uid,
                            coupleId: couple.coupleId,
                          );
                          await _locRepo.refreshCurrentLocationNow(
                            uid: user.uid,
                            coupleId: couple.coupleId,
                            forcePublish: true,
                          );
                          final pUid = couple.partnerUidOf(user.uid);
                          if (pUid != null) {
                            unawaited(_locRepo.pingPartnerForLocation(
                              partnerUid: pUid,
                              myUid: user.uid,
                            ));
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.96),
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.08),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 9.5,
                                height: 9.5,
                                decoration: BoxDecoration(
                                  color: pillStatusColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  pillStatusText,
                                  style: const TextStyle(
                                    color: UsColors.textPrimary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Tombol Kanan Atas: Mode Tampilan Peta (Layers Style Switcher)
                  Positioned(
                    right: 18,
                    top: 14,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => _showMapStyleSheet(
                            context,
                            user,
                            couple,
                            mySettings,
                            myLoc,
                          ),
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.96),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0F172A)
                                      .withValues(alpha: 0.08),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.layers_rounded,
                              color: UsColors.textPrimary,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () => showCoupleMoodSheet(
                            context: context,
                            ref: ref,
                            user: user,
                            couple: couple,
                          ),
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.96),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0F172A)
                                      .withValues(alpha: 0.08),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.favorite_rounded,
                              color: UsColors.primaryPink,
                              size: 21,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Gelembung Status Singkat / "Kangen" Pasangan di atas Peta (bila aktif < 12 jam)
                  Builder(
                    builder: (context) {
                      final partnerMood =
                          ref.watch(partnerMoodStatusStreamProvider).value;
                      if (partnerMood == null || !partnerMood.isFresh) {
                        return const SizedBox.shrink();
                      }
                      return Positioned(
                        left: 16,
                        top: 68,
                        child: GestureDetector(
                          onTap: () => showCoupleMoodSheet(
                            context: context,
                            ref: ref,
                            user: user,
                            couple: couple,
                          ),
                          child: Container(
                            constraints: BoxConstraints(maxWidth: mapWidth - 88),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFDF2F8).withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFFF9A8D4),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: UsColors.primaryPink
                                      .withValues(alpha: 0.14),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.favorite_rounded,
                                  size: 13,
                                  color: UsColors.primaryPink,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '$partnerName: ${partnerMood.message}',
                                    style: const TextStyle(
                                      color: Color(0xFF9D174D),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // Tombol Kanan Bawah Peta: Street View Cepat & Kembali ke Tampilan Dua Posisi Pasangan
                  Positioned(
                    right: 18,
                    bottom: 16 + sheetOverlap,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Tombol Cepat Street View 360 (In-App Sesuai Love8)
                        if (partnerPoint != null) ...[
                          GestureDetector(
                            onTap: () {
                              InAppStreetViewScreen.open(
                                context,
                                latitude: partnerPoint.latitude,
                                longitude: partnerPoint.longitude,
                                title: partnerName,
                                placeName: partnerCurrentPlace != null
                                    ? 'Di $partnerCurrentPlace'
                                    : null,
                              );
                            },
                            child: Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.96),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0F172A)
                                        .withValues(alpha: 0.10),
                                    blurRadius: 14,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.streetview_rounded,
                                color: UsColors.primaryBlue,
                                size: 24,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        // Tombol Kembali ke Tampilan Awal (Menampilkan Dua Posisi Pasangan)
                        GestureDetector(
                          onTap: () {
                            if (partnerPoint != null) {
                              _fitBothMarkers(myPoint, partnerPoint);
                            } else {
                              _mapController.move(myPoint, 15.0);
                            }
                            _refreshMyLocation(user, couple);
                          },
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.96),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0F172A)
                                      .withValues(alpha: 0.10),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.people_alt_rounded,
                              color: UsColors.primaryPink,
                              size: 23,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Indikator Avatar Tepi Layar Saya & Pasangan (Love8 Edge Radar terisolasi performa tinggi)
                  ValueListenableBuilder<MapCamera?>(
                    valueListenable: _cameraNotifier,
                    builder: (context, activeCamera, _) {
                      if (activeCamera == null || mapWidth <= 0 || mapHeight <= 0) {
                        return const SizedBox.shrink();
                      }

                      const avatarSize = 48.0;
                      const halfAvatar = avatarSize / 2;
                      const marginH = 14.0;
                      const marginT = 76.0;
                      const marginB = 22.0 + sheetOverlap;

                      final minX = marginH + halfAvatar;
                      final maxX = mapWidth - marginH - halfAvatar;
                      final minY = marginT + halfAvatar;
                      final maxY = mapHeight - marginB - halfAvatar;

                      Offset? myEdgeOffset;
                      final myScreen = activeCamera.latLngToScreenOffset(myPoint);
                      final isMyOffScreen = myScreen.dx < minX ||
                          myScreen.dx > maxX ||
                          myScreen.dy < minY ||
                          myScreen.dy > maxY;

                      if (isMyOffScreen) {
                        myEdgeOffset = _calculateEdgeClampedOffset(
                          targetScreen: myScreen,
                          width: mapWidth,
                          height: visibleMapHeight,
                          avatarSize: avatarSize,
                        );
                      }

                      Offset? partnerEdgeOffset;
                      if (partnerPoint != null) {
                        final partnerScreen =
                            activeCamera.latLngToScreenOffset(partnerPoint);
                        final isPartnerOffScreen = partnerScreen.dx < minX ||
                            partnerScreen.dx > maxX ||
                            partnerScreen.dy < minY ||
                            partnerScreen.dy > maxY;

                        if (isPartnerOffScreen) {
                          partnerEdgeOffset = _calculateEdgeClampedOffset(
                            targetScreen: partnerScreen,
                            width: mapWidth,
                            height: visibleMapHeight,
                            avatarSize: avatarSize,
                          );
                        }
                      }

                      if (myEdgeOffset != null && partnerEdgeOffset != null) {
                        final diffX =
                            (myEdgeOffset.dx - partnerEdgeOffset.dx).abs();
                        final diffY =
                            (myEdgeOffset.dy - partnerEdgeOffset.dy).abs();
                        if (diffX < 46 && diffY < 46) {
                          if (partnerEdgeOffset.dy < mapHeight / 2) {
                            partnerEdgeOffset = Offset(
                              partnerEdgeOffset.dx,
                              partnerEdgeOffset.dy + 50,
                            );
                          } else {
                            partnerEdgeOffset = Offset(
                              partnerEdgeOffset.dx,
                              partnerEdgeOffset.dy - 50,
                            );
                          }
                        }
                      }

                      return Stack(
                        children: [
                          if (myEdgeOffset != null)
                            Positioned(
                              left: myEdgeOffset.dx,
                              top: myEdgeOffset.dy,
                              width: 48,
                              height: 48,
                              child: _buildEdgeAvatar(
                                initial: myInitial,
                                color: myColor,
                                avatarUrl: user.avatarUrl,
                                onTap: () => _mapController.move(myPoint, 16.5),
                                label: 'Saya',
                              ),
                            ),
                          if (partnerEdgeOffset != null && partnerPoint != null)
                            Positioned(
                              left: partnerEdgeOffset.dx,
                              top: partnerEdgeOffset.dy,
                              width: 48,
                              height: 48,
                              child: _buildEdgeAvatar(
                                initial: partnerInitial,
                                color: partnerColor,
                                avatarUrl: couple.partnerAvatarOf(user.uid),
                                onTap: () => _mapController.move(partnerPoint, 16.5),
                                label: partnerName,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),

            // 2. BAGIAN BAWAH: PANEL PUTIH MELENGKUNG DENGAN LINIMASA 24 JAM LANGSUNG DI BAWAH PETA (SESUAI LOVE8)
            Positioned(
              top: sheetTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(30),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, -6),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Drag Handle Bar
                      Center(
                        child: Container(
                          width: 42,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE2E8F0),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Baris Header Pasangan: Avatar + Nama Pasangan + Lokasi Terkini
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: partnerPoint != null
                            ? () => _mapController.move(partnerPoint, 16.5)
                            : null,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            UsPinAvatar(
                              letter: partnerInitial,
                              avatarUrl: couple.partnerAvatarOf(user.uid),
                              isBlue: partnerIsBlue,
                              width: 50,
                              showFace: true,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    partnerName,
                                    style: const TextStyle(
                                      color: UsColors.textPrimary,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.4,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.location_on_outlined,
                                        size: 15,
                                        color: UsColors.primaryPink,
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          partnerPlace,
                                          style: const TextStyle(
                                            color: UsColors.textSecondary,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Builder(
                                    builder: (context) {
                                      final screenStatus = ref
                                          .watch(
                                            partnerScreenStatusStreamProvider,
                                          )
                                          .value;
                                      if (screenStatus == null) {
                                        return const SizedBox.shrink();
                                      }
                                      final isOn = screenStatus.isScreenOn &&
                                          DateTime.now()
                                                  .difference(
                                                    screenStatus.updatedAt,
                                                  )
                                                  .inMinutes <
                                              20;
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 6.5,
                                              height: 6.5,
                                              decoration: BoxDecoration(
                                                color: isOn
                                                    ? const Color(0xFF16A34A)
                                                    : const Color(0xFF94A3B8),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: Text(
                                                screenStatus.formatLabel(),
                                                style: TextStyle(
                                                  color: isOn
                                                      ? const Color(0xFF15803D)
                                                      : UsColors.textMuted,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            if (partnerPoint != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                width: 34,
                                height: 34,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF8FAFC),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.near_me_rounded,
                                  color: UsColors.primaryPink,
                                  size: 18,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4 Kotak Statistik: Jarak | Status | Baterai | Sinyal
                      Row(
                        children: [
                          Expanded(
                            child: _buildStatBox(
                              value: distanceLabel,
                              label: 'Jarak',
                              valueColor: isTogether ? UsColors.primaryPink : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildStatBox(
                              value: isTogether
                                  ? (partnerCurrentPlace != null
                                      ? 'Di $partnerCurrentPlace'
                                      : 'Bersama')
                                  : (isPartnerMoving
                                      ? (partnerLoc!.isVehicleMoving
                                          ? (partnerLoc.validSpeedKmh != null &&
                                                  partnerLoc.validSpeedKmh! > 0
                                              ? '🚗 ${partnerLoc.validSpeedKmh!.round()} km/h'
                                              : '🚗 Di Kendaraan')
                                          : (partnerLoc.validSpeedKmh != null &&
                                                  partnerLoc.validSpeedKmh! > 0
                                              ? '🚶 ${partnerLoc.validSpeedKmh!.round()} km/h'
                                              : '🚶 Berjalan'))
                                      : partnerPlace),
                              label: isTogether
                                  ? 'Lokasi'
                                  : (isPartnerMoving ? 'Di Jalan' : 'Status'),
                              valueColor: isTogether
                                  ? UsColors.primaryPink
                                  : (isPartnerMoving
                                      ? const Color(0xFF059669)
                                      : null),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildStatBox(
                              value: partnerBatteryText,
                              label: 'Baterai',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildStatBox(
                              value: partnerNetworkText,
                              label: 'Sinyal',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Baris Pil Geofence Biru Lembut
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildGeofenceChip(
                              icon: Icons.my_location_rounded,
                              label: 'Lokasi Saya',
                              onTap: () => _mapController.move(myPoint, 16.0),
                            ),
                            if (partnerPoint != null) ...[
                              const SizedBox(width: 8),
                              _buildGeofenceChip(
                                icon: Icons.location_on_outlined,
                                label: 'Lokasi $partnerName',
                                onTap: () =>
                                    _mapController.move(partnerPoint, 16.0),
                              ),
                            ],
                            for (final place in savedPlaces) ...[
                              const SizedBox(width: 8),
                              _buildGeofenceChip(
                                icon: _iconFromName(place.iconName),
                                label: place.name,
                                onTap: () => _mapController.move(
                                  LatLng(place.latitude, place.longitude),
                                  16.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // SEKSI RIWAYAT LOKASI 24 JAM LANGSUNG DI BAWAH PETA (LOVE8 PARITY)
                      _buildInlineHistorySection(
                        user: user,
                        couple: couple,
                        partnerName: partnerName,
                        partnerUid: partnerUid,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
          },
        ),
      ),
    );
  }

  /// Membangun seksi riwayat lokasi 24 jam langsung di bawah peta (Love8 inline timeline)
  Widget _buildInlineHistorySection({
    required UserProfile user,
    required CoupleSpace couple,
    required String partnerName,
    required String partnerUid,
  }) {
    final targetUid =
        _showMyHistory ? user.uid : (partnerUid.isNotEmpty ? partnerUid : user.uid);
    final targetName =
        _showMyHistory ? 'Saya' : (partnerUid.isNotEmpty ? partnerName : 'Saya');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header Seksi Riwayat Lokasi + Badge 24 Jam + Switch Pasangan / Saya
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  const Flexible(
                    child: Text(
                      'Riwayat Lokasi',
                      style: TextStyle(
                        color: UsColors.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      '24 Jam',
                      style: TextStyle(
                        color: Color(0xFF6D28D9),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (partnerUid.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.all(2.5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (_showMyHistory) setState(() => _showMyHistory = false);
                      },
                      child: Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color:
                              !_showMyHistory ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: !_showMyHistory
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          partnerName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: !_showMyHistory
                                ? UsColors.primaryPink
                                : UsColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        if (!_showMyHistory) setState(() => _showMyHistory = true);
                      },
                      child: Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color:
                              _showMyHistory ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: _showMyHistory
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          'Saya',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _showMyHistory
                                ? UsColors.primaryBlue
                                : UsColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Stream Riwayat Singgah 24 Jam dengan RepaintBoundary & Cached Stream (Mencegah Glitch Saat Map Digeser)
        RepaintBoundary(
          child: StreamBuilder<List<LocationStay>>(
            stream: _getStayHistoryStream(
              coupleId: couple.coupleId,
              uid: targetUid,
            ),
            builder: (context, snapshot) {
              final stays = snapshot.data ?? const [];

              if (snapshot.connectionState == ConnectionState.waiting && stays.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Color(0xFF6366F1),
                      ),
                    ),
                  ),
                );
              }

              if (stays.isEmpty) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFEDF2F7)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEEF2FF),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.history_rounded,
                          color: Color(0xFF6366F1),
                          size: 22,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Belum ada riwayat singgah 24 jam',
                        style: TextStyle(
                          color: UsColors.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Riwayat akan otomatis tercatat saat $targetName berdiam di suatu tempat.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: UsColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return _buildGroupedTimelineWidgets(stays);
            },
          ),
        ),
      ],
    );
  }

  /// Mengelompokkan riwayat singgah berdasarkan tanggal persis sesuai Love8
  Widget _buildGroupedTimelineWidgets(List<LocationStay> stays) {
    final Map<String, List<LocationStay>> grouped = {};
    for (final stay in stays) {
      final key =
          '${stay.arrivedAt.year}-${stay.arrivedAt.month.toString().padLeft(2, '0')}-${stay.arrivedAt.day.toString().padLeft(2, '0')}';
      grouped.putIfAbsent(key, () => []).add(stay);
    }

    final children = <Widget>[];

    grouped.forEach((dateKey, dayStays) {
      final firstStayDate = dayStays.first.arrivedAt;
      final dateLabel = _formatStayDateHeader(firstStayDate);

      // Banner Tanggal Ungu Muda Khas Love8
      children.add(
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10, bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F0FB),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '• $dateLabel',
            style: const TextStyle(
              color: Color(0xFF6D28D9),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
      );

      for (int i = 0; i < dayStays.length; i++) {
        final stay = dayStays[i];
        final isLast = i == dayStays.length - 1;
        children.add(_buildTimelineItemRow(stay, isLast: isLast));
      }
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  /// Membangun baris riwayat singgah individu Love8: Waktu di kiri + Kartu di kanan
  Widget _buildTimelineItemRow(LocationStay stay, {required bool isLast}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Kolom Kiri: Waktu Kedatangan & Garis Vertikal Dotted Timeline Khas Love8
          SizedBox(
            width: 48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 10),
                Text(
                  stay.arrivalTimeFormatted,
                  style: const TextStyle(
                    color: Color(0xFF1E293B),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Center(
                    child: isLast
                        ? const SizedBox.shrink()
                        : CustomPaint(
                            size: const Size(2, double.infinity),
                            painter: const _VerticalDottedLinePainter(
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),

          // Kolom Kanan: Kartu Putih Elegan Khas Love8
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFF1F5F9)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Baris Atas: Pin Hitam + Nama Tempat + Tombol Aksi Peta & Street View
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: const BoxDecoration(
                            color: Color(0xFF0F172A),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.location_on_rounded,
                            color: Colors.white,
                            size: 13,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            stay.placeName,
                            style: const TextStyle(
                              color: UsColors.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            _mapController.move(
                              LatLng(stay.latitude, stay.longitude),
                              16.5,
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Peta dipusatkan ke: ${stay.placeName}'),
                                duration: const Duration(seconds: 1),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.my_location_rounded,
                                  color: Color(0xFF6366F1),
                                  size: 12,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Peta',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF4F46E5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            InAppStreetViewScreen.open(
                              context,
                              latitude: stay.latitude,
                              longitude: stay.longitude,
                              title: 'Singgah ${stay.placeName}',
                              placeName: stay.fullAddress,
                            );
                          },
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: const BoxDecoration(
                              color: Color(0xFFEEF2FF),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.streetview_rounded,
                              color: Color(0xFF4F46E5),
                              size: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Alamat Lengkap dengan Dot Bullet Abu-abu Khas Love8
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 5.5, right: 6),
                          child: Container(
                            width: 4.5,
                            height: 4.5,
                            decoration: const BoxDecoration(
                              color: Color(0xFF94A3B8),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            stay.fullAddress,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Durasi & Waktu Singgah Khas Love8
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 13,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            stay.isOngoing
                                ? 'Sedang di sini • Sejak ${stay.arrivalTimeFormatted} (${stay.formattedDuration})'
                                : stay.formattedTimeRange,
                            style: TextStyle(
                              color: stay.isOngoing
                                  ? const Color(0xFF059669)
                                  : const Color(0xFF64748B),
                              fontSize: 11.5,
                              fontWeight: stay.isOngoing
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (stay.isOngoing)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD1FAE5),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Aktif',
                              style: TextStyle(
                                color: Color(0xFF065F46),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Format header tanggal sesuai gaya Love8: "10 Nov Hari ini", "09 Nov Kemarin", atau "08 Nov"
  String _formatStayDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;

    final months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final monthStr = months[date.month];
    final baseStr = '${date.day} $monthStr';

    if (diff == 0) {
      return '$baseStr Hari ini';
    } else if (diff == 1) {
      return '$baseStr Kemarin';
    } else {
      return baseStr;
    }
  }

  /// Menghitung titik potong sinar dari tengah layar menuju koordinat target (Love8 Edge Radar)
  Offset _calculateEdgeClampedOffset({
    required Offset targetScreen,
    required double width,
    required double height,
    required double avatarSize,
  }) {
    final double halfAvatar = avatarSize / 2;
    const double marginH = 14.0;
    const double marginT = 76.0; // Di bawah kapsul floating bar
    const double marginB = 22.0;

    final double minX = marginH + halfAvatar;
    final double maxX = width - marginH - halfAvatar;
    final double minY = marginT + halfAvatar;
    final double maxY = height - marginB - halfAvatar;

    final Offset center = Offset(width / 2, height / 2);
    final double dx = targetScreen.dx - center.dx;
    final double dy = targetScreen.dy - center.dy;

    if (dx == 0 && dy == 0) {
      return Offset(center.dx - halfAvatar, center.dy - halfAvatar);
    }

    double t = double.infinity;
    if (dx > 0) {
      t = math.min(t, (maxX - center.dx) / dx);
    } else if (dx < 0) {
      t = math.min(t, (minX - center.dx) / dx);
    }

    if (dy > 0) {
      t = math.min(t, (maxY - center.dy) / dy);
    } else if (dy < 0) {
      t = math.min(t, (minY - center.dy) / dy);
    }

    final double clampedCenterX = (center.dx + t * dx).clamp(minX, maxX);
    final double clampedCenterY = (center.dy + t * dy).clamp(minY, maxY);

    return Offset(clampedCenterX - halfAvatar, clampedCenterY - halfAvatar);
  }

  /// Avatar tepi layar ala Love8 ketika posisi pasangan atau saya keluar dari frame layar
  Widget _buildEdgeAvatar({
    required String initial,
    required Color color,
    required String? avatarUrl,
    required VoidCallback onTap,
    required String label,
  }) {
    final isBlue = color == UsColors.primaryBlue;
    final ringColor = isBlue ? UsColors.primaryBlue : UsColors.primaryPink;

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 48.0,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // 1. Lingkaran Dasar Putih dengan Drop Shadow Halus & Elegan
              Container(
                width: 48.0,
                height: 48.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                    BoxShadow(
                      color: ringColor.withValues(alpha: 0.22),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
              // 2. Ring Berwarna (Biru untuk Saya, Pink untuk Pasangan)
              Container(
                width: 44.0,
                height: 44.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ringColor,
                    width: 2.5,
                  ),
                ),
                alignment: Alignment.center,
                child: SizedBox.square(
                  dimension: 39.0,
                  child: UsAvatarCircle(
                    letter: initial,
                    bgColor: ringColor,
                    size: 39.0,
                    avatarUrl: avatarUrl,
                    borderWidth: 0,
                    showShadow: false,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTogetherPin({
    required String myName,
    required String partnerName,
    String? myAvatarUrl,
    String? partnerAvatarUrl,
    required String myInitial,
    required String partnerInitial,
    bool isMyColorBlue = true,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomCenter,
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Lencana Kapsul Mengambang "Sedang Bersama"
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFEC4899), Color(0xFFF43F5E)],
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF43F5E).withValues(alpha: 0.40),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.favorite_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                  SizedBox(width: 4.5),
                  Text(
                    'Sedang Bersama',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),

            // Pin Berbentuk Logo Resmi Aplikasi Us: Dua Pin Menempel Membentuk Hati
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Aura Cahaya Cinta Merona di Belakang Maskot
                Container(
                  width: 82,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.35),
                        blurRadius: 20,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                ),

                // Maskot Resmi Us: Pin Lokasi Ganda Menyatu Membentuk Hati Utuh Sesuai Logo
                UsDualPartnerAvatar(
                  myName: myName,
                  partnerName: partnerName,
                  myAvatarUrl: myAvatarUrl,
                  partnerAvatarUrl: partnerAvatarUrl,
                  size: 64,
                  isMyColorBlue: isMyColorBlue,
                ),
              ],
            ),
            const SizedBox(height: 2),

            // Titik Jarum Posisi Presisi di Tanah
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: const Color(0xFFF43F5E),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
  }

  Widget _buildCircleAvatarPin({
    required String initial,
    required Color color,
    required String? subLabel,
    String? avatarUrl,
    bool isMoving = false,
    double? headingDegrees,
  }) {
    final isBlue = color == UsColors.primaryBlue;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomCenter,
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (subLabel != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  gradient: isMoving
                      ? const LinearGradient(
                          colors: [Color(0xFF059669), Color(0xFF10B981)],
                        )
                      : null,
                  color: isMoving ? null : Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: isMoving
                      ? Border.all(color: Colors.white, width: 1.2)
                      : Border.all(
                          color: (isBlue
                                  ? UsColors.primaryBlue
                                  : UsColors.primaryPink)
                              .withValues(alpha: 0.35),
                          width: 1.2,
                        ),
                  boxShadow: [
                    BoxShadow(
                      color: isMoving
                          ? const Color(0xFF10B981).withValues(alpha: 0.45)
                          : Colors.black.withValues(alpha: 0.12),
                      blurRadius: isMoving ? 8 : 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isMoving && headingDegrees != null)
                      Transform.rotate(
                        angle: headingDegrees * (math.pi / 180),
                        child: const Icon(
                          Icons.navigation_rounded,
                          size: 11,
                          color: Colors.white,
                        ),
                      )
                    else
                      Icon(
                        isMoving
                            ? Icons.near_me_rounded
                            : Icons.location_on_rounded,
                        size: 11,
                        color: isMoving
                            ? Colors.white
                            : (isBlue
                                ? UsColors.primaryBlue
                                : UsColors.primaryPink),
                      ),
                    const SizedBox(width: 4),
                    Text(
                      subLabel,
                      style: TextStyle(
                        color: isMoving
                            ? Colors.white
                            : (isBlue
                                ? UsColors.primaryBlue
                                : UsColors.primaryPink),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
            ],
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (isMoving)
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.50),
                          blurRadius: 14,
                          spreadRadius: 3,
                        ),
                      ],
                    ),
                  ),
                UsPinAvatar(
                  letter: initial,
                  avatarUrl: avatarUrl,
                  isBlue: isBlue,
                  width: 48,
                  showFace: true,
                ),
                if (isMoving && headingDegrees != null)
                  Positioned(
                    bottom: -2,
                    right: -2,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Transform.rotate(
                          angle: headingDegrees * (math.pi / 180),
                          child: const Icon(
                            Icons.navigation_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
  }

  Widget _buildStatBox({
    required String value,
    required String label,
    Color? valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: valueColor ?? UsColors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: const TextStyle(
                color: UsColors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeofenceChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: UsColors.blueSurface,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: UsColors.primaryBlue),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                color: UsColors.primaryBlue,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconFromName(String iconName) {
    switch (iconName.toLowerCase()) {
      case 'home':
        return Icons.home_rounded;
      case 'apartment':
      case 'hotel':
        return Icons.apartment_rounded;
      case 'work':
      case 'business':
        return Icons.work_rounded;
      case 'school':
        return Icons.school_rounded;
      case 'favorite':
      case 'heart':
        return Icons.favorite_rounded;
      default:
        return Icons.place_rounded;
    }
  }

  void _showTogetherDetailSheet({
    required BuildContext context,
    required String myName,
    required String partnerName,
    required LatLng point,
    String? placeName,
    String? myBattery,
    String? partnerBattery,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFCE7F3), Color(0xFFFEE2E2)],
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: UsColors.primaryPink.withValues(alpha: 0.25),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.favorite_rounded,
                          color: Color(0xFFF43F5E),
                          size: 26,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Sedang Bersama',
                            style: TextStyle(
                              color: UsColors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            placeName != null
                                ? 'Di $placeName'
                                : 'Berada di lokasi yang sama (< 50 meter)',
                            style: const TextStyle(
                              color: UsColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFF1F5F9)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              myName,
                              style: const TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(Icons.battery_charging_full_rounded,
                                    size: 15, color: UsColors.primaryBlue),
                                const SizedBox(width: 4),
                                Text(
                                  myBattery ?? '100%',
                                  style: const TextStyle(
                                    color: UsColors.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 28,
                        color: const Color(0xFFE2E8F0),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              partnerName,
                              style: const TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(Icons.battery_charging_full_rounded,
                                    size: 15, color: UsColors.primaryPink),
                                const SizedBox(width: 4),
                                Text(
                                  partnerBattery ?? '—',
                                  style: const TextStyle(
                                    color: UsColors.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _showRecordDateDialog(context, placeName);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: UsColors.primaryPink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.bookmark_added_rounded, size: 20),
                  label: const Text(
                    'Catat Momen Kencan Hari Ini',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          InAppStreetViewScreen.open(
                            context,
                            latitude: point.latitude,
                            longitude: point.longitude,
                            title: 'Lokasi Berdua',
                            placeName: placeName,
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: const Icon(Icons.streetview_rounded,
                            color: UsColors.textPrimary, size: 18),
                        label: const Text(
                          'Street View',
                          style: TextStyle(
                            color: UsColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text(
                          'Tutup',
                          style: TextStyle(
                            color: UsColors.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showRecordDateDialog(BuildContext context, String? placeName) {
    final titleController = TextEditingController(
      text: placeName != null ? 'Kencan di $placeName' : 'Kencan Berdua',
    );
    showDialog<void>(
      context: context,
      builder: (dCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Row(
          children: [
            Icon(Icons.favorite_rounded, color: UsColors.primaryPink, size: 22),
            SizedBox(width: 8),
            Text(
              'Abadikan Kencan',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Simpan catatan pertemuan hari ini ke kalender kenangan kalian berdua.',
              style: TextStyle(fontSize: 13, color: UsColors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: titleController,
              decoration: InputDecoration(
                labelText: 'Judul Momen',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final title = titleController.text.trim();
              Navigator.of(dCtx).pop();
              if (title.isNotEmpty) {
                final couple = ref.read(activeCoupleStreamProvider).value;
                final currentUser = ref.read(currentUserStreamProvider).value;
                if (couple != null && currentUser != null) {
                  final dateIso = Formatters.toIsoDateString(DateTime.now());
                  await ref.read(momentsRepositoryProvider).addImportantDate(
                        coupleId: couple.coupleId,
                        creatorUid: currentUser.uid,
                        title: title,
                        dateIso: dateIso,
                        category: MomentCategory.custom,
                        isRecurringYearly: false,
                        note: placeName != null
                            ? 'Kencan bersama di $placeName'
                            : 'Kencan berdua',
                      );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Momen "$title" berhasil dicatat!'),
                        behavior: SnackBarBehavior.floating,
                        backgroundColor: UsColors.primaryPink,
                      ),
                    );
                  }
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: UsColors.primaryPink,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  void _showPointDetailSheet({
    required BuildContext context,
    required String name,
    required LatLng point,
    required String? placeName,
    String? motionStatus,
    required String? battery,
    required bool isMe,
    Color? pointColor,
  }) {
    final accentColor =
        pointColor ?? (isMe ? UsColors.primaryBlue : UsColors.primaryPink);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isMe ? Icons.person_rounded : Icons.favorite_rounded,
                        color: accentColor,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              color: UsColors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            motionStatus ??
                                placeName ??
                                'Koordinat: ${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}',
                            style: TextStyle(
                              color: motionStatus != null
                                  ? const Color(0xFF059669)
                                  : (placeName != null
                                      ? UsColors.primaryBlue
                                      : UsColors.textMuted),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (battery != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.battery_std_rounded,
                              size: 14,
                              color: UsColors.textPrimary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              battery,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: UsColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                // Tombol Street View 360 Panorama (In-App Sesuai Love8)
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    InAppStreetViewScreen.open(
                      context,
                      latitude: point.latitude,
                      longitude: point.longitude,
                      title: name,
                      placeName: placeName,
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: UsColors.primaryBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.streetview_rounded, size: 22),
                  label: const Text(
                    'Lihat Street View 360° (In-App)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Tombol Buka di Google Maps
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    ref.read(locationRepositoryProvider).openGoogleMaps(
                          latitude: point.latitude,
                          longitude: point.longitude,
                          label: name,
                        );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: UsColors.textPrimary,
                    side: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1.5,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(
                    Icons.map_rounded,
                    size: 22,
                    color: UsColors.textPrimary,
                  ),
                  label: const Text(
                    'Buka Navigasi di Google Maps',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showMapStyleSheet(
    BuildContext context,
    UserProfile user,
    CoupleSpace couple,
    UserLocationSettings? mySettings,
    LocationSample? myLoc,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Handle Bar
                    Center(
                      child: Container(
                        width: 42,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.layers_rounded,
                            color: Color(0xFF2563EB),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Mode Tampilan Peta',
                                style: TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Pilih gaya tampilan visual peta bersama',
                                style: TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // 2 Pilihan Mode Peta Handal (Tanpa Butuh API Key)
                    Row(
                      children: [
                        Expanded(
                          child: _buildMapModeCard(
                            mode: MapDisplayMode.standard,
                            isSelected:
                                _selectedMapMode == MapDisplayMode.standard,
                            onTap: () {
                              setState(() =>
                                  _selectedMapMode = MapDisplayMode.standard);
                              setSheetState(() {});
                              Navigator.of(ctx).pop();
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildMapModeCard(
                            mode: MapDisplayMode.satellite,
                            isSelected:
                                _selectedMapMode == MapDisplayMode.satellite,
                            onTap: () {
                              setState(() =>
                                  _selectedMapMode = MapDisplayMode.satellite);
                              setSheetState(() {});
                              Navigator.of(ctx).pop();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Opsi Pilih Tempat pada Peta ala Gojek
                    Material(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          final currentPos = myLoc != null
                              ? LatLng(myLoc.latitude, myLoc.longitude)
                              : _defaultMyPos;
                          final result = await PlacePickerDialog.show(
                            context,
                            initialPosition: currentPos,
                            initialRadius: 150,
                          );
                          if (result != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Tempat "${result.name}" berhasil dipilih pada koordinat ${result.latitude.toStringAsFixed(4)}, ${result.longitude.toStringAsFixed(4)}.',
                                ),
                              ),
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2563EB)
                                      .withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.add_location_alt_rounded,
                                  color: Color(0xFF2563EB),
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Pilih Lokasi Tempat pada Peta',
                                      style: TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Tentukan titik lokasi favorit ala Gojek',
                                      style: TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF94A3B8),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Opsi Praktis: Tetapkan Titik Rumah Saya
                    Material(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          if (myLoc != null) {
                            await _locRepo.updateLocationSettings(
                              uid: user.uid,
                              coupleId: couple.coupleId,
                              sharingEnabled: mySettings?.sharingEnabled ?? true,
                              homeLatitude: myLoc.latitude,
                              homeLongitude: myLoc.longitude,
                              homeRadiusMeters: 100,
                              homeLabel: 'Rumah',
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Titik Rumah berhasil diperbarui ke posisi Anda saat ini.',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.home_rounded,
                                  color: Color(0xFF10B981),
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Tetapkan Rumah di Posisi Saat Ini',
                                      style: TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Pusatkan lingkaran zona aman rumah',
                                      style: TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF94A3B8),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Opsi Keandalan Latar Belakang (Battery Optimization Whitelist ala Love8)
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () async {
                          Navigator.pop(ctx);
                          await _locRepo.requestIgnoreBatteryOptimizations();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Pilih "Tidak Dibatasi" (Unrestricted) agar pelacakan tetap berjalan lancar di latar belakang.',
                                ),
                                duration: Duration(seconds: 4),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.battery_charging_full_rounded,
                                  color: Color(0xFFD97706),
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Penghemat Baterai (Tetap Aktif)',
                                      style: TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Cegah HP mematikan pelacak saat layar mati',
                                      style: TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF94A3B8),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMapModeCard({
    required MapDisplayMode mode,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF2563EB)
                  : const Color(0xFFE2E8F0),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: mode.previewColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.black.withValues(alpha: 0.08),
                  ),
                ),
                child: Icon(
                  mode.icon,
                  color: mode == MapDisplayMode.satellite
                      ? Colors.white
                      : const Color(0xFF2563EB),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      mode.label,
                      style: TextStyle(
                        color: isSelected
                            ? const Color(0xFF2563EB)
                            : const Color(0xFF0F172A),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      mode.subtitle,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (isSelected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF2563EB),
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pelukis garis putus-putus vertikal (dotted line) khas timeline Love8
class _VerticalDottedLinePainter extends CustomPainter {
  final Color color;

  const _VerticalDottedLinePainter({
    this.color = const Color(0xFFCBD5E1),
  });

  static const double dotRadius = 1.4;
  static const double spacing = 3.6;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    double startY = 0;
    final centerX = size.width / 2;
    while (startY < size.height) {
      canvas.drawCircle(Offset(centerX, startY), dotRadius, paint);
      startY += dotRadius * 2 + spacing;
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalDottedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

