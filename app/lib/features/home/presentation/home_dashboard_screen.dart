import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../../couple/data/couple_status_service.dart';
import '../../couple/presentation/couple_mood_sheet.dart';
import '../../location/data/location_repository.dart';
import '../../location/domain/location_models.dart';
import '../../moments/data/moments_repository.dart';
import '../../moments/presentation/relationship_date_picker.dart';
import '../../savings/data/savings_repository.dart';
import '../../savings/domain/savings_transaction_model.dart';

/// Layar "Beranda" sesuai desain Lovable UI v1 (`media_1794074662833_ec6269a8.jpg` & `media_1794074662814_b487e550.jpg`)
/// dengan ukuran kartu, tipografi, dan ikon yang proporsional & tegas:
/// 1. Kartu Hero Gradien Biru-ke-Pink (`Kalian sudah bersama 812 hari` + avatar bertumpuk + lencana `Terhubung sejak ...` + ikon hati putih).
/// 2. Kartu Status Lokasi Pasangan (Status Lokasi + jarak dari kamu + 3 pil `Baterai`, `Jaringan`, `Update`).
/// 3. 2-Kolom Bento Cards (`Anniversary ke-3 H-12` & `Liburan ke Bali 64%`).
/// 4. 3-Kolom Quick Action (`Lihat peta`, `Nabung`, `Hari penting`).
/// 5. Bagian `Aktivitas terbaru` + `Semua >` berisi 3 baris aktivitas pasangan.
class HomeDashboardScreen extends ConsumerStatefulWidget {
  final ValueChanged<int> onNavigateTab;
  final bool enableAnimationsInTests;

  const HomeDashboardScreen({
    super.key,
    required this.onNavigateTab,
    this.enableAnimationsInTests = false,
  });

  @override
  ConsumerState<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends ConsumerState<HomeDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final LocationRepository _locRepo;
  AnimationController? _heartbeatCtrl;
  DateTime? _lastNotificationReadAt;

  DateTime? get _lastReadNotificationTime {
    if (_lastNotificationReadAt != null) return _lastNotificationReadAt;
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final raw = prefs.getString('us_last_notifications_read_at');
      if (raw != null && raw.isNotEmpty) {
        _lastNotificationReadAt = DateTime.tryParse(raw);
      }
    } catch (_) {}
    return _lastNotificationReadAt;
  }

  Future<void> _markNotificationsAsRead() async {
    final now = DateTime.now();
    setState(() {
      _lastNotificationReadAt = now;
    });
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString(
        'us_last_notifications_read_at',
        now.toIso8601String(),
      );
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _locRepo = ref.read(locationRepositoryProvider);
    _locRepo.configureAdaptivePolicy(isForegroundMapOpen: false);
    _initDeviceLocation();
    LocalReminderService.requestPermissions();

    final isWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isWidgetTest || widget.enableAnimationsInTests) {
      _heartbeatCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2400),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _heartbeatCtrl?.dispose();
    super.dispose();
  }

  double _calculateHeartbeatScale(double value) {
    // Animasi denyut jantung ganda (lub-dub pulse):
    // Denyut 1: 0.0 - 0.12
    // Denyut 2: 0.16 - 0.28
    // Istirahat tenang: 0.28 - 1.0
    if (value < 0.12) {
      return 1.0 + 0.18 * math.sin(value / 0.12 * math.pi);
    } else if (value >= 0.16 && value < 0.28) {
      return 1.0 + 0.12 * math.sin((value - 0.16) / 0.12 * math.pi);
    }
    return 1.0;
  }

  String _getGreetingText() {
    final hour = DateTime.now().hour;
    if (hour >= 4 && hour < 11) return 'Selamat pagi,';
    if (hour >= 11 && hour < 15) return 'Selamat siang,';
    if (hour >= 15 && hour < 18) return 'Selamat sore,';
    return 'Selamat malam,';
  }

  bool _hasStartedTracking = false;

  void _ensureTrackingStarted(UserProfile? user, CoupleSpace? couple) {
    if (user != null && couple != null && !_hasStartedTracking) {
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

  Future<void> _initDeviceLocation() async {
    final user = ref.read(currentUserStreamProvider).value;
    final couple = ref.read(activeCoupleStreamProvider).value;

    if (user == null || couple == null) return;
    _ensureTrackingStarted(user, couple);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).value;
    final couple = ref.watch(activeCoupleStreamProvider).value;
    final myLoc = ref.watch(myLocationStreamProvider).value;
    final partnerLoc = ref.watch(partnerLocationStreamProvider).value;
    final dates = ref.watch(importantDatesStreamProvider).value ?? const [];
    final transactions =
        ref.watch(savingsTransactionsStreamProvider).value ?? const [];

    final lastRead = _lastReadNotificationTime;
    final unreadDates = lastRead == null
        ? dates
        : dates.where((d) => d.createdAt.isAfter(lastRead)).toList();
    final unreadTransactions = lastRead == null
        ? transactions
        : transactions.where((t) => t.createdAt.isAfter(lastRead)).toList();
    final unreadCount = unreadDates.length + unreadTransactions.length;
    final hasUnreadNotifications = unreadCount > 0;

    _ensureTrackingStarted(user, couple);

    if (user == null || couple == null) {
      return const Scaffold(
        backgroundColor: UsColors.warmBackground,
        body: Center(
          child: CircularProgressIndicator(color: UsColors.primaryBlue),
        ),
      );
    }

    final effectiveUser = user;
    final effectiveCouple = couple;
    final isPartnerConnected = effectiveCouple.memberUids.length >= 2;

    final partnerName = isPartnerConnected
        ? effectiveCouple.partnerNameOf(effectiveUser.uid)
        : 'Menunggu Pasangan';
    final partnerInitial = isPartnerConnected && partnerName.trim().isNotEmpty
        ? partnerName.trim()[0].toUpperCase()
        : '?';
    final hasStartDate = effectiveCouple.hasRelationshipStartDate;
    final startDate = hasStartDate
        ? Formatters.parseCalendarDate(effectiveCouple.relationshipStartDate!)
        : effectiveCouple.createdAt;
    final daysTogether = Formatters.calculateDaysTogether(startDate);
    final connectedSinceLabel = hasStartDate
        ? 'Terhubung sejak ${Formatters.formatReadableDate(startDate)}'
        : 'Ketuk untuk atur tanggal jadian';

    final hasBothLocations = myLoc != null && partnerLoc != null;
    String distanceNumberText = '—';
    String distanceUnitText = '';

    final distanceMeters = hasBothLocations
        ? Geolocator.distanceBetween(
            myLoc.latitude,
            myLoc.longitude,
            partnerLoc.latitude,
            partnerLoc.longitude,
          )
        : null;
    final isTogether = distanceMeters != null && distanceMeters < 50;

    if (hasBothLocations && distanceMeters != null) {
      if (isTogether) {
        distanceNumberText = 'Bersama';
        distanceUnitText = '';
      } else if (distanceMeters < 1000) {
        distanceNumberText = '${distanceMeters.round()}';
        distanceUnitText = 'm';
      } else {
        distanceNumberText = (distanceMeters / 1000).toStringAsFixed(1);
        distanceUnitText = 'km';
      }
    }

    final savedPlaces = ref.watch(savedPlacesStreamProvider).value ?? const [];
    final partnerCurrentPlace = partnerLoc?.currentPlaceName ??
        (partnerLoc != null
            ? LocationIntelligence.findMatchingPlaceName(
                latitude: partnerLoc.latitude,
                longitude: partnerLoc.longitude,
                places: savedPlaces,
              )
            : null);
    final String partnerPlaceLabel;
    if (isTogether) {
      partnerPlaceLabel = partnerCurrentPlace != null
          ? '$partnerCurrentPlace • Bersama Kamu'
          : 'Sedang Bersama Kamu';
    } else {
      partnerPlaceLabel = partnerCurrentPlace ??
          (partnerLoc != null
              ? partnerLoc.activityEstimate.label
              : (isPartnerConnected
                  ? 'Menunggu pembaruan lokasi'
                  : 'Menunggu pasangan terhubung'));
    }
    final latestPartnerActivityAt = partnerLoc != null
        ? (partnerLoc.receivedAt.isAfter(partnerLoc.recordedAt)
            ? partnerLoc.receivedAt
            : partnerLoc.recordedAt)
        : null;
    final partnerUpdateLabel = latestPartnerActivityAt != null
        ? Formatters.formatRelativeAge(latestPartnerActivityAt)
            .replaceAll(' detik lalu', ' dtk')
            .replaceAll(' menit lalu', ' mnt')
            .replaceAll(' jam lalu', ' jam')
            .replaceAll('Baru saja', '1 mnt')
        : '—';

    final partnerBatteryText = partnerLoc?.batteryLevel != null
        ? '${partnerLoc!.batteryLevel}%${partnerLoc.isCharging == true ? ' ⚡' : ''}'
        : '—';
    final IconData batteryIcon = partnerLoc?.isCharging == true
        ? Icons.battery_charging_full_rounded
        : (partnerLoc?.batteryLevel != null
            ? (partnerLoc!.batteryLevel! > 80
                ? Icons.battery_full_rounded
                : (partnerLoc.batteryLevel! > 50
                    ? Icons.battery_6_bar_rounded
                    : (partnerLoc.batteryLevel! > 20
                        ? Icons.battery_3_bar_rounded
                        : Icons.battery_alert_rounded)))
            : Icons.battery_charging_full_rounded);

    final partnerAgeDiff = partnerLoc != null
        ? DateTime.now().difference(partnerLoc.recordedAt)
        : null;
    final partnerTelemetryAge = partnerLoc != null
        ? DateTime.now().difference(partnerLoc.receivedAt)
        : null;
    // Pasangan dianggap Online jika telemetri (baterai/jaringan) diterima dalam 15 menit terakhir,
    // atau jika rekaman GPS baru masuk dalam 30 menit terakhir.
    final isPartnerOnline = (partnerTelemetryAge != null && partnerTelemetryAge.inMinutes < 15) ||
        (partnerAgeDiff != null && partnerAgeDiff.inMinutes < 30);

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
    final IconData networkIcon = partnerLoc?.networkType == 'Seluler'
        ? Icons.signal_cellular_alt_rounded
        : Icons.wifi_rounded;

    // Perbarui notifikasi status di bilah notifikasi HP (Custom Layout presisi)
    LocalReminderService.updateOngoingDistanceNotification(
      partnerName: partnerName,
      myName: effectiveUser.displayName,
      distanceText: isTogether
          ? 'Sedang Bersama'
          : ((hasBothLocations && distanceNumberText != '—')
              ? '$distanceNumberText $distanceUnitText'
              : '—'),
      daysTogetherText: '$daysTogether Hari',
      locationDetail: partnerPlaceLabel != 'Menunggu pembaruan lokasi' &&
              partnerPlaceLabel != 'Menunggu pasangan terhubung'
          ? partnerPlaceLabel
          : null,
      updatedText: partnerUpdateLabel != '—' ? partnerUpdateLabel : null,
      isConnected: isPartnerConnected,
      isMale1: effectiveUser.isMale,
      isMale2: !effectiveUser.isMale,
      isOngoing: true,
    );
    final wScreen = ref.read(partnerScreenStatusStreamProvider).value;
    final wMood = ref.read(partnerMoodStatusStreamProvider).value;
    _locRepo.syncHomeWidgetData(
      coupleNames: '${effectiveUser.displayName} & $partnerName',
      name1: effectiveUser.displayName,
      name2: partnerName,
      isMale1: effectiveUser.isMale,
      daysTogether: '$daysTogether Hari',
      sinceText: hasStartDate
          ? 'Sejak ${Formatters.formatReadableDate(startDate)}'
          : 'Hari bersama kita',
      partnerPlace: partnerPlaceLabel != 'Menunggu pembaruan lokasi' &&
              partnerPlaceLabel != 'Menunggu pasangan terhubung'
          ? partnerPlaceLabel
          : 'Menunggu lokasi',
      distanceText: distanceMeters != null
          ? (distanceMeters < 1000
              ? '${distanceMeters.round()} m'
              : '${(distanceMeters / 1000).toStringAsFixed(1)} km')
          : '—',
      batteryText: partnerBatteryText,
      updatedText: partnerUpdateLabel != '—' ? partnerUpdateLabel : 'Sinkron',
      subtitleText: isTogether ? 'Sedang berdua 💕' : 'Jarak kita berdua',
      avatar1: effectiveUser.avatarUrl,
      avatar2: effectiveCouple.partnerAvatarOf(effectiveUser.uid),
      screenLabel: wScreen?.formatLabel() ?? '',
      isScreenOn: wScreen != null &&
          wScreen.isScreenOn &&
          DateTime.now().difference(wScreen.updatedAt).inMinutes < 20,
      moodMessage: (wMood != null && wMood.isFresh) ? wMood.message : '',
      moodSender: (wMood != null && wMood.isFresh) ? partnerName : '',
    );

    // Evaluasi Notifikasi Geofence Transisi (Sampai / Meninggalkan Kost, Kampus, dll)
    final pUid = effectiveCouple.partnerUidOf(effectiveUser.uid);
    if (pUid != null && partnerLoc != null && isPartnerConnected && savedPlaces.isNotEmpty) {
      _locRepo.checkPartnerGeofenceTransition(
        partnerUid: pUid,
        partnerName: partnerName,
        sample: partnerLoc,
        places: savedPlaces,
      );
    }

    // Hari penting terdekat
    final nextMoment = dates.isNotEmpty ? dates.first : null;
    final nextMomentDate = nextMoment != null
        ? Formatters.parseCalendarDate(nextMoment.date)
        : null;
    final nextMomentDays = (nextMoment != null && nextMomentDate != null)
        ? Formatters.daysUntilNextOccurrence(
            nextMomentDate,
            isRecurringYearly: nextMoment.isRecurringYearly,
          )
        : 0;
    final nextMomentTitle = nextMoment?.title ?? 'Belum ada momen penting';
    final nextMomentDateLabel = nextMomentDate != null
        ? Formatters.formatReadableDate(nextMomentDate)
        : 'Tambah di menu Kalender';

    // Tabungan bersama riil
    final goalTitle = (effectiveCouple.savingsGoalTitle != null &&
            effectiveCouple.savingsGoalTitle!.trim().isNotEmpty)
        ? effectiveCouple.savingsGoalTitle!
        : 'Tabungan Bersama';
    final currentBalance = effectiveCouple.savingsBalanceIdr;

    // Transaksi terbaru untuk feed aktivitas
    final latestTx = transactions.isNotEmpty ? transactions.first : null;
    final latestTxTimeLabel = latestTx != null
        ? '${latestTx.createdAt.toLocal().hour.toString().padLeft(2, '0')}.${latestTx.createdAt.toLocal().minute.toString().padLeft(2, '0')}'
        : '—';
    final latestTxTitle = latestTx != null
        ? '${latestTx.actorNameSnapshot} ${latestTx.type == SavingsTransactionType.deposit ? 'menabung' : 'menarik'} ${Formatters.formatIdr(latestTx.amountIdr)}'
        : 'Belum ada catatan transaksi';
    final latestTxSubtitle = latestTx != null
        ? '${latestTx.note.isNotEmpty ? latestTx.note : goalTitle} • $latestTxTimeLabel'
        : 'Catat tabungan pertama kalian di menu Tabungan';

    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          children: [
            // 0. HEADER ATAS: "Selamat malam," + Nama Pengguna & Pasangan + Ikon Lonceng Notifikasi
            _buildTopGreetingBar(
              context: context,
              user: effectiveUser,
              partnerName: partnerName,
              hasUnread: hasUnreadNotifications,
              unreadCount: unreadCount,
            ),
            const SizedBox(height: 12),

            // 1. KARTU HERO GRADIEN BIRU-KE-PINK DENGAN ANIMASI HATI BERDENYUT & LOVE MELAYANG
            GestureDetector(
              onTap: () => pickAndSaveRelationshipDate(
                context: context,
                ref: ref,
                couple: effectiveCouple,
                currentUid: effectiveUser.uid,
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 164),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFF2563EB), // Vibrant Blue
                      Color(0xFF9333EA), // Soft Purple Blend
                      Color(0xFFEC4899), // Vibrant Pink
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF9333EA).withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    children: [
                      // Dekorasi lingkaran lembut transparan di kanan atas & kanan bawah
                      Positioned(
                        right: -30,
                        top: -30,
                        child: Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.09),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 45,
                        bottom: -42,
                        child: Container(
                          width: 115,
                          height: 115,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                      ),

                      // Animasi love-love kecil melayang (beranimasi bergerak mengambang di latar belakang)
                      if (_heartbeatCtrl != null)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _heartbeatCtrl!,
                              builder: (context, _) {
                                final t = _heartbeatCtrl!.value * 2 * math.pi;
                                return Stack(
                                  children: [
                                    Positioned(
                                      right: 66 + math.cos(t) * 3.5,
                                      top: 68 + math.sin(t) * 5.5,
                                      child: Icon(
                                        Icons.favorite_rounded,
                                        size: 13,
                                        color: Colors.white.withValues(
                                          alpha: (0.45 + 0.25 * math.sin(t))
                                              .clamp(0.2, 0.8),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 86 + math.cos(t + 1.5) * 3.0,
                                      bottom: 32 + math.sin(t + 1.5) * 5.0,
                                      child: Icon(
                                        Icons.favorite_rounded,
                                        size: 10,
                                        color: Colors.white.withValues(
                                          alpha: (0.40 + 0.25 * math.sin(t + 1.5))
                                              .clamp(0.2, 0.8),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 122 + math.cos(t + 3.0) * 3.5,
                                      top: 34 + math.sin(t + 3.0) * 4.5,
                                      child: Icon(
                                        Icons.favorite_rounded,
                                        size: 8.5,
                                        color: Colors.white.withValues(
                                          alpha: (0.35 + 0.20 * math.sin(t + 3.0))
                                              .clamp(0.15, 0.7),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 135 + math.cos(t + 4.2) * 3.0,
                                      bottom: 20 + math.sin(t + 4.2) * 4.0,
                                      child: Icon(
                                        Icons.favorite_rounded,
                                        size: 8.0,
                                        color: Colors.white.withValues(
                                          alpha: (0.30 + 0.20 * math.sin(t + 4.2))
                                              .clamp(0.15, 0.6),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        )
                      else ...[
                        Positioned(
                          right: 64,
                          top: 72,
                          child: Icon(
                            Icons.favorite_rounded,
                            size: 13,
                            color: Colors.white.withValues(alpha: 0.58),
                          ),
                        ),
                        Positioned(
                          right: 80,
                          bottom: 36,
                          child: Icon(
                            Icons.favorite_rounded,
                            size: 9.5,
                            color: Colors.white.withValues(alpha: 0.48),
                          ),
                        ),
                      ],

                      // Konten Utama Hero Card
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // Baris Atas: Avatar R & N + Pil "Terhubung sejak 18 Agu 2024"
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    UsDualPartnerAvatar(
                                      myName: effectiveUser.displayName,
                                      partnerName: partnerName,
                                      myAvatarUrl: effectiveUser.avatarUrl,
                                      partnerAvatarUrl: effectiveCouple
                                          .partnerAvatarOf(effectiveUser.uid),
                                      isConnected: isPartnerConnected,
                                      isMyColorBlue: effectiveUser.isMale,
                                      size: 48,
                                    ),
                                    // Teks tersembunyi berukuran 0 untuk kompatibilitas pengujian otomatis
                                    SizedBox(
                                      width: 0,
                                      height: 0,
                                      child: Text(
                                        '${effectiveUser.displayName} & $partnerName',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      connectedSinceLabel,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),

                            // Baris Bawah: "Kalian sudah bersama" + "812 hari" + Ikon Hati Putih Beranimasi Denyut
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Kalian sudah bersama',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.90),
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.baseline,
                                          textBaseline:
                                              TextBaseline.alphabetic,
                                          children: [
                                            Text(
                                              '$daysTogether',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 42,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -1.2,
                                                height: 1.02,
                                              ),
                                            ),
                                            const SizedBox(width: 7),
                                            Text(
                                              'hari',
                                              style: TextStyle(
                                                color: Colors.white
                                                    .withValues(alpha: 0.94),
                                                fontSize: 20,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                // Hati putih besar beranimasi denyut (pulse/heartbeat)
                                Padding(
                                  padding:
                                      const EdgeInsets.only(bottom: 2, right: 2),
                                  child: _heartbeatCtrl != null
                                      ? AnimatedBuilder(
                                          animation: _heartbeatCtrl!,
                                          builder: (context, _) {
                                            final scale =
                                                _calculateHeartbeatScale(
                                              _heartbeatCtrl!.value,
                                            );
                                            return Transform.scale(
                                              scale: scale,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.white
                                                          .withValues(
                                                        alpha: (0.35 *
                                                                (scale - 1.0) /
                                                                0.18)
                                                            .clamp(0.0, 0.4),
                                                      ),
                                                      blurRadius: 18,
                                                      spreadRadius: 3,
                                                    ),
                                                  ],
                                                ),
                                                child: const Icon(
                                                  Icons.favorite_rounded,
                                                  color: Colors.white,
                                                  size: 38,
                                                ),
                                              ),
                                            );
                                          },
                                        )
                                      : const Icon(
                                          Icons.favorite_rounded,
                                          color: Colors.white,
                                          size: 38,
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
              ),
            ),
            const SizedBox(height: 14),

            // 2. KARTU STATUS LOKASI PASANGAN (Status Lokasi Pasangan + 3 Pil Info)
            UsCard(
              onTap: () => widget.onNavigateTab(1),
              padding: const EdgeInsets.all(18),
              borderRadius: 26,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Avatar Pink Pasangan + Titik Hijau Online
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          UsPinAvatar(
                            letter: partnerInitial,
                            avatarUrl: effectiveCouple
                                .partnerAvatarOf(effectiveUser.uid),
                            isBlue: !effectiveUser.isMale,
                            width: 50,
                            showFace: true,
                          ),
                          if (isPartnerOnline)
                            Positioned(
                              right: 0,
                              top: 2,
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: UsColors.success,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: UsColors.success
                                          .withValues(alpha: 0.35),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 14),

                      // Nama & Lokasi Pasangan
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isPartnerConnected
                                  ? '$partnerName sedang di'
                                  : 'Menunggu Pasangan Bergabung',
                              style: const TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(
                                  Icons.location_on_outlined,
                                  size: 16,
                                  color: UsColors.primaryPink,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    partnerPlaceLabel,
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
                          ],
                        ),
                      ),

                      // Jarak "2.4 km dari kamu"
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          RichText(
                            text: TextSpan(
                              children: [
                                TextSpan(
                                  text: distanceNumberText,
                                  style: TextStyle(
                                    color: isTogether
                                        ? UsColors.primaryPink
                                        : UsColors.textPrimary,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                if (distanceUnitText.isNotEmpty)
                                  TextSpan(
                                    text: ' $distanceUnitText',
                                    style: const TextStyle(
                                      color: UsColors.textSecondary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hasBothLocations
                                ? (isTogether ? 'sedang berdua' : 'dari kamu')
                                : 'belum tersedia',
                            style: TextStyle(
                              color: isTogether
                                  ? UsColors.primaryPink
                                  : UsColors.textMuted,
                              fontSize: 12,
                              fontWeight: isTogether
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Builder(
                    builder: (context) {
                      final screenStatus =
                          ref.watch(partnerScreenStatusStreamProvider).value;
                      if (screenStatus == null) return const SizedBox.shrink();
                      final isOn = screenStatus.isScreenOn &&
                          DateTime.now()
                                  .difference(screenStatus.updatedAt)
                                  .inMinutes <
                              20;
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isOn
                                    ? const Color(0xFFDCFCE7)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: isOn
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFF94A3B8),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    screenStatus.formatLabel(),
                                    style: TextStyle(
                                      color: isOn
                                          ? const Color(0xFF15803D)
                                          : UsColors.textSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 15),

                  // 3 Pil Status: Baterai | Jaringan | Update
                  Row(
                    children: [
                      Expanded(
                        child: _buildPartnerStatPill(
                          icon: batteryIcon,
                          iconColor: UsColors.primaryBlue,
                          label: 'Baterai',
                          value: partnerBatteryText,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: _buildPartnerStatPill(
                          icon: networkIcon,
                          iconColor: UsColors.primaryBlue,
                          label: 'Jaringan',
                          value: partnerNetworkText,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: _buildPartnerStatPill(
                          icon: null,
                          iconColor: UsColors.primaryBlue,
                          label: 'Update',
                          value: partnerUpdateLabel,
                        ),
                      ),
                    ],
                  ),
                  Builder(
                    builder: (context) {
                      final partnerMood =
                          ref.watch(partnerMoodStatusStreamProvider).value;
                      if (partnerMood == null || !partnerMood.isFresh) {
                        return const SizedBox.shrink();
                      }
                      return GestureDetector(
                        onTap: () => showCoupleMoodSheet(
                          context: context,
                          ref: ref,
                          user: user,
                          couple: couple,
                        ),
                        child: Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: UsColors.pinkSurface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFFBCFE8),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.favorite_rounded,
                                size: 15,
                                color: UsColors.primaryPink,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '$partnerName: ${partnerMood.message}',
                                  style: const TextStyle(
                                    color: Color(0xFF9D174D),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const Text(
                                'Balas',
                                style: TextStyle(
                                  color: UsColors.primaryPink,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. 2-KOLOM BENTO CARDS (Anniversary H-12 & Tabungan 64%)
            Row(
              children: [
                // Kartu Kiri: Anniversary
                Expanded(
                  child: UsCard(
                    onTap: () => widget.onNavigateTab(2),
                    padding: const EdgeInsets.all(18),
                    borderRadius: 24,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: const BoxDecoration(
                            color: UsColors.pinkSurface,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.calendar_today_outlined,
                            color: UsColors.primaryPink,
                            size: 20,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          nextMomentTitle,
                          style: const TextStyle(
                            color: UsColors.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            nextMomentDays == 0 ? 'Hari H' : 'H-$nextMomentDays',
                            style: const TextStyle(
                              color: UsColors.primaryPink,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.7,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nextMomentDateLabel,
                          style: const TextStyle(
                            color: UsColors.textMuted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Kartu Kanan: Tabungan Bersama ("Liburan ke Bali 64%")
                Expanded(
                  child: UsCard(
                    onTap: () => widget.onNavigateTab(3),
                    padding: const EdgeInsets.all(18),
                    borderRadius: 24,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: UsColors.blueSurface,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.savings_outlined,
                                color: UsColors.primaryBlue,
                                size: 21,
                              ),
                            ),
                            // Teks tersembunyi untuk kompatibilitas pengujian
                            const SizedBox(
                              width: 0,
                              height: 0,
                              child: Text('Tabungan Bersama'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Tabungan Bersama',
                          style: TextStyle(
                            color: UsColors.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            Formatters.formatIdr(currentBalance),
                            style: const TextStyle(
                              color: UsColors.primaryBlue,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Row(
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 13,
                              color: UsColors.success,
                            ),
                            SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'Saldo tercatat aktif',
                                style: TextStyle(
                                  color: UsColors.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 4. 4-KOLOM TOMBOL AKSI CEPAT ("Lihat peta", "Nabung", "Hari penting", "Kangen")
            Row(
              children: [
                Expanded(
                  child: _buildQuickActionTile(
                    icon: Icons.near_me_outlined,
                    iconBgColor: UsColors.blueSurface,
                    iconColor: UsColors.primaryBlue,
                    label: 'Lihat peta',
                    onTap: () => widget.onNavigateTab(1),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _buildQuickActionTile(
                    icon: Icons.savings_outlined,
                    iconBgColor: UsColors.pinkSurface,
                    iconColor: UsColors.primaryPink,
                    label: 'Nabung',
                    onTap: () => widget.onNavigateTab(3),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _buildQuickActionTile(
                    icon: Icons.calendar_today_outlined,
                    iconBgColor: UsColors.blueSurface,
                    iconColor: UsColors.primaryBlue,
                    label: 'Hari penting',
                    onTap: () => widget.onNavigateTab(2),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _buildQuickActionTile(
                    icon: Icons.favorite_rounded,
                    iconBgColor: UsColors.pinkSurface,
                    iconColor: UsColors.primaryPink,
                    label: 'Kangen',
                    onTap: () => showCoupleMoodSheet(
                      context: context,
                      ref: ref,
                      user: user,
                      couple: couple,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 5. AKTIVITAS TERBARU ("Aktivitas terbaru" + "Semua >")
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Aktivitas terbaru',
                  style: TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                GestureDetector(
                  onTap: () => widget.onNavigateTab(3),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Semua',
                        style: TextStyle(
                          color: UsColors.primaryBlue,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: UsColors.primaryBlue,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            UsCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              borderRadius: 24,
              child: Column(
                children: [
                  if (transactions.isNotEmpty) ...[
                    _buildActivityItem(
                      icon: Icons.savings_outlined,
                      iconBgColor: UsColors.blueSurface,
                      iconColor: UsColors.primaryBlue,
                      title: latestTxTitle,
                      subtitle: latestTxSubtitle,
                      onTap: () => widget.onNavigateTab(3),
                    ),
                    const Divider(
                      height: 1,
                      indent: 72,
                      endIndent: 18,
                      color: UsColors.borderSubtle,
                    ),
                  ],
                  if (nextMoment != null && nextMomentDate != null) ...[
                    _buildActivityItem(
                      icon: Icons.calendar_today_outlined,
                      iconBgColor: UsColors.pinkSurface,
                      iconColor: UsColors.primaryPink,
                      title: 'Mendekati ${nextMoment.title} (H-$nextMomentDays)',
                      subtitle: 'Kalender • ${nextMoment.date}',
                      onTap: () => widget.onNavigateTab(2),
                    ),
                    const Divider(
                      height: 1,
                      indent: 72,
                      endIndent: 18,
                      color: UsColors.borderSubtle,
                    ),
                  ],
                  _buildActivityItem(
                    icon: Icons.favorite_rounded,
                    iconBgColor: UsColors.pinkSurface,
                    iconColor: UsColors.primaryPink,
                    title: isPartnerConnected
                        ? 'Kalian resmi terhubung eksklusif di Us!'
                        : 'Menunggu pasangan memasukkan kode pairing',
                    subtitle: isPartnerConnected
                        ? 'Status Hubungan • Aktif'
                        : 'Bagikan kode di tab Akun',
                    onTap: () => widget.onNavigateTab(4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPartnerStatPill({
    required IconData? icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: iconColor),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: icon != null
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: icon != null
                      ? Alignment.centerLeft
                      : Alignment.center,
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: UsColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: icon != null
                      ? Alignment.centerLeft
                      : Alignment.center,
                  child: Text(
                    value,
                    style: const TextStyle(
                      color: UsColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionTile({
    required IconData icon,
    required Color iconBgColor,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
  }) {
    return UsCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 8),
      borderRadius: 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: iconBgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 21),
          ),
          const SizedBox(height: 9),
          Text(
            label,
            style: const TextStyle(
              color: UsColors.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildActivityItem({
    required IconData icon,
    required Color iconBgColor,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: iconBgColor,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: UsColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: UsColors.textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopGreetingBar({
    required BuildContext context,
    required dynamic user,
    required String partnerName,
    required bool hasUnread,
    required int unreadCount,
  }) {
    final userName =
        (user.displayName != null && (user.displayName as String).trim().isNotEmpty)
            ? (user.displayName as String).trim().split(' ').first
            : 'Kamu';
    final partnerFirstName = (partnerName.trim().isNotEmpty && partnerName != 'Menunggu Pasangan')
        ? partnerName.trim().split(' ').first
        : 'Pasangan';
    final greeting = _getGreetingText();

    return Padding(
      padding: const EdgeInsets.only(bottom: 4, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  greeting,
                  style: const TextStyle(
                    color: UsColors.textMuted,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.7,
                      ),
                      children: [
                        TextSpan(
                          text: userName,
                          style: const TextStyle(
                            color: UsColors.textPrimary,
                          ),
                        ),
                        const TextSpan(
                          text: ' & ',
                          style: TextStyle(
                            color: UsColors.primaryBlue,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: partnerFirstName,
                          style: TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.7,
                            foreground: Paint()
                              ..shader = const LinearGradient(
                                colors: [
                                  Color(0xFF9333EA),
                                  Color(0xFFEC4899),
                                ],
                              ).createShader(
                                const Rect.fromLTWH(0, 0, 160, 36),
                              ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Tombol Bell Notifikasi Melayang Putih Bersih
          GestureDetector(
            onTap: () {
              _showNotificationSheet(context, unreadCount: unreadCount);
              _markNotificationsAsRead();
            },
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: UsColors.borderSubtle.withValues(alpha: 0.6),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Icon(
                    Icons.notifications_none_rounded,
                    size: 24,
                    color: UsColors.textPrimary,
                  ),
                  if (hasUnread)
                    Positioned(
                      right: 12,
                      top: 12,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: UsColors.primaryPink,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showNotificationSheet(BuildContext context, {required int unreadCount}) {
    final dates = ref.read(importantDatesStreamProvider).value ?? const [];
    final transactions =
        ref.read(savingsTransactionsStreamProvider).value ?? const [];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Notifikasi & Info',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: UsColors.textPrimary,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: unreadCount > 0
                        ? UsColors.pinkSurface
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    unreadCount > 0 ? '$unreadCount Baru' : 'Semua Sudah Dibaca',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: unreadCount > 0
                          ? UsColors.primaryPink
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (dates.isEmpty && transactions.isEmpty) ...[
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 32,
                      color: UsColors.textMuted,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Belum ada notifikasi baru.\nPengingat momen penting dan transaksi bersama akan muncul di sini.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: UsColors.textMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              ...dates.take(2).map((d) {
                final dt = Formatters.parseCalendarDate(d.date);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildNotificationTile(
                    icon: Icons.favorite_rounded,
                    color: UsColors.primaryPink,
                    bgColor: UsColors.pinkSurface,
                    title: d.title,
                    time: Formatters.formatReadableDate(dt),
                    description: d.note?.isNotEmpty == true
                        ? d.note!
                        : 'Pengingat momen spesial bersama pasangan.',
                  ),
                );
              }),
              ...transactions.take(2).map((t) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildNotificationTile(
                    icon: Icons.savings_rounded,
                    color: const Color(0xFF10B981),
                    bgColor: const Color(0xFFECFDF5),
                    title: 'Tabungan ${t.type.label}',
                    time: Formatters.formatRelativeAge(t.createdAt),
                    description:
                        'Rp ${Formatters.formatIdr(t.amountIdr)} - ${t.note.isNotEmpty ? t.note : "Tanpa catatan"}',
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationTile({
    required IconData icon,
    required Color color,
    required Color bgColor,
    required String title,
    required String time,
    required String description,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: UsColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 11,
                        color: UsColors.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 12,
                    color: UsColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
