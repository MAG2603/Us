import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_backend_config.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';

/// Status singkat (mood) atau sapaan cepat ("Kangen" / poke) antar pasangan.
/// Disimpan sebagai dokumen arsip di `couples/{coupleId}/importantDates/__status_{uid}__`
/// (`isArchived: true`) agar tidak muncul di Kalender dan tetap mematuhi aturan Firestore.
class CoupleMoodStatus {
  final String uid;
  final String senderName;
  final String message;
  final bool isPoke;
  final DateTime updatedAt;

  const CoupleMoodStatus({
    required this.uid,
    required this.senderName,
    required this.message,
    required this.isPoke,
    required this.updatedAt,
  });

  /// Status/mood hanya ditampilkan di Beranda/Peta jika masih hangat (< 12 jam).
  bool get isFresh =>
      DateTime.now().difference(updatedAt).abs() <= const Duration(hours: 12);

  Map<String, dynamic> toMap() => {
        'uid': uid,
        'senderName': senderName,
        'message': message,
        'isPoke': isPoke,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static CoupleMoodStatus? fromLocalMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    final msg = (map['message'] as String? ?? '').trim();
    if (msg.isEmpty) return null;
    return CoupleMoodStatus(
      uid: map['uid'] as String? ?? '',
      senderName: map['senderName'] as String? ?? '',
      message: msg,
      isPoke: map['isPoke'] as bool? ?? false,
      updatedAt:
          DateTime.tryParse(map['updatedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

class CoupleStatusService {
  final bool isFirebaseAvailable;
  final SharedPreferences _prefs;

  static const _kLocalPrefix = 'us_local_mood_status_';
  static const List<String> quickMoodPresets = [
    'Lagi kangen 💕',
    'Lagi kelas 📚',
    'Lagi di jalan 🛵',
    'Lagi makan 🍽️',
    'Lagi sibuk sebentar 💼',
    'Mau tidur 😴',
    'Semangat ya! ✨',
  ];

  final StreamController<({String coupleId, String uid, CoupleMoodStatus? status})>
      _localController = StreamController.broadcast();

  CoupleStatusService({
    required this.isFirebaseAvailable,
    required SharedPreferences prefs,
  }) : _prefs = prefs;

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  static String docIdFor(String uid) => '__status_$uid';

  String _localKey(String coupleId, String uid) =>
      '$_kLocalPrefix${coupleId}_$uid';

  Stream<CoupleMoodStatus?> watchStatus({
    required String? coupleId,
    required String? targetUid,
  }) {
    if (coupleId == null ||
        coupleId.isEmpty ||
        targetUid == null ||
        targetUid.isEmpty) {
      return Stream.value(null);
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('importantDates')
          .doc(docIdFor(targetUid))
          .snapshots()
          .map((snap) {
            if (!snap.exists || snap.data() == null) return null;
            final data = snap.data()!;
            final rawTitle = (data['title'] as String? ?? '').trim();
            final rawNote = (data['note'] as String? ?? '').trim();
            if ((!rawTitle.startsWith('MOOD:') && !rawTitle.startsWith('POKE:')) ||
                rawNote.isEmpty) {
              return null;
            }
            final isPoke = rawTitle.startsWith('POKE:');
            final senderName = rawTitle.substring(5).trim();
            DateTime updated = DateTime.now();
            final ts = data['updatedAt'] ?? data['createdAt'];
            if (ts is Timestamp) {
              updated = ts.toDate();
            }
            return CoupleMoodStatus(
              uid: targetUid,
              senderName: senderName,
              message: rawNote,
              isPoke: isPoke,
              updatedAt: updated,
            );
          })
          .handleError((_) {});
    }

    // Mode Lokal
    final controller = StreamController<CoupleMoodStatus?>.broadcast();
    void emitCurrent() {
      final raw = _prefs.getString(_localKey(coupleId, targetUid));
      if (raw == null || raw.isEmpty) {
        controller.add(null);
        return;
      }
      try {
        controller.add(
          CoupleMoodStatus.fromLocalMap(
            Map<String, dynamic>.from(jsonDecode(raw) as Map),
          ),
        );
      } catch (_) {
        controller.add(null);
      }
    }

    final sub = _localController.stream.listen((event) {
      if (event.coupleId == coupleId && event.uid == targetUid) {
        controller.add(event.status);
      }
    });
    Future.microtask(emitCurrent);
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Future<void> sendStatus({
    required String coupleId,
    required UserProfile sender,
    required String message,
    bool isPoke = false,
  }) async {
    final cleanMsg = message.trim();
    if (cleanMsg.isEmpty || coupleId.isEmpty) return;
    final cappedMsg =
        cleanMsg.length > 140 ? cleanMsg.substring(0, 140) : cleanMsg;
    final now = DateTime.now();
    final status = CoupleMoodStatus(
      uid: sender.uid,
      senderName: sender.displayName,
      message: cappedMsg,
      isPoke: isPoke,
      updatedAt: now,
    );

    if (isFirebaseAvailable) {
      final rawTitle = '${isPoke ? 'POKE' : 'MOOD'}:${sender.displayName}';
      final title = rawTitle.length > 80 ? rawTitle.substring(0, 80) : rawTitle;
      final dateIso =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('importantDates')
          .doc(docIdFor(sender.uid))
          .set({
            'dateId': docIdFor(sender.uid),
            'title': title,
            'date': dateIso,
            'category': 'custom',
            'note': cappedMsg,
            'createdByUid': sender.uid,
            'isRecurringYearly': false,
            'isArchived': true,
            'reminderDaysBefore': const <int>[],
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
      return;
    }

    await _prefs.setString(
      _localKey(coupleId, sender.uid),
      jsonEncode(status.toMap()),
    );
    _localController.add((
      coupleId: coupleId,
      uid: sender.uid,
      status: status,
    ));
  }
}

final coupleStatusServiceProvider = Provider<CoupleStatusService>((ref) {
  final config = ref.watch(appBackendConfigProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  return CoupleStatusService(
    isFirebaseAvailable: config.isFirebaseAvailable,
    prefs: prefs,
  );
});

final partnerMoodStatusStreamProvider = StreamProvider<CoupleMoodStatus?>((ref) {
  final user = ref.watch(currentUserStreamProvider).value;
  final couple = ref.watch(activeCoupleStreamProvider).value;
  final partnerUid =
      (user != null && couple != null) ? couple.partnerUidOf(user.uid) : null;
  final service = ref.watch(coupleStatusServiceProvider);
  return service.watchStatus(
    coupleId: couple?.coupleId,
    targetUid: partnerUid,
  );
});

final myMoodStatusStreamProvider = StreamProvider<CoupleMoodStatus?>((ref) {
  final user = ref.watch(currentUserStreamProvider).value;
  final couple = ref.watch(activeCoupleStreamProvider).value;
  final service = ref.watch(coupleStatusServiceProvider);
  return service.watchStatus(
    coupleId: couple?.coupleId,
    targetUid: user?.uid,
  );
});
