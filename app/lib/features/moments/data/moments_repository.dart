import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../../../core/config/app_backend_config.dart';
import '../../../core/logging/safe_logger.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../domain/important_date_model.dart';

/// Layanan Notifikasi Lokal Berzona Waktu (Rp 0 / Tanpa Cloud Functions).
/// Sesuai PRD Section 5.6 & Security Section 10:
/// - Konten notifikasi tidak membocorkan detail finansial atau koordinat lokasi sensitif di lock screen.
class LocalReminderService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: iosInit,
      );

      await _plugin.initialize(settings: settings);

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (android != null) {
          await android.createNotificationChannel(
            const AndroidNotificationChannel(
              _kGeofenceChannelId,
              _kGeofenceChannelName,
              description: _kGeofenceChannelDesc,
              importance: Importance.high,
              playSound: true,
              enableVibration: true,
            ),
          );
        }
      }

      _initialized = true;
    } catch (e) {
      SafeLogger.warn(
        'Notifications',
        'Inisialisasi notifikasi lokal dilewati pada lingkungan saat ini',
      );
    }
  }

  static Future<bool> requestPermissions() async {
    await initialize();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        await android.requestNotificationsPermission();
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        await ios.requestPermissions(alert: true, badge: true, sound: true);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static const MethodChannel _nativeCustomNotificationChannel =
      MethodChannel('com.uscompanion.us_app/custom_notification');
  static const int _kOngoingDistanceNotificationId = 888;

  /// Menampilkan / memperbarui notifikasi status jarak & hari bersama pasangan
  /// menggunakan Custom Layout RemoteViews Native Android (atau fallback ke flutter_local_notifications).
  static Future<void> updateOngoingDistanceNotification({
    required String partnerName,
    required String myName,
    required String distanceText,
    String? daysTogetherText,
    String? locationDetail,
    String? updatedText,
    bool isConnected = true,
    bool isMale1 = true,
    bool? isMale2,
    bool isOngoing = true,
  }) async {
    final effectiveIsMale2 = isMale2 ?? !isMale1;

    // 1. Coba panggil Native Android Custom Notification (RemoteViews presisi 3 kolom: Maskot 1, Jarak & Hari, Maskot 2)
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final distance = isConnected
            ? (distanceText != '—' && distanceText.trim().isNotEmpty
                ? 'Jarak kita: $distanceText'
                : 'Jarak kita: Menghubungkan...')
            : 'Jarak kita: Menunggu Pasangan';

        final days = (daysTogetherText != null && daysTogetherText.isNotEmpty)
            ? (daysTogetherText.startsWith('Kita bersama-sama')
                ? daysTogetherText
                : 'Kita bersama-sama $daysTogetherText')
            : 'Kita bersama-sama';

        await _nativeCustomNotificationChannel.invokeMethod('showCustomNotification', {
          'name1': myName.trim().isNotEmpty ? myName.trim() : 'Affan',
          'name2': partnerName.trim().isNotEmpty ? partnerName.trim() : 'Desy',
          'distance': distance,
          'daysTogether': days,
          'isMale1': isMale1,
          'isMale2': effectiveIsMale2,
          'isOngoing': isOngoing,
        });

        // Batalkan notifikasi flutter standard lama (id 888) agar tidak duplikat
        if (_initialized) {
          try {
            await _plugin.cancel(id: _kOngoingDistanceNotificationId);
          } catch (_) {}
        }
        return;
      } catch (e) {
        SafeLogger.warn(
          'Notifications',
          'Gagal menampilkan notifikasi custom native, fallback ke local plugin: $e',
        );
      }
    }

    // 2. Fallback untuk platform lain (iOS / jika native channel belum siap)
    await initialize();
    if (!_initialized) return;

    try {
      final hasDistance = distanceText != '—' && distanceText.trim().isNotEmpty;
      final title = isConnected
          ? (hasDistance
              ? 'Jarak kita: $distanceText'
              : 'Jarak kita: Menghubungkan...')
          : 'Jarak kita: Menunggu Pasangan';

      final body = isConnected
          ? (daysTogetherText != null && daysTogetherText.isNotEmpty
              ? (daysTogetherText.startsWith('Kita bersama-sama')
                  ? daysTogetherText
                  : 'Kita bersama-sama $daysTogetherText')
              : (locationDetail != null && locationDetail.isNotEmpty
                  ? '📍 - - - - - - - - 📍  $locationDetail'
                  : '📍 - - - - - - - - 📍'))
          : '📍 Hubungkan pasangan dengan kode pairing';

      final androidDetails = AndroidNotificationDetails(
        'us_ongoing_distance_channel',
        'Status Jarak Pasangan (Live)',
        channelDescription:
            'Menampilkan jarak dan status koneksi pasangan di bilah notifikasi HP',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: isOngoing,
        autoCancel: true,
        showWhen: true,
        subText: 'Us',
        icon: '@mipmap/ic_launcher',
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: false,
        presentBadge: false,
        presentSound: false,
      );

      await _plugin.show(
        id: _kOngoingDistanceNotificationId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
      );
    } catch (e) {
      SafeLogger.warn(
        'Notifications',
        'Gagal memperbarui notifikasi status: $e',
      );
    }
  }

  static Future<void> cancelOngoingDistanceNotification() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _nativeCustomNotificationChannel.invokeMethod('cancelCustomNotification');
      } catch (_) {}
    }
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: _kOngoingDistanceNotificationId);
    } catch (_) {}
  }

  static const String _kGeofenceChannelId = 'us_geofence_channel';
  static const String _kGeofenceChannelName = 'Notifikasi Tempat & Geofence';
  static const String _kGeofenceChannelDesc =
      'Memberitahu saat pasangan sampai atau meninggalkan tempat penting (Kost, Kampus, Rumah)';

  /// Menampilkan notifikasi pop-up berprioritas tinggi saat pasangan sampai atau meninggalkan tempat geofence.
  static Future<void> showGeofenceAlertNotification({
    required String partnerName,
    required String placeName,
    required bool isArriving,
    String? iconEmoji,
  }) async {
    await initialize();
    if (!_initialized) return;

    try {
      final emoji = iconEmoji ?? getIconEmojiForPlace(placeName);
      final title = isArriving
          ? '$partnerName sampai di $placeName'
          : '$partnerName meninggalkan $placeName';
      final body = isArriving
          ? '$emoji $partnerName telah sampai di $placeName'
          : '$emoji $partnerName baru saja meninggalkan $placeName';

      final androidDetails = AndroidNotificationDetails(
        _kGeofenceChannelId,
        _kGeofenceChannelName,
        channelDescription: _kGeofenceChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        enableVibration: true,
        playSound: true,
        subText: 'Us • Geofence',
        icon: '@mipmap/ic_launcher',
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      // Gunakan ID unik berdasarkan hash nama tempat agar notifikasi Kost dan Kampus tidak saling menimpa
      final notificationId = 2000 + (placeName.hashCode.abs() % 1000);

      await _plugin.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
      );
    } catch (e) {
      SafeLogger.warn(
        'Notifications',
        'Gagal menampilkan notifikasi geofence: $e',
      );
    }
  }

  /// Menampilkan notifikasi aktivitas pasangan (sedang di jalan, tabungan masuk/keluar,
  /// sapaan kangen/mood, atau hari penting baru) dengan bunyi & getar (Importance.high).
  static Future<void> showPartnerActivityNotification({
    required int id,
    required String title,
    required String body,
    String subText = 'Us • Pasangan',
  }) async {
    await initialize();
    if (!_initialized) return;
    try {
      final androidDetails = AndroidNotificationDetails(
        _kGeofenceChannelId,
        _kGeofenceChannelName,
        channelDescription: _kGeofenceChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        enableVibration: true,
        playSound: true,
        subText: subText,
        icon: '@mipmap/ic_launcher',
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
      );
    } catch (e) {
      SafeLogger.warn(
        'Notifications',
        'Gagal menampilkan notifikasi aktivitas pasangan: $e',
      );
    }
  }

  static String getIconEmojiForPlace(String placeName) {
    final lower = placeName.toLowerCase();
    if (lower.contains('kost') || lower.contains('kos') || lower.contains('asrama')) {
      return '🏠';
    } else if (lower.contains('kampus') ||
        lower.contains('kuliah') ||
        lower.contains('univ') ||
        lower.contains('sekolah')) {
      return '🎓';
    } else if (lower.contains('rumah') || lower.contains('home')) {
      return '🏡';
    } else if (lower.contains('kantor') || lower.contains('kerja') || lower.contains('office')) {
      return '💼';
    } else if (lower.contains('cafe') || lower.contains('kopi') || lower.contains('resto')) {
      return '☕';
    } else if (lower.contains('mall') || lower.contains('pasar') || lower.contains('toko')) {
      return '🛍️';
    } else if (lower.contains('stasiun') || lower.contains('bandara') || lower.contains('terminal')) {
      return '✈️';
    }
    return '📍';
  }

  /// Menjadwalkan pengingat untuk daftar tanggal penting pasangan.
  static Future<void> syncImportantDateReminders(
    List<ImportantDateItem> items,
  ) async {
    await initialize();
    if (!_initialized) return;

    try {
      // Batalkan notifikasi momen yang sudah dijadwalkan sebelumnya (ID 1000 ke atas)
      // agar tidak menghapus notifikasi ongoing jarak (ID 888)
      for (int i = 1000; i < 1150; i++) {
        await _plugin.cancel(id: i);
      }
      int notificationId = 1000;
      final now = tz.TZDateTime.now(tz.local);

      for (final item in items) {
        if (item.isArchived) continue;
        final baseDate = Formatters.parseCalendarDate(item.date);
        final nextOccurrence = item.isRecurringYearly
            ? Formatters.nextAnnualOccurrence(baseDate, referenceDate: now)
            : baseDate;

        for (final leadDays in item.reminderDaysBefore) {
          final triggerDate = nextOccurrence.subtract(Duration(days: leadDays));
          // Jadwalkan pada pukul 08:30 pagi waktu lokal (Asia/Jakarta)
          final scheduledTime = tz.TZDateTime(
            tz.local,
            triggerDate.year,
            triggerDate.month,
            triggerDate.day,
            8,
            30,
          );

          if (scheduledTime.isAfter(now)) {
            final leadText = leadDays == 0
                ? 'Hari ini adalah'
                : '$leadDays hari lagi menuju';
            await _plugin.zonedSchedule(
              id: notificationId++,
              title: 'Pengingat Momen Us',
              body:
                  '$leadText "${item.title}" (${Formatters.formatReadableDate(nextOccurrence)})',
              scheduledDate: scheduledTime,
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  'us_moments_channel',
                  'Pengingat Momen Penting',
                  channelDescription:
                      'Pengingat anniversary, ulang tahun, dan tanggal penting bersama',
                  importance: Importance.defaultImportance,
                  priority: Priority.defaultPriority,
                ),
                iOS: DarwinNotificationDetails(),
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            );
          }
        }
      }
    } catch (e) {
      SafeLogger.warn(
        'Notifications',
        'Penjadwalan pengingat lokal tidak didukung di perangkat/simulator ini',
      );
    }
  }
}

/// Repository untuk mengelola Tanggal Penting (`couples/{coupleId}/importantDates/{dateId}`).
class MomentsRepository {
  final bool isFirebaseAvailable;
  final SharedPreferences _prefs;
  final _uuid = const Uuid();

  final StreamController<List<ImportantDateItem>> _localDatesController =
      StreamController<List<ImportantDateItem>>.broadcast();

  static const _kLocalDatesPrefix = 'us_local_dates_';

  MomentsRepository({
    required this.isFirebaseAvailable,
    required SharedPreferences prefs,
  }) : _prefs = prefs;

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  Stream<List<ImportantDateItem>> watchImportantDates(String? coupleId) {
    if (coupleId == null || coupleId.isEmpty) {
      return Stream.value(const []);
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('importantDates')
          .where('isArchived', isEqualTo: false)
          .snapshots()
          .map((snap) {
            final items = snap.docs
                .map((d) => ImportantDateItem.fromMap(d.data()))
                .toList();
            final sorted = _sortByUpcoming(items);
            LocalReminderService.syncImportantDateReminders(sorted);
            return sorted;
          });
    }

    Future.microtask(() {
      final list = _readLocalDates(coupleId);
      _localDatesController.add(list);
    });
    return _localDatesController.stream;
  }

  Future<ImportantDateItem> addImportantDate({
    required String coupleId,
    required String creatorUid,
    required String title,
    required String dateIso,
    required MomentCategory category,
    bool isRecurringYearly = true,
    List<int> reminderDaysBefore = const [7, 3, 1, 0],
    String? note,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || cleanTitle.length > 80) {
      throw ArgumentError('Judul momen harus antara 1 hingga 80 karakter.');
    }
    // Validasi format YYYY-MM-DD
    Formatters.parseCalendarDate(dateIso);

    final now = DateTime.now();
    final dateId = 'dt_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
    final item = ImportantDateItem(
      dateId: dateId,
      title: cleanTitle,
      date: dateIso,
      category: category,
      isRecurringYearly: isRecurringYearly,
      reminderDaysBefore: reminderDaysBefore,
      note: note?.trim(),
      isArchived: false,
      createdByUid: creatorUid,
      createdAt: now,
      updatedAt: now,
    );

    if (isFirebaseAvailable) {
      await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('importantDates')
          .doc(dateId)
          .set({
            'dateId': item.dateId,
            'title': item.title,
            'date': item.date,
            'category': item.category.value,
            'isRecurringYearly': item.isRecurringYearly,
            'reminderDaysBefore': item.reminderDaysBefore,
            'note': item.note,
            'isArchived': false,
            'createdByUid': item.createdByUid,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
      return item;
    }

    final list = _readLocalDates(coupleId)..add(item);
    final sorted = _sortByUpcoming(list);
    await _writeLocalDates(coupleId, sorted);
    _localDatesController.add(sorted);
    await LocalReminderService.syncImportantDateReminders(sorted);
    return item;
  }

  Future<void> deleteImportantDate({
    required String coupleId,
    required String dateId,
  }) async {
    if (isFirebaseAvailable) {
      await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('importantDates')
          .doc(dateId)
          .delete();
      return;
    }

    final list = _readLocalDates(coupleId)
      ..removeWhere((e) => e.dateId == dateId);
    final sorted = _sortByUpcoming(list);
    await _writeLocalDates(coupleId, sorted);
    _localDatesController.add(sorted);
    await LocalReminderService.syncImportantDateReminders(sorted);
  }

  List<ImportantDateItem> _sortByUpcoming(List<ImportantDateItem> items) {
    final copy = List<ImportantDateItem>.from(items);
    copy.sort((a, b) {
      final daysA = Formatters.daysUntilNextOccurrence(
        Formatters.parseCalendarDate(a.date),
        isRecurringYearly: a.isRecurringYearly,
      );
      final daysB = Formatters.daysUntilNextOccurrence(
        Formatters.parseCalendarDate(b.date),
        isRecurringYearly: b.isRecurringYearly,
      );
      if (daysA < 0 && daysB >= 0) return 1;
      if (daysB < 0 && daysA >= 0) return -1;
      return daysA.compareTo(daysB);
    });
    return copy;
  }

  List<ImportantDateItem> _readLocalDates(String coupleId) {
    final raw = _prefs.getString('$_kLocalDatesPrefix$coupleId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final list = decoded
          .map(
            (e) =>
                ImportantDateItem.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .where((e) => !e.isArchived)
          .toList();
      return _sortByUpcoming(list);
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeLocalDates(
    String coupleId,
    List<ImportantDateItem> items,
  ) async {
    final encoded = jsonEncode(items.map((e) => e.toMap()).toList());
    await _prefs.setString('$_kLocalDatesPrefix$coupleId', encoded);
  }
}

final momentsRepositoryProvider = Provider<MomentsRepository>((ref) {
  final config = ref.watch(appBackendConfigProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  return MomentsRepository(
    isFirebaseAvailable: config.isFirebaseAvailable,
    prefs: prefs,
  );
});

final importantDatesStreamProvider = StreamProvider<List<ImportantDateItem>>((
  ref,
) {
  final coupleAsync = ref.watch(activeCoupleStreamProvider);
  final coupleId = coupleAsync.value?.coupleId;
  final repo = ref.watch(momentsRepositoryProvider);
  return repo.watchImportantDates(coupleId);
});
