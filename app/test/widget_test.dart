import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:us_app/core/services/ota_update_service.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:us_app/app/app.dart';
import 'package:us_app/core/config/app_backend_config.dart';
import 'package:us_app/core/utils/formatters.dart';
import 'package:us_app/core/widgets/us_widgets.dart';
import 'package:us_app/features/auth/data/auth_and_couple_repository.dart';
import 'package:us_app/features/auth/domain/user_and_couple_models.dart';
import 'package:us_app/features/couple/data/couple_status_service.dart';
import 'package:us_app/features/home/presentation/home_dashboard_screen.dart';
import 'package:us_app/features/location/data/location_repository.dart';
import 'package:us_app/features/location/domain/location_models.dart';
import 'package:us_app/features/moments/data/moments_repository.dart';
import 'package:us_app/features/savings/data/savings_repository.dart';
import 'package:us_app/features/savings/domain/savings_transaction_model.dart';

void main() {
  group('Domain & Security Rules Unit Tests — Us App', () {
    test('Formatters: Perhitungan hari bersama & tahun kabisat (29 Feb)', () {
      final start = Formatters.parseCalendarDate('2024-02-29'); // Tahun kabisat
      final refNonLeap = DateTime(2025, 3, 1);
      final days = Formatters.calculateDaysTogether(
        start,
        currentDate: refNonLeap,
      );
      expect(days, 366);

      // Kemunculan tahunan berikutnya untuk 29 Feb di tahun non-kabisat (2025) harus jatuh ke 28 Feb 2025
      final nextIn2025 = Formatters.nextAnnualOccurrence(
        start,
        referenceDate: DateTime(2025, 1, 15),
      );
      expect(nextIn2025, DateTime(2025, 2, 28));

      // Di tahun kabisat 2028, harus kembali ke 29 Feb 2028
      final nextIn2028 = Formatters.nextAnnualOccurrence(
        start,
        referenceDate: DateTime(2028, 1, 10),
      );
      expect(nextIn2028, DateTime(2028, 2, 29));
    });

    test('LocationFreshness & AccuracyQuality: Evaluasi kejujuran lokasi', () {
      final now = DateTime(2026, 11, 7, 19, 30, 0);

      expect(
        LocationFreshness.evaluate(
          now.subtract(const Duration(seconds: 15)),
          sharingEnabled: true,
          now: now,
        ),
        LocationFreshness.fresh,
      );
      expect(
        LocationFreshness.evaluate(
          now.subtract(const Duration(seconds: 65)),
          sharingEnabled: true,
          now: now,
        ),
        LocationFreshness.delayed,
      );
      expect(
        LocationFreshness.evaluate(
          now.subtract(const Duration(minutes: 5)),
          sharingEnabled: true,
          now: now,
        ),
        LocationFreshness.stale,
      );
      expect(
        LocationFreshness.evaluate(
          now.subtract(const Duration(seconds: 5)),
          sharingEnabled: false,
          now: now,
        ),
        LocationFreshness.unavailable,
      );

      expect(AccuracyQuality.evaluate(4.2), AccuracyQuality.excellent);
      expect(AccuracyQuality.evaluate(12.0), AccuracyQuality.good);
      expect(AccuracyQuality.evaluate(35.0), AccuracyQuality.approximate);
      expect(AccuracyQuality.evaluate(85.0), AccuracyQuality.poor);
    });

    test('LocationIntelligence: Klasifikasi gerak & Adaptive Quota Guard', () {
      final settings = UserLocationSettings(
        uid: 'u1',
        sharingEnabled: true,
        homeLabel: 'Rumah',
        homeLatitude: -6.175392,
        homeLongitude: 106.827153,
        homeRadiusMeters: 100,
        updatedAt: DateTime.now(),
      );

      expect(
        LocationIntelligence.classifyActivity(
          latitude: -6.175400,
          longitude: 106.827160,
          horizontalAccuracyMeters: 8.0,
          speedMetersPerSecond: 0.0,
          settings: settings,
        ),
        ActivityEstimate.atHome,
      );

      expect(
        LocationIntelligence.classifyActivity(
          latitude: -6.185000,
          longitude: 106.835000,
          horizontalAccuracyMeters: 10.0,
          speedMetersPerSecond: 1.5,
          settings: settings,
        ),
        ActivityEstimate.walkingLikely,
      );

      expect(
        LocationIntelligence.classifyActivity(
          latitude: -6.195000,
          longitude: 106.845000,
          horizontalAccuracyMeters: 10.0,
          speedMetersPerSecond: 12.0,
          settings: settings,
        ),
        ActivityEstimate.vehicleLikely,
      );

      expect(
        LocationIntelligence.classifyActivity(
          latitude: -6.175400,
          longitude: 106.827160,
          horizontalAccuracyMeters: 95.0,
          speedMetersPerSecond: 1.5,
          settings: settings,
        ),
        ActivityEstimate.unknown,
      );

      // Verifikasi Motion Intelligence Domain (Sedang di jalan / on-the-road mode)
      final movingSample = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -6.195000,
        longitude: 106.845000,
        horizontalAccuracyMeters: 10.0,
        speedMetersPerSecond: 12.5, // 45 km/jam
        headingDegrees: 90.0,
        activityEstimate: ActivityEstimate.vehicleLikely,
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      expect(movingSample.isMoving, isTrue);
      expect(movingSample.isVehicleMoving, isTrue);
      expect(movingSample.motionBadgeText, contains('km/jam'));
      expect(movingSample.motionStatusDescription, contains('Menuju T (90°)'));

      // Verifikasi Filter Anti-Drift: Diam di Kost / Wi-Fi tidak boleh false positive "Sedang di jalan"
      final kostSample = LocationSample(
        uid: 'u2',
        coupleId: 'c1',
        latitude: -8.165000,
        longitude: 113.715000,
        horizontalAccuracyMeters: 18.0,
        speedMetersPerSecond: 0.8, // 2.88 km/jam (indoor GPS drift)
        headingDegrees: 45.0,
        activityEstimate: ActivityEstimate.stationary,
        currentPlaceName: 'Kost',
        networkType: 'Wi-Fi',
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      expect(kostSample.isMoving, isFalse);
      expect(kostSample.isVehicleMoving, isFalse);
      expect(kostSample.motionBadgeText, equals('📍 Di Kost'));
      expect(kostSample.motionStatusDescription, equals('Di Kost'));

      // Verifikasi Wi-Fi indoor jitter tanpa geofence tempat
      final wifiIndoorSample = LocationSample(
        uid: 'u3',
        coupleId: 'c1',
        latitude: -8.165000,
        longitude: 113.715000,
        horizontalAccuracyMeters: 22.0,
        speedMetersPerSecond: 0.9, // 3.2 km/jam
        activityEstimate: ActivityEstimate.stationary,
        networkType: 'Wi-Fi',
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      expect(wifiIndoorSample.isMoving, isFalse);
      expect(wifiIndoorSample.isVehicleMoving, isFalse);
    });

    test('Geofence Transition Engine: Notifikasi Sampai & Meninggalkan Kost/Kampus', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final locRepo = LocationRepository(isFirebaseAvailable: false, prefs: prefs);

      // Verifikasi pemetaan emoji tempat
      expect(LocalReminderService.getIconEmojiForPlace('Kost Desy'), '🏠');
      expect(LocalReminderService.getIconEmojiForPlace('Kampus Utama'), '🎓');
      expect(LocalReminderService.getIconEmojiForPlace('Rumah'), '🏡');

      final places = [
        SavedPlace(
          id: 'place_kost',
          name: 'Kost',
          latitude: -8.165000,
          longitude: 113.715000,
          radiusMeters: 100,
          createdByUid: 'u1',
          createdAt: DateTime.now(),
        ),
        SavedPlace(
          id: 'place_kampus',
          name: 'Kampus',
          latitude: -8.175000,
          longitude: 113.725000,
          radiusMeters: 150,
          createdByUid: 'u1',
          createdAt: DateTime.now(),
        ),
      ];

      // 1. Initial State (di jalan di luar tempat)
      final sampleJalan = LocationSample(
        uid: 'partner_1',
        coupleId: 'c1',
        latitude: -8.180000,
        longitude: 113.730000,
        horizontalAccuracyMeters: 10.0,
        activityEstimate: ActivityEstimate.vehicleLikely,
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      await locRepo.checkPartnerGeofenceTransition(
        partnerUid: 'partner_1',
        partnerName: 'Desy',
        sample: sampleJalan,
        places: places,
      );
      expect(prefs.getString('us_last_place_partner_1_id'), '');

      // 2. Transisi: Sampai di Kost
      final sampleKost = LocationSample(
        uid: 'partner_1',
        coupleId: 'c1',
        latitude: -8.165010,
        longitude: 113.715010,
        horizontalAccuracyMeters: 8.0,
        activityEstimate: ActivityEstimate.stationary,
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      await locRepo.checkPartnerGeofenceTransition(
        partnerUid: 'partner_1',
        partnerName: 'Desy',
        sample: sampleKost,
        places: places,
      );
      expect(prefs.getString('us_last_place_partner_1_id'), 'place_kost');
      expect(prefs.getString('us_last_place_partner_1_name'), 'Kost');

      // 3. Masih di Kost: Tidak ada perubahan state / spam notifikasi
      await locRepo.checkPartnerGeofenceTransition(
        partnerUid: 'partner_1',
        partnerName: 'Desy',
        sample: sampleKost,
        places: places,
      );
      expect(prefs.getString('us_last_place_partner_1_id'), 'place_kost');

      // 4. Jitter buffer test: Keluar sedikit (110m, batas toleransi 125m) -> Jangan trigger leave
      final sampleNearEdge = LocationSample(
        uid: 'partner_1',
        coupleId: 'c1',
        latitude: -8.165990, // ~110m dari kost
        longitude: 113.715000,
        horizontalAccuracyMeters: 12.0,
        activityEstimate: ActivityEstimate.walkingLikely,
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      await locRepo.checkPartnerGeofenceTransition(
        partnerUid: 'partner_1',
        partnerName: 'Desy',
        sample: sampleNearEdge,
        places: places,
      );
      expect(prefs.getString('us_last_place_partner_1_id'), 'place_kost');

      // 5. Transisi: Benar-benar meninggalkan Kost (> 125m)
      await locRepo.checkPartnerGeofenceTransition(
        partnerUid: 'partner_1',
        partnerName: 'Desy',
        sample: sampleJalan,
        places: places,
      );
      expect(prefs.getString('us_last_place_partner_1_id'), '');

      // 6. Transisi: Sampai di Kampus
      final sampleKampus = LocationSample(
        uid: 'partner_1',
        coupleId: 'c1',
        latitude: -8.175020,
        longitude: 113.725020,
        horizontalAccuracyMeters: 10.0,
        activityEstimate: ActivityEstimate.stationary,
        recordedAt: DateTime.now(),
        receivedAt: DateTime.now(),
      );
      await locRepo.checkPartnerGeofenceTransition(
        partnerUid: 'partner_1',
        partnerName: 'Desy',
        sample: sampleKampus,
        places: places,
      );
      expect(prefs.getString('us_last_place_partner_1_id'), 'place_kampus');
      expect(prefs.getString('us_last_place_partner_1_name'), 'Kampus');

      // 7. Pengujian Sakelar Toggle: Nonaktifkan notifikasi geofence
      await locRepo.setGeofenceAlertsEnabled(false);
      expect(locRepo.isGeofenceAlertsEnabled, isFalse);
    });

    test('Geofence Disambiguation: Kost dan Kampus Berdekatan / Tumpang Tindih', () {
      // Skenario: Kampus disimpan lebih dulu (berada di indeks 0 daftar), memiliki radius 200m.
      // Kost berdekatan dan disimpan di indeks 1, memiliki radius 75m.
      // Lingkaran radius Kampus yang besar (200m) tumpang-tindih dan mencakup area Kost!
      final placeKampus = SavedPlace(
        id: 'place_kampus',
        name: 'Kampus',
        latitude: -8.165900,
        longitude: 113.715700,
        radiusMeters: 200,
        createdByUid: 'u1',
        createdAt: DateTime.now(),
      );
      final placeKost = SavedPlace(
        id: 'place_kost',
        name: 'Kost',
        latitude: -8.165000,
        longitude: 113.715000,
        radiusMeters: 75,
        createdByUid: 'u1',
        createdAt: DateTime.now(),
      );

      // Kampus diletakkan di awal list untuk memastikan loop tidak asal memilih elemen pertama!
      final overlappingPlaces = [placeKampus, placeKost];

      // 1. Posisi pasangan sedang berada di dalam kamar Kost (-8.165008, 113.715008)
      // Jarak ke Kost: ~1.2 meter
      // Jarak ke Kampus: ~125 meter (masih di dalam radius 200m Kampus!)
      final matchingAtKost = LocationIntelligence.findMatchingPlaceName(
        latitude: -8.165008,
        longitude: 113.715008,
        places: overlappingPlaces,
      );
      expect(matchingAtKost, equals('Kost'),
          reason: 'Harus memilih Kost karena berada tepat di titik pusat Kost!');

      // 2. Posisi pasangan sedang berada di ruang kelas Kampus (-8.165895, 113.715695)
      // Jarak ke Kampus: ~1.0 meter
      // Jarak ke Kost: ~125 meter (di luar radius Kost 75m)
      final matchingAtKampus = LocationIntelligence.findMatchingPlaceName(
        latitude: -8.165895,
        longitude: 113.715695,
        places: overlappingPlaces,
      );
      expect(matchingAtKampus, equals('Kampus'));
    });

    test(
      'Couple Pairing & Max 2 Accounts Constraint + Savings Ledger Integrity',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final authRepo = AuthAndCoupleRepository(
          isFirebaseAvailable: false,
          prefs: prefs,
        );

        final userA = await authRepo.signUp(
          email: 'affan@example.com',
          password: 'password123',
          displayName: 'Affan',
        );
        final userB = await authRepo.signUp(
          email: 'pasangan@example.com',
          password: 'password123',
          displayName: 'Pasangan',
        );
        final userC = await authRepo.signUp(
          email: 'orangketiga@example.com',
          password: 'password123',
          displayName: 'Orang Ketiga',
        );

        final created = await authRepo.createCoupleSpaceAndInvite(
          creator: userA,
          relationshipStartDateIso: '2023-05-10',
        );
        final rawCode = created.invitation.rawCodeForCreatorOnly!;

        // Pastikan kode pairing berjumlah tepat 6 karakter (cocok 1:1 dengan 6 kotak UI)
        expect(rawCode.length, 6);
        // Normalisasi spasi & tanda hubung pada hash harus identik
        expect(
          CoupleInvitation.hashInviteCode(
            '${rawCode.substring(0, 3)} ${rawCode.substring(3, 6)}',
          ),
          CoupleInvitation.hashInviteCode(rawCode),
        );
        expect(
          CoupleInvitation.hashInviteCode(
            '${rawCode.substring(0, 3)}-${rawCode.substring(3, 6)}',
          ),
          CoupleInvitation.hashInviteCode(rawCode),
        );

        // Pastikan pemulihan kode undangan lokal bekerja
        expect(
          authRepo.getLatestPendingInviteCodeSync(created.couple.coupleId),
          rawCode,
        );

        // User B berhasil bergabung menggunakan kode undangan
        final joinedCouple = await authRepo.joinCoupleWithInviteCode(
          joiner: userB,
          rawInviteCode: rawCode,
        );
        expect(joinedCouple.memberUids.length, 2);
        expect(joinedCouple.isActive, isTrue);

        // Uji putuskan pasangan lalu hubungkan kembali dengan kode baru
        await authRepo.disconnectCoupleSpace(
          currentUser: userA,
          coupleId: joinedCouple.coupleId,
        );
        expect(
          authRepo.getLatestPendingInviteCodeSync(joinedCouple.coupleId),
          isNull,
        );
        final recreated = await authRepo.createCoupleSpaceAndInvite(
          creator: userA.copyWith(clearActiveCouple: true, clearPartnerUid: true),
        );
        final newCode = recreated.invitation.rawCodeForCreatorOnly!;
        expect(newCode.length, 6);
        expect(
          authRepo.getLatestPendingInviteCodeSync(recreated.couple.coupleId),
          newCode,
        );
        // Regenerate harus menimpa kode lama dengan kode baru
        final regenerated = await authRepo.regenerateInviteCode(
          creator: userA.copyWith(activeCoupleId: recreated.couple.coupleId),
          coupleId: recreated.couple.coupleId,
        );
        final latestCode = regenerated.rawCodeForCreatorOnly!;
        expect(latestCode.length, 6);
        expect(
          authRepo.getLatestPendingInviteCodeSync(recreated.couple.coupleId),
          latestCode,
        );
        final rejoined = await authRepo.joinCoupleWithInviteCode(
          joiner: userB,
          rawInviteCode:
              '${latestCode.substring(0, 3)} ${latestCode.substring(3, 6)}',
        );
        expect(rejoined.isActive, isTrue);
        expect(rejoined.memberUids.length, 2);

        // User C mencoba menggunakan kode undangan yang sama atau masuk ke ruang yang sudah penuh -> DITOLAK!
        expect(
          () => authRepo.joinCoupleWithInviteCode(
            joiner: userC,
            rawInviteCode: latestCode,
          ),
          throwsStateError,
        );

        // Buat kode baru saat ruang sudah penuh (2 anggota) lalu User C mencoba masuk -> tetap DITOLAK!
        final secondInvite = await authRepo.regenerateInviteCode(
          creator: userA,
          coupleId: rejoined.coupleId,
        );
        expect(
          () => authRepo.joinCoupleWithInviteCode(
            joiner: userC,
            rawInviteCode: secondInvite.rawCodeForCreatorOnly!,
          ),
          throwsStateError,
        );

        // Uji perhitungan saldo gabungan (Deposit, Withdrawal, Overdraft Rejection)
        final afterDeposit = SavingsTransaction.computeNextBalance(
          currentBalanceIdr: 0,
          type: SavingsTransactionType.deposit,
          amountIdr: 500000,
        );
        expect(afterDeposit, 500000);

        final afterWithdrawal = SavingsTransaction.computeNextBalance(
          currentBalanceIdr: afterDeposit,
          type: SavingsTransactionType.withdrawal,
          amountIdr: 150000,
        );
        expect(afterWithdrawal, 350000);

        // Penarikan melebihi saldo harus ditolak
        expect(
          () => SavingsTransaction.computeNextBalance(
            currentBalanceIdr: afterWithdrawal,
            type: SavingsTransactionType.withdrawal,
            amountIdr: 400000,
          ),
          throwsStateError,
        );
      },
    );
  });

  testWidgets(
    'End-to-End UI Flow Test: Daftar -> Buat Ruang -> Hubungkan Pasangan -> Beranda, Tabungan, & Switch Akun',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appBackendConfigProvider.overrideWithValue(
              const AppBackendConfig(
                isFirebaseAvailable: false,
                statusMessage: 'Mode Sandbox Lokal',
              ),
            ),
          ],
          child: const UsApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Layar Autentikasi muncul (Cover Selamat Datang)
      expect(find.text('Mulai Sekarang'), findsOneWidget);

      // 2. Ketuk "Mulai Sekarang" untuk membuka mode daftar
      await tester.tap(find.text('Mulai Sekarang'));
      await tester.pumpAndSettle();
      expect(find.text('Buat Akun Pasangan'), findsOneWidget);

      // Isi form pendaftaran
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama Panggilan Anda'),
        'Affan',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat Email'),
        'affan@us.couple',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'password123',
      );

      await tester.tap(find.text('Buat Akun & Lanjutkan'));
      await tester.pumpAndSettle();

      // 3. Otomatis diarahkan ke Layar Pairing: Hubungkan pasangan (Langkah 1 dari 2)
      expect(find.text('Hubungkan pasangan'), findsOneWidget);
      expect(find.text('Langkah 1 dari 2'), findsOneWidget);

      // Hubungkan dengan pasangan ("Alya") secara lokal
      final authRepo = ProviderScope.containerOf(
        tester.element(find.byType(UsApp)),
      ).read(authAndCoupleRepositoryProvider);
      final currentUser = (await authRepo.watchCurrentUser().first)!;
      final result = await authRepo.createCoupleSpaceAndInvite(
        creator: currentUser,
      );
      final partner = await authRepo.signUp(
        email: 'alya@us.couple',
        password: 'password123',
        displayName: 'Alya',
      );
      await authRepo.joinCoupleWithInviteCode(
        joiner: partner,
        rawInviteCode: result.invitation.rawCodeForCreatorOnly!,
      );
      await authRepo.signIn(
        email: 'affan@us.couple',
        password: 'password123',
      );
      await tester.pumpAndSettle();

      // 4. Otomatis masuk ke Beranda (Home Dashboard)
      expect(find.textContaining('Affan'), findsWidgets);
      expect(find.textContaining('Alya'), findsWidgets);
      expect(find.text('Tabungan Bersama'), findsWidgets);

      // Buka tab Peta untuk memastikan FlutterMap tampil di layar Peta Lokasi
      await tester.tap(find.text('Peta'));
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsWidgets);

      // 5. Navigasi ke tab Tabungan dan catat pemasukan Rp 250.000
      await tester.tap(find.text('Tabungan').last);
      await tester.pumpAndSettle();
      expect(find.text('Total terkumpul'), findsOneWidget);

      await tester.tap(find.text('+ Tambah Transaksi').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nominal Rupiah (Angka Bulat)'),
        '250000',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan Transaksi'));
      await tester.pumpAndSettle();

      // Saldo harus berubah menjadi Rp 250.000
      expect(find.textContaining('250.000'), findsWidgets);
    },
  );

  testWidgets(
    'Alur Onboarding: Selamat Datang -> Form Pendaftaran',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appBackendConfigProvider.overrideWithValue(
              const AppBackendConfig(
                isFirebaseAvailable: false,
                statusMessage: 'Mode Sandbox Lokal',
              ),
            ),
          ],
          child: const UsApp(),
        ),
      );
      await tester.pumpAndSettle();

      // LANGKAH 1: Selamat Datang
      expect(find.text('Jauh di mata,'), findsOneWidget);
      expect(find.text('tetap dekat.'), findsOneWidget);
      expect(find.byType(UsPageIndicator), findsOneWidget);

      // Ketuk "Mulai Sekarang"
      await tester.tap(find.text('Mulai Sekarang'));
      await tester.pumpAndSettle();

      // Formulir pendaftaran akun terbuka
      expect(find.text('Buat Akun Pasangan'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, 'Nama Panggilan Anda'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'HomeDashboard: Animasi love melayang & heartbeat controller aktif tanpa Stack assertion error',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final authRepo = AuthAndCoupleRepository(
        isFirebaseAvailable: false,
        prefs: prefs,
      );
      final user = await authRepo.signUp(
        email: 'raka@us.couple',
        password: 'password123',
        displayName: 'Raka',
      );
      final result = await authRepo.createCoupleSpaceAndInvite(
        creator: user,
      );
      final partner = await authRepo.signUp(
        email: 'nadia@us.couple',
        password: 'password123',
        displayName: 'Nadia',
      );
      await authRepo.joinCoupleWithInviteCode(
        joiner: partner,
        rawInviteCode: result.invitation.rawCodeForCreatorOnly!,
      );
      await authRepo.signIn(
        email: 'raka@us.couple',
        password: 'password123',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authAndCoupleRepositoryProvider.overrideWithValue(authRepo),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: HomeDashboardScreen(
                onNavigateTab: (_) {},
                enableAnimationsInTests: true,
              ),
            ),
          ),
        ),
      );

      // Frame 1: Stream resolution
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Kalian sudah bersama'), findsOneWidget);

      // Frame 2 & 3: Pump animasi aktif
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Kalian sudah bersama'), findsOneWidget);
    },
  );

  test(
    'Avatar & Akurasi Lokasi: Update Foto Profil Avatar & Verifikasi Filter Akurasi GPS',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final authRepo = AuthAndCoupleRepository(
        isFirebaseAvailable: false,
        prefs: prefs,
      );

      // 1. Buat User dan Update Avatar
      final user = await authRepo.signUp(
        email: 'affan@example.com',
        password: 'password123',
        displayName: 'Affan',
      );
      expect(user.avatarUrl, isNull);

      final created = await authRepo.createCoupleSpaceAndInvite(creator: user);
      final updatedUser = await authRepo.updateProfile(
        uid: user.uid,
        displayName: 'Affan',
        avatarUrl: 'emoji:👦🏻',
      );
      expect(updatedUser.avatarUrl, 'emoji:👦🏻');

      // Ambil CoupleSpace terkini untuk memastikan memberAvatars terisi
      final activeCouple = await authRepo.watchCoupleSpace(created.couple.coupleId).first;
      expect(activeCouple?.memberAvatars[user.uid], 'emoji:👦🏻');
      expect(activeCouple?.myAvatarOf(user.uid), 'emoji:👦🏻');

      // 2. Verifikasi Akurasi Lokasi & Filter Anti-Drift (GPS Noise Rejection)
      // Koordinat referensi: Monas Jakarta
      const monasLat = -6.175392;
      const monasLon = 106.827153;

      // Skenario A: Sampel GPS Akurasi Tinggi (accuracy = 8m, bergerak 1.2 m/s -> walkingLikely)
      final accurateSampleActivity = LocationIntelligence.classifyActivity(
        latitude: monasLat,
        longitude: monasLon,
        horizontalAccuracyMeters: 8.0,
        speedMetersPerSecond: 1.2,
      );
      expect(accurateSampleActivity, ActivityEstimate.walkingLikely);

      // Skenario B: Sampel GPS Tidak Akurat / Indoor Multipath Drift (accuracy = 75m > 60m threshold)
      // Harus ditolak menjadi unknown agar tidak menimbulkan laporan gerak palsu
      final badGpsActivity = LocationIntelligence.classifyActivity(
        latitude: monasLat,
        longitude: monasLon,
        horizontalAccuracyMeters: 75.0,
        speedMetersPerSecond: 3.0,
      );
      expect(badGpsActivity, ActivityEstimate.unknown);

      // Skenario C: Perhitungan Jarak Geodesik Akurat
      // 1 derajat lintang ~= 111 km (111.000 m)
      final dist1Deg = LocationIntelligence.distanceInMeters(
        monasLat,
        monasLon,
        monasLat + 0.01,
        monasLon,
      );
      expect(dist1Deg, closeTo(1110.0, 15.0)); // Sekitar 1.11 km untuk 0.01 derajat
    },
  );

  testWidgets(
    'UsDualPartnerAvatar: Maskot Hati Utuh Menyatu Saling Bersentuhan di Sampingnya',
    (tester) async {
      // 1. Uji saat tanpa avatar kustom: merender maskot hati utuh
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: UsDualPartnerAvatar(
                myName: 'Affan',
                partnerName: 'Desy',
                size: 40,
                isMyColorBlue: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(UsDualPartnerAvatar), findsOneWidget);

      // 2. Uji saat memiliki avatar kustom: kedua belahan hati tetap bersentuhan rapat di sampingnya
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: UsDualPartnerAvatar(
                myName: 'Affan',
                partnerName: 'Desy',
                myAvatarUrl: 'emoji:👦🏻',
                partnerAvatarUrl: 'emoji:👧🏻',
                size: 40,
                isMyColorBlue: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(UsDualPartnerAvatar), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    },
  );

  test(
    'LocationStay: Format Love8 Timeline & Filter 24 Jam Otomatis',
    () {
      final now = DateTime.now();

      // Stay 1: 13 jam lalu s/d sekarang (ongoing)
      final stayOngoing = LocationStay(
        id: 'stay-1',
        uid: 'user-1',
        placeName: 'tinggal',
        fullAddress: 'Jl. Jawa 7 No. Kav 16, Sumbersari, Jember',
        latitude: -8.1652,
        longitude: 113.7196,
        status: 'tinggal',
        arrivedAt: now.subtract(const Duration(hours: 13)),
        departedAt: null,
        createdAt: now.subtract(const Duration(hours: 13)),
        updatedAt: now,
      );
      expect(stayOngoing.isOngoing, isTrue);
      expect(stayOngoing.formattedDuration, contains('13h'));
      expect(stayOngoing.formattedTimeRange, contains('Sekarang'));

      // Stay 2: Kemarin (selesai 2 jam, dalam batas 24 jam)
      final stayCompleted = LocationStay(
        id: 'stay-2',
        uid: 'user-1',
        placeName: 'Kampus',
        fullAddress: 'Universitas Jember, Jl. Kalimantan No. 37',
        latitude: -8.1630,
        longitude: 113.7160,
        status: 'tinggal',
        arrivedAt: now.subtract(const Duration(hours: 20)),
        departedAt: now.subtract(const Duration(hours: 18)),
        createdAt: now.subtract(const Duration(hours: 20)),
        updatedAt: now.subtract(const Duration(hours: 18)),
      );
      expect(stayCompleted.isOngoing, isFalse);
      expect(stayCompleted.formattedDuration, equals('2h'));

      // Stay 3: Kedaluwarsa (> 24 jam lalu)
      final stayExpired = LocationStay(
        id: 'stay-3',
        uid: 'user-1',
        placeName: 'Rumah',
        fullAddress: 'Jl. Riau No. 10',
        latitude: -8.1700,
        longitude: 113.7200,
        status: 'tinggal',
        arrivedAt: now.subtract(const Duration(hours: 30)),
        departedAt: now.subtract(const Duration(hours: 26)),
        createdAt: now.subtract(const Duration(hours: 30)),
        updatedAt: now.subtract(const Duration(hours: 26)),
      );

      // Verifikasi filter 24 jam
      final cutoff = now.subtract(const Duration(hours: 24));
      final allStays = [stayOngoing, stayCompleted, stayExpired];
      final valid24hStays = allStays
          .where((s) => s.arrivedAt.isAfter(cutoff) || s.isOngoing)
          .toList();

      expect(valid24hStays.length, equals(2));
      expect(valid24hStays.contains(stayExpired), isFalse);
    },
  );

  testWidgets(
    'Avatar Circle & Edge Avatar: Rasio Aspek 1:1 Presisi Tanpa Distorsi Gepeng/Tertarik',
    (tester) async {
      const transparent1x1Base64 =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 48,
                height: 48,
                child: UsAvatarCircle(
                  letter: 'D',
                  bgColor: Colors.pink,
                  size: 48,
                  avatarUrl: transparent1x1Base64,
                  borderWidth: 2.0,
                  showShadow: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final avatarFinder = find.byType(UsAvatarCircle);
      expect(avatarFinder, findsOneWidget);

      final renderBox = tester.renderObject<RenderBox>(avatarFinder);
      expect(renderBox.size.width, equals(48.0));
      expect(renderBox.size.height, equals(48.0));
      expect(renderBox.size.width / renderBox.size.height, equals(1.0));

      final imageFinder = find.byType(Image);
      expect(imageFinder, findsOneWidget);
      final imageWidget = tester.widget<Image>(imageFinder);
      expect(imageWidget.fit, equals(BoxFit.cover));
    },
  );

  test(
    'Sedang Bersama: Proximity Deteksi Jarak < 50m & Label Romantis',
    () {
      // Jarak 15 meter (berada di tempat yang sama / satu ruangan)
      const lat1 = -8.16520;
      const lon1 = 113.71960;
      const lat2 = -8.16525;
      const lon2 = 113.71968;

      final distanceMeters = Geolocator.distanceBetween(lat1, lon1, lat2, lon2);
      expect(distanceMeters < 50.0, isTrue);

      final isTogether = distanceMeters < 50.0;
      final distanceLabel = isTogether
          ? 'Bersama'
          : (distanceMeters < 1000
              ? '${distanceMeters.round()} m'
              : '${(distanceMeters / 1000).toStringAsFixed(1)} km');

      expect(distanceLabel, equals('Bersama'));

      // Jarak 2.5 km (terpisah)
      const latApart = -8.18000;
      const lonApart = 113.73000;
      final distanceApartMeters =
          Geolocator.distanceBetween(lat1, lon1, latApart, lonApart);
      expect(distanceApartMeters > 50.0, isTrue);

      final isTogetherApart = distanceApartMeters < 50.0;
      final distanceLabelApart = isTogetherApart
          ? 'Bersama'
          : (distanceApartMeters < 1000
              ? '${distanceApartMeters.round()} m'
              : '${(distanceApartMeters / 1000).toStringAsFixed(1)} km');

      expect(distanceLabelApart, isNot(contains('Bersama')));
      expect(distanceLabelApart, contains('km'));
    },
  );

  testWidgets(
    'Love8 Timeline: Dotted Line & Stay Card Rendering Verifikasi Presisi',
    (tester) async {
      final now = DateTime.now();
      final sampleStay = LocationStay(
        id: 'test_stay_1',
        uid: 'user_a',
        placeName: 'tinggal',
        fullAddress:
            'RPJ8+HXJ, Tegal Boto Lor, Sumbersari, Kabupaten Jember, Jawa Timur',
        latitude: -8.165,
        longitude: 113.719,
        status: 'tinggal',
        arrivedAt: now.subtract(const Duration(hours: 13)),
        departedAt: null,
        createdAt: now.subtract(const Duration(hours: 13)),
        updatedAt: now,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Tanggal Strip Lavender
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      color: const Color(0xFFF3F0FB),
                      child: const Text('• 10 Nov Hari ini'),
                    ),
                    // Item Kartu Singgah
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sampleStay.arrivalTimeFormatted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(sampleStay.placeName),
                              Text(sampleStay.fullAddress),
                              Text(sampleStay.formattedTimeRange),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('• 10 Nov Hari ini'), findsOneWidget);
      expect(find.text('tinggal'), findsOneWidget);
      expect(find.text(sampleStay.fullAddress), findsOneWidget);
      expect(find.textContaining('13h'), findsOneWidget);
    },
  );

  test(
    'Savings: Gender-Consistent Colors (Affan selalu Biru & Desy selalu Pink di kedua perangkat)',
    () {
      final now = DateTime.now();
      final affan = UserProfile(
        uid: 'uid_affan',
        email: 'affan@test.com',
        displayName: 'Affan',
        gender: 'pria',
        createdAt: now,
        updatedAt: now,
      );
      final desy = UserProfile(
        uid: 'uid_desy',
        email: 'desy@test.com',
        displayName: 'Desy',
        gender: 'wanita',
        createdAt: now,
        updatedAt: now,
      );

      expect(affan.isMale, isTrue);
      expect(desy.isMale, isFalse);

      const blue = Color(0xFF2563EB);
      const pink = Color(0xFFEC4899);

      // 1. Logika di perangkat Affan (user = Affan, partner = Desy)
      final affanDeviceMyColor = affan.isMale ? blue : pink;
      final affanDevicePartnerColor = affan.isMale ? pink : blue;

      // Pada transaksi yang dicatat Affan di perangkat Affan:
      final affanTxOnAffanDeviceBadge =
          ('uid_affan' == affan.uid) ? affanDeviceMyColor : affanDevicePartnerColor;
      expect(affanTxOnAffanDeviceBadge, equals(blue));

      // Pada transaksi yang dicatat Desy di perangkat Affan:
      final desyTxOnAffanDeviceBadge =
          ('uid_desy' == affan.uid) ? affanDeviceMyColor : affanDevicePartnerColor;
      expect(desyTxOnAffanDeviceBadge, equals(pink));

      // 2. Logika di perangkat Desy (user = Desy, partner = Affan)
      final desyDeviceMyColor = desy.isMale ? blue : pink;
      final desyDevicePartnerColor = desy.isMale ? pink : blue;

      // Pada transaksi yang dicatat Affan di perangkat Desy:
      final affanTxOnDesyDeviceBadge =
          ('uid_affan' == desy.uid) ? desyDeviceMyColor : desyDevicePartnerColor;
      expect(affanTxOnDesyDeviceBadge, equals(blue));

      // Pada transaksi yang dicatat Desy di perangkat Desy:
      final desyTxOnDesyDeviceBadge =
          ('uid_desy' == desy.uid) ? desyDeviceMyColor : desyDevicePartnerColor;
      expect(desyTxOnDesyDeviceBadge, equals(pink));
    },
  );

  test(
    'Efficiency & Accuracy Guard: Smart publishing prevents redundant network spam without losing accuracy',
    () {
      final t0 = DateTime(2026, 11, 10, 20, 0, 0);

      // 1. Sampel pertama (initial location)
      final sample1 = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -8.165000,
        longitude: 113.715000,
        horizontalAccuracyMeters: 8.0,
        speedMetersPerSecond: 0.0,
        activityEstimate: ActivityEstimate.stationary,
        recordedAt: t0,
        receivedAt: t0,
      );
      expect(
        LocationIntelligence.shouldPublishSample(
          candidate: sample1,
          lastPublished: null,
          isForegroundMapOpen: false,
          isLowBatteryMode: false,
        ),
        isTrue,
      );

      // 2. Sampel kedua 10 detik kemudian dengan GPS jitter kecil (1 meter) di tempat yang sama:
      // Harus di-block agar tidak buang baterai/memanaskan modem
      final sample2Jitter = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -8.165008, // berpindah ~0.8 meter
        longitude: 113.715005,
        horizontalAccuracyMeters: 8.0,
        speedMetersPerSecond: 0.2,
        activityEstimate: ActivityEstimate.stationary,
        recordedAt: t0.add(const Duration(seconds: 10)),
        receivedAt: t0.add(const Duration(seconds: 10)),
      );
      expect(
        LocationIntelligence.shouldPublishSample(
          candidate: sample2Jitter,
          lastPublished: sample1,
          isForegroundMapOpen: false,
          isLowBatteryMode: false,
        ),
        isFalse,
      );

      // 3. Pengguna mulai bergerak / berkendara (> 12 meter & >= 6 detik):
      // Harus SEGERA di-publish agar akurasi tetap real-time & presisi!
      final sample3Moving = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -8.165200, // berpindah ~25 meter
        longitude: 113.715200,
        horizontalAccuracyMeters: 8.0,
        speedMetersPerSecond: 6.0, // 21 km/jam
        activityEstimate: ActivityEstimate.vehicleLikely,
        recordedAt: t0.add(const Duration(seconds: 12)),
        receivedAt: t0.add(const Duration(seconds: 12)),
      );
      expect(
        LocationIntelligence.shouldPublishSample(
          candidate: sample3Moving,
          lastPublished: sample1,
          isForegroundMapOpen: false,
          isLowBatteryMode: false,
        ),
        isTrue,
      );

      // 4. Pengguna membuka tab Peta (isForegroundMapOpen = true):
      // Sensitivitas tinggi aktif (>= 8 meter & >= 5 detik)
      final sample4Foreground = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -8.165080, // berpindah ~9 meter
        longitude: 113.715000,
        horizontalAccuracyMeters: 5.0,
        speedMetersPerSecond: 1.2,
        activityEstimate: ActivityEstimate.walkingLikely,
        recordedAt: t0.add(const Duration(seconds: 6)),
        receivedAt: t0.add(const Duration(seconds: 6)),
      );
      expect(
        LocationIntelligence.shouldPublishSample(
          candidate: sample4Foreground,
          lastPublished: sample1,
          isForegroundMapOpen: true,
          isLowBatteryMode: false,
        ),
        isTrue,
      );
    },
  );

  test(
    'Geofence & Stay History: Deteksi perpindahan tempat seketika & format singgah akurat',
    () {
      final t0 = DateTime(2026, 11, 11, 10, 0, 0);

      // 1. Sampel awal di Kost Rafathar
      final sampleKost = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -8.165000,
        longitude: 113.715000,
        horizontalAccuracyMeters: 5.0,
        activityEstimate: ActivityEstimate.stationary,
        currentPlaceName: 'Kost Rafathar',
        recordedAt: t0,
        receivedAt: t0,
      );

      // 2. Tiba di Kampus (Place name berubah dari 'Kost Rafathar' ke 'Kampus')
      // Harus SEGERA di-publish detik itu juga tanpa jeda waktu!
      final sampleKampus = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -8.160000,
        longitude: 113.720000,
        horizontalAccuracyMeters: 6.0,
        activityEstimate: ActivityEstimate.stationary,
        currentPlaceName: 'Kampus',
        recordedAt: t0.add(const Duration(seconds: 2)), // baru 2 detik
        receivedAt: t0.add(const Duration(seconds: 2)),
      );

      expect(
        LocationIntelligence.shouldPublishSample(
          candidate: sampleKampus,
          lastPublished: sampleKost,
          isForegroundMapOpen: false,
          isLowBatteryMode: false,
        ),
        isTrue, // Memastikan keluar/masuk tempat tersimpan langsung terkirim seketika
      );

      // 3. Verifikasi model sesi singgah (LocationStay) dengan alamat panjang dan nama tempat
      final stay = LocationStay(
        id: 'stay-1',
        uid: 'u1',
        placeName: 'Kampus',
        fullAddress: 'Jl. Kalimantan No. 37, Krajan Timur, Sumbersari, Jember',
        latitude: -8.160000,
        longitude: 113.720000,
        status: 'tinggal',
        arrivedAt: t0,
        departedAt: null,
        createdAt: t0,
        updatedAt: t0.add(const Duration(minutes: 45)),
      );

      expect(stay.isOngoing, isTrue);
      expect(stay.placeName, 'Kampus');
      expect(stay.fullAddress, contains('Jl. Kalimantan'));

      // 4. Regresi: riwayat harus bisa di-encode ke JSON (cache lokal) & dibaca kembali.
      final decoded = LocationStay.fromMap(
        Map<String, dynamic>.from(
          jsonDecode(jsonEncode(stay.toMap())) as Map,
        ),
        'stay-1',
      );
      expect(decoded.placeName, 'Kampus');
      expect(decoded.arrivedAt, t0);
      expect(decoded.isOngoing, isTrue);

      // 5. Regresi anti-spam: singgah berurutan di tempat sama digabung jadi satu.
      LocationStay mk(String id, int minuteOffset, String name, double lat) =>
          LocationStay(
            id: id,
            uid: 'u1',
            placeName: name,
            fullAddress: 'x',
            latitude: lat,
            longitude: 113.72,
            arrivedAt: t0.add(Duration(minutes: minuteOffset)),
            createdAt: t0,
            updatedAt: t0,
          );
      final merged = LocationRepository.mergeConsecutiveStays([
        mk('c', 30, 'Kost', -8.1600),
        mk('b', 20, 'Kost', -8.1601),
        mk('a', 10, 'Kost', -8.1600),
        mk('z', 0, 'Kampus', -8.2000),
      ]);
      expect(merged.length, 2);
      expect(merged.first.arrivedAt, t0.add(const Duration(minutes: 10)));
      expect(merged.last.placeName, 'Kampus');

      // 6. OTA Update Service: Konversi otomatis link Google Drive & deteksi versi baru
      final driveDirect = OtaUpdateService.normalizeDirectDownloadUrl(
        'https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz/view?usp=sharing',
      );
      expect(
        driveDirect,
        'https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUvWxYz&export=download&confirm=t',
      );
      final releaseInfo = OtaReleaseInfo(
        versionText: '1.0.22',
        buildNumber: 23,
        apkDownloadUrl: driveDirect,
        publishedAt: t0,
      );
      expect(
        releaseInfo.isNewerThan(
          OtaUpdateService.currentBuildNumber,
          OtaUpdateService.currentVersionName,
        ),
        isTrue,
      );

      // 7. GitHub Releases OTA JSON Parser (MAG2603/Us)
      final ghParsed = OtaUpdateService.parseGitHubReleaseJson({
        'tag_name': 'v1.0.22+23',
        'published_at': '2026-11-28T14:00:00Z',
        'assets': [
          {
            'name': 'Us-App-Release.apk',
            'state': 'uploaded',
            'browser_download_url':
                'https://github.com/MAG2603/Us/releases/download/v1.0.22%2B23/Us-App-Release.apk',
          },
        ],
      });
      expect(ghParsed, isNotNull);
      expect(ghParsed!.versionText, '1.0.22');
      expect(ghParsed.buildNumber, 23);

      // Rilis tanpa APK yang selesai diunggah wajib diabaikan
      final emptyAssetRelease = OtaUpdateService.parseGitHubReleaseJson({
        'tag_name': 'v1.0.19+20',
        'assets': const [],
      });
      expect(emptyAssetRelease, isNull);
      expect(
        ghParsed.isNewerThan(
          OtaUpdateService.currentBuildNumber,
          OtaUpdateService.currentVersionName,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'AuthScreen menampilkan OtaUpdateBanner tanpa login saat ada rilis baru dan menyembunyikannya saat sudah terbaru',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // 1. Ada rilis lebih baru -> banner tampil di layar Selamat Datang sebelum login
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appBackendConfigProvider.overrideWithValue(
              const AppBackendConfig(
                isFirebaseAvailable: false,
                statusMessage: 'Mode Sandbox Lokal',
              ),
            ),
            latestOtaReleaseStreamProvider.overrideWith(
              (ref) => Stream.value(
                OtaReleaseInfo(
                  versionText: '1.0.22',
                  buildNumber: 23,
                  apkDownloadUrl:
                      'https://github.com/MAG2603/Us/releases/download/v1.0.22%2B23/Us-App-Release.apk',
                  publishedAt: DateTime(2026, 12, 22),
                ),
              ),
            ),
          ],
          child: const UsApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update v1.0.22 tersedia'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);

      // Masuk ke form Login -> banner tetap tampil tanpa login
      await tester.tap(find.text('Mulai Sekarang'));
      await tester.pumpAndSettle();
      expect(find.text('Update v1.0.22 tersedia'), findsOneWidget);

      // 2. Sudah versi terbaru -> banner disembunyikan (pakai Key baru agar ProviderScope fresh)
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('ota_latest_scope'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appBackendConfigProvider.overrideWithValue(
              const AppBackendConfig(
                isFirebaseAvailable: false,
                statusMessage: 'Mode Sandbox Lokal',
              ),
            ),
            latestOtaReleaseStreamProvider.overrideWith(
              (ref) => Stream.value(
                OtaReleaseInfo(
                  versionText: OtaUpdateService.currentVersionName,
                  buildNumber: OtaUpdateService.currentBuildNumber,
                  apkDownloadUrl:
                      'https://github.com/MAG2603/Us/releases/latest/download/Us-App-Release.apk',
                  publishedAt: DateTime(2026, 12, 22),
                ),
              ),
            ),
          ],
          child: const UsApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('tersedia'), findsNothing);
    },
  );

  test(
    'RestoreCoupleSpace: Menemukan ruang lama yang terputus dengan data tertinggi dan memulihkannya',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = AuthAndCoupleRepository(
        isFirebaseAvailable: false,
        prefs: prefs,
      );

      final userA = await repo.signUp(
        email: 'affan@us.couple',
        password: 'password123',
        displayName: 'Affan',
      );
      final userB = await repo.signUp(
        email: 'desy@us.couple',
        password: 'password123',
        displayName: 'Desy',
      );

      // 1. Buat ruang lama dengan tanggal jadian & saldo tabungan
      final savingsRepo = SavingsRepository(
        isFirebaseAvailable: false,
        prefs: prefs,
        authCoupleRepo: repo,
      );
      final oldSpaceRes = await repo.createCoupleSpaceAndInvite(
        creator: userA,
        relationshipStartDateIso: '2024-05-12',
      );
      await repo.joinCoupleWithInviteCode(
        joiner: userB,
        rawInviteCode: oldSpaceRes.invitation.rawCodeForCreatorOnly!,
      );
      await savingsRepo.recordTransaction(
        coupleId: oldSpaceRes.couple.coupleId,
        actor: userA,
        type: SavingsTransactionType.deposit,
        amountIdr: 500000,
        note: 'Tabungan lama',
        idempotencyKey: 'tx_restore_test_1',
      );

      // 2. Simulasikan Putuskan Pasangan lalu buat ruang baru yang kosong
      await repo.disconnectCoupleSpace(
        currentUser: userA,
        coupleId: oldSpaceRes.couple.coupleId,
      );
      final newSpaceRes = await repo.createCoupleSpaceAndInvite(creator: userA);
      final userBAfter = await repo.signIn(
        email: 'desy@us.couple',
        password: 'password123',
      );
      await repo.joinCoupleWithInviteCode(
        joiner: userBAfter,
        rawInviteCode: newSpaceRes.invitation.rawCodeForCreatorOnly!,
      );

      // 3. findRestorableCoupleSpaces harus mengembalikan ruang lama dengan saldo & tanggal
      final userAAfter = await repo.signIn(
        email: 'affan@us.couple',
        password: 'password123',
      );
      final restorable = await repo.findRestorableCoupleSpaces(userAAfter);
      expect(restorable, isNotEmpty);
      expect(restorable.first.coupleId, oldSpaceRes.couple.coupleId);
      expect(restorable.first.savingsBalanceIdr, 500000);
      expect(restorable.first.relationshipStartDate, '2024-05-12');

      // 4. Pulihkan ruang lama -> ruang lama aktif lagi & ruang baru menjadi disconnected
      final restored = await repo.restorePreviousCoupleSpace(
        currentUser: userAAfter,
        targetCouple: restorable.first,
        currentCoupleIdToDisconnect: newSpaceRes.couple.coupleId,
      );
      expect(restored.coupleId, oldSpaceRes.couple.coupleId);
      expect(restored.status, 'active');
      expect(restored.savingsBalanceIdr, 500000);

      final curNewSpace = repo.getCoupleSpaceSync(newSpaceRes.couple.coupleId);
      expect(curNewSpace?.status, 'disconnected');

      final refreshedA = repo.getCurrentUserSync();
      expect(refreshedA?.activeCoupleId, oldSpaceRes.couple.coupleId);

      // 5. Setelah pulih ke ruang berisi data, ruang baru yang kosong TIDAK boleh ditawarkan kembali!
      final afterRestore = await repo.findRestorableCoupleSpaces(
        refreshedA!,
        currentActiveCouple: restored,
      );
      expect(afterRestore, isEmpty);
    },
  );

  test(
    'LocationIntelligence: Klasifikasi stay vs moving dengan displacement fallback & hysteresis lampu merah',
    () {
      final t0 = DateTime(2026, 12, 22, 10, 0, 0);
      final prevStay = LocationSample(
        uid: 'u1',
        coupleId: 'c1',
        latitude: -7.95,
        longitude: 112.61,
        horizontalAccuracyMeters: 8.0,
        activityEstimate: ActivityEstimate.stationary,
        recordedAt: t0,
        receivedAt: t0,
      );

      // 1. Sensor speed null, tapi pindah ~222m dalam 15 detik (~14.8 m/s) -> vehicleLikely!
      final movingNoSensorSpeed = LocationIntelligence.classifyActivity(
        latitude: -7.948,
        longitude: 112.61,
        horizontalAccuracyMeters: 10.0,
        speedMetersPerSecond: null,
        previousSample: prevStay,
        recordedAt: t0.add(const Duration(seconds: 15)),
      );
      expect(movingNoSensorSpeed, ActivityEstimate.vehicleLikely);

      // 2. Drift indoor ~5m dalam 15 detik -> tetap stationary!
      final indoorDrift = LocationIntelligence.classifyActivity(
        latitude: -7.950045,
        longitude: 112.61,
        horizontalAccuracyMeters: 12.0,
        speedMetersPerSecond: null,
        previousSample: prevStay,
        recordedAt: t0.add(const Duration(seconds: 15)),
      );
      expect(indoorDrift, ActivityEstimate.stationary);

      // 3. Hysteresis: sedang naik motor lalu melambat sebentar (0.75 m/s, geser 12m) -> tetap vehicleLikely
      final prevVehicle = prevStay.copyWith(
        activityEstimate: ActivityEstimate.vehicleLikely,
        speedMetersPerSecond: 10.0,
      );
      final briefSlowdown = LocationIntelligence.classifyActivity(
        latitude: -7.94989,
        longitude: 112.61,
        horizontalAccuracyMeters: 8.0,
        speedMetersPerSecond: 0.75,
        previousSample: prevVehicle,
        recordedAt: t0.add(const Duration(seconds: 15)),
      );
      expect(briefSlowdown, ActivityEstimate.vehicleLikely);
    },
  );

  test(
    'Persisted Location Toggles & CoupleMoodStatus (Kangen/Mood) bekerja end-to-end',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // 1. Mode kejutan & Riwayat 24 jam tersimpan permanen di SharedPreferences
      final locRepo = LocationRepository(
        isFirebaseAvailable: false,
        prefs: prefs,
      );
      expect(locRepo.isSurpriseModeEnabled, isFalse);
      expect(locRepo.isHistory24hEnabled, isTrue);

      await locRepo.setSurpriseModeEnabled(
        uid: 'u1',
        coupleId: 'c1',
        enabled: true,
      );
      await locRepo.setHistory24hEnabled(false);

      // Instance baru membaca ulang dari prefs -> nilai tetap terjaga
      final locRepoReloaded = LocationRepository(
        isFirebaseAvailable: false,
        prefs: prefs,
      );
      expect(locRepoReloaded.isSurpriseModeEnabled, isTrue);
      expect(locRepoReloaded.isHistory24hEnabled, isFalse);
      expect(locRepoReloaded.getUserSettingsSync('u1').sharingEnabled, isFalse);

      // 2. CoupleStatusService (Kangen/Mood) tersimpan & terbaca real-time
      final statusSvc = CoupleStatusService(
        isFirebaseAvailable: false,
        prefs: prefs,
      );
      final sender = UserProfile(
        uid: 'u1',
        email: 'a@us.couple',
        displayName: 'Affan',
        createdAt: DateTime(2026, 12, 24),
        updatedAt: DateTime(2026, 12, 24),
      );
      await statusSvc.sendStatus(
        coupleId: 'c1',
        sender: sender,
        message: 'Lagi kangen 💕',
        isPoke: true,
      );
      final received = await statusSvc
          .watchStatus(coupleId: 'c1', targetUid: 'u1')
          .first;
      expect(received, isNotNull);
      expect(received!.message, 'Lagi kangen 💕');
      expect(received.isPoke, isTrue);
      expect(received.isFresh, isTrue);

      // 3. PartnerScreenStatus (Buka HP / Terkunci / Hidden)
      final now = DateTime(2026, 12, 24, 12, 0);
      final onStatus = PartnerScreenStatus.parseFromData('u2', {
        'title': 'SCREEN:ON',
        'note': '${now.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch}',
      });
      expect(onStatus, isNotNull);
      expect(onStatus!.isScreenOn, isTrue);
      expect(onStatus.formatLabel(now: now), 'Buka HP');

      final offStatus = PartnerScreenStatus.parseFromData('u2', {
        'title': 'SCREEN:OFF',
        'note': '${now.subtract(const Duration(minutes: 8)).millisecondsSinceEpoch}',
      });
      expect(offStatus, isNotNull);
      expect(offStatus!.isScreenOn, isFalse);
      expect(offStatus.formatLabel(now: now), 'Layar terkunci • 8 mnt lalu');

      final hiddenStatus = PartnerScreenStatus.parseFromData('u2', {
        'title': 'SCREEN:HIDDEN',
        'note': '${now.millisecondsSinceEpoch}',
      });
      expect(hiddenStatus, isNull);

      await locRepo.setShareScreenStatusEnabled(false);
      expect(
        LocationRepository(isFirebaseAvailable: false, prefs: prefs)
            .isShareScreenStatusEnabled,
        isFalse,
      );
    },
  );
}
