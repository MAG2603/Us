import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_backend_config.dart';
import '../../../core/logging/safe_logger.dart';
import '../domain/user_and_couple_models.dart';

/// Repository yang menangani Autentikasi (Email/Password) dan manajemen Ruang Pasangan (Couple Space).
/// Mendukung penuh Cloud Firestore + Firebase Auth (Spark Plan) dengan fallback otomatis ke
/// penyimpanan lokal terisolasi (SharedPreferences) jika konfigurasi Firebase belum dipasang.
class AuthAndCoupleRepository {
  final bool isFirebaseAvailable;
  final SharedPreferences _prefs;
  final _uuid = const Uuid();

  final StreamController<UserProfile?> _localAuthController =
      StreamController<UserProfile?>.broadcast();
  final StreamController<CoupleSpace?> _localCoupleController =
      StreamController<CoupleSpace?>.broadcast();

  DateTime? _lastAutoHealAttempt;
  bool _isHealingCouple = false;

  static const _kLocalCurrentUserId = 'us_local_current_uid';
  static const _kLocalUsersMap = 'us_local_users_map';
  static const _kLocalCouplesMap = 'us_local_couples_map';
  static const _kLocalInvitesMap = 'us_local_invites_map';

  AuthAndCoupleRepository({
    required this.isFirebaseAvailable,
    required SharedPreferences prefs,
  }) : _prefs = prefs;

  fb_auth.FirebaseAuth get _fbAuth => fb_auth.FirebaseAuth.instance;
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Mendapatkan stream profil pengguna yang sedang masuk.
  Stream<UserProfile?> watchCurrentUser() {
    if (isFirebaseAvailable) {
      return _fbAuth.authStateChanges().asyncExpand((fbUser) {
        if (fbUser == null) {
          return Stream.value(null);
        }
        return _firestore
            .collection('users')
            .doc(fbUser.uid)
            .snapshots()
            .map((snap) {
              if (!snap.exists || snap.data() == null) {
                return UserProfile(
                  uid: fbUser.uid,
                  email: fbUser.email ?? '',
                  displayName: fbUser.displayName ?? 'Anggota',
                  emailVerified: fbUser.emailVerified,
                  createdAt: DateTime.now(),
                  updatedAt: DateTime.now(),
                );
              }
              final profile = UserProfile.fromMap(snap.data()!);
              if (profile.activeCoupleId != null) {
                _syncPartnerUidIfNeeded(profile);
              } else {
                _tryAutoHealCoupleMembership(profile);
              }
              return profile.copyWith(emailVerified: fbUser.emailVerified);
            });
      });
    }

    // Mode Lokal
    Future.microtask(() => _localAuthController.add(getCurrentUserSync()));
    return _localAuthController.stream;
  }

  /// Sinkronisasi otomatis partnerUid milik pengguna saat ruang pasangan sudah memiliki 2 anggota
  /// atau pemulihan mandiri jika tautan ruang pasangan terputus.
  Future<void> _syncPartnerUidIfNeeded(UserProfile profile) async {
    if (!isFirebaseAvailable || profile.activeCoupleId == null) return;
    try {
      final cSnap = await _firestore
          .collection('couples')
          .doc(profile.activeCoupleId)
          .get();
      if (cSnap.exists && cSnap.data() != null) {
        final cSpace = CoupleSpace.fromMap(cSnap.data()!);
        if (cSpace.isActive && cSpace.memberUids.length >= 2) {
          final pUid = cSpace.partnerUidOf(profile.uid);
          if (pUid != null && pUid.isNotEmpty && profile.partnerUid != pUid) {
            await _firestore.collection('users').doc(profile.uid).update({
              'partnerUid': pUid,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        } else if (cSpace.status == 'disconnected' ||
            (cSpace.status == 'pending' && cSpace.memberUids.length <= 1)) {
          // Jika ruang saat ini terputus/pending/sendirian, periksa apakah pengguna sudah memiliki ruang pasangan aktif
          await _tryAutoHealCoupleMembership(profile);
        }
      } else {
        await _tryAutoHealCoupleMembership(profile);
      }
    } catch (_) {}
  }

  /// Memeriksa dan memulihkan tautan ruang pasangan aktif dari server Firestore secara otomatis (Self-Healing).
  Future<bool> checkAndHealCoupleMembership(UserProfile profile) async {
    return _tryAutoHealCoupleMembership(profile);
  }

  Future<bool> _tryAutoHealCoupleMembership(UserProfile profile) async {
    if (!isFirebaseAvailable) return false;
    final now = DateTime.now();
    if (_isHealingCouple) return false;
    if (_lastAutoHealAttempt != null &&
        now.difference(_lastAutoHealAttempt!).inSeconds < 8) {
      return false;
    }
    _isHealingCouple = true;
    _lastAutoHealAttempt = now;
    try {
      final snap = await _firestore
          .collection('couples')
          .where('memberUids', arrayContains: profile.uid)
          .where('status', isEqualTo: 'active')
          .limit(5)
          .get();

      CoupleSpace? bestActive;
      for (final doc in snap.docs) {
        final couple = CoupleSpace.fromMap(doc.data());
        if (couple.isActive && couple.memberUids.length >= 2) {
          if (bestActive == null ||
              couple.savingsBalanceIdr > bestActive.savingsBalanceIdr ||
              (couple.savingsBalanceIdr == bestActive.savingsBalanceIdr &&
                  couple.updatedAt.isAfter(bestActive.updatedAt))) {
            bestActive = couple;
          }
        }
      }

      if (bestActive != null && bestActive.coupleId != profile.activeCoupleId) {
        final partnerUid = bestActive.partnerUidOf(profile.uid);
        SafeLogger.info(
          'Auth',
          'Auto-healed active couple space ${bestActive.coupleId} for user ${profile.uid}',
        );
        await _firestore.collection('users').doc(profile.uid).update({
          'activeCoupleId': bestActive.coupleId,
          if (partnerUid != null && partnerUid.isNotEmpty)
            'partnerUid': partnerUid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return true;
      }
    } catch (e) {
      SafeLogger.warn('Auth', 'Auto-healing check failed: $e');
    } finally {
      _isHealingCouple = false;
    }
    return false;
  }

  /// Menilai apakah sebuah ruang pasangan benar-benar berisi data (tabungan, tanggal mulai, atau target)
  /// sehingga ruang kosong tidak pernah ditawarkan kembali saat pemulihan.
  static bool hasMeaningfulData(CoupleSpace c) {
    return c.savingsBalanceIdr > 0 ||
        (c.relationshipStartDate != null &&
            c.relationshipStartDate!.trim().isNotEmpty) ||
        (c.savingsGoalTitle != null &&
            c.savingsGoalTitle!.trim().isNotEmpty) ||
        (c.savingsGoalTargetIdr != null && c.savingsGoalTargetIdr! > 0);
  }

  /// Mencari ruang pasangan lama (`disconnected`) yang benar-benar menyimpan data (tabungan,
  /// tanggal mulai, atau target) milik pengguna saat ini. Ruang kosong dan ruang yang lebih kecil
  /// dari ruang aktif saat ini tidak akan ditawarkan agar pengguna tidak salah memulihkan ruang kosong.
  Future<List<CoupleSpace>> findRestorableCoupleSpaces(
    UserProfile user, {
    CoupleSpace? currentActiveCouple,
  }) async {
    final List<CoupleSpace> candidates = [];
    CoupleSpace? activeCouple = currentActiveCouple;

    if (isFirebaseAvailable) {
      try {
        final snap = await _firestore
            .collection('couples')
            .where('memberUids', arrayContains: user.uid)
            .get();
        for (final doc in snap.docs) {
          final c = CoupleSpace.fromMap(doc.data());
          if (c.coupleId == user.activeCoupleId) {
            activeCouple ??= c;
            continue;
          }
          if (c.status == 'disconnected' &&
              c.memberUids.length >= 2 &&
              hasMeaningfulData(c)) {
            candidates.add(c);
          }
        }
      } catch (e) {
        SafeLogger.warn('Auth', 'Gagal mencari ruang lama: $e');
      }
    } else {
      final couples = _readLocalMap(_kLocalCouplesMap);
      for (final raw in couples.values) {
        final c = CoupleSpace.fromMap(Map<String, dynamic>.from(raw as Map));
        if (c.coupleId == user.activeCoupleId) {
          activeCouple ??= c;
          continue;
        }
        if (c.memberUids.contains(user.uid) &&
            c.status == 'disconnected' &&
            c.memberUids.length >= 2 &&
            hasMeaningfulData(c)) {
          candidates.add(c);
        }
      }
    }

    // Jika ruang aktif saat ini sudah berisi data, sembunyikan ruang lama yang tidak punya data lebih besar
    final cur = activeCouple;
    if (cur != null && cur.isActive && hasMeaningfulData(cur)) {
      final curHasStartDate = cur.relationshipStartDate != null &&
          cur.relationshipStartDate!.trim().isNotEmpty;
      candidates.removeWhere((c) {
        final candHasStartDate = c.relationshipStartDate != null &&
            c.relationshipStartDate!.trim().isNotEmpty;
        final hasMoreSavings = c.savingsBalanceIdr > cur.savingsBalanceIdr;
        final fillsMissingDate = !curHasStartDate && candHasStartDate;
        return !hasMoreSavings && !fillsMissingDate;
      });
    }

    int score(CoupleSpace c) {
      var s = 0;
      if (user.partnerUid != null &&
          c.memberUids.contains(user.partnerUid)) {
        s += 20;
      }
      if (c.relationshipStartDate != null &&
          c.relationshipStartDate!.isNotEmpty) {
        s += 10;
      }
      return s;
    }

    candidates.sort((a, b) {
      final bySavings = b.savingsBalanceIdr.compareTo(a.savingsBalanceIdr);
      if (bySavings != 0) return bySavings;
      final byScore = score(b).compareTo(score(a));
      if (byScore != 0) return byScore;
      return b.updatedAt.compareTo(a.updatedAt);
    });

    return candidates;
  }

  /// Mengaktifkan kembali ruang pasangan lama beserta seluruh data (tabungan, tanggal jadian,
  /// hari penting, tempat geofence, dan riwayat singgah). Ruang baru saat ini (jika berbeda)
  /// ditandai `disconnected` agar perangkat pasangan otomatis berpindah ke ruang lama saat dibuka.
  Future<CoupleSpace> restorePreviousCoupleSpace({
    required UserProfile currentUser,
    required CoupleSpace targetCouple,
    String? currentCoupleIdToDisconnect,
  }) async {
    if (!targetCouple.memberUids.contains(currentUser.uid)) {
      throw StateError('Anda bukan anggota dari ruang pasangan tersebut.');
    }

    final now = DateTime.now();
    final partnerUid = targetCouple.partnerUidOf(currentUser.uid);

    if (isFirebaseAvailable) {
      final batch = _firestore.batch();
      batch.update(_firestore.collection('couples').doc(targetCouple.coupleId), {
        'status': 'active',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (currentCoupleIdToDisconnect != null &&
          currentCoupleIdToDisconnect.isNotEmpty &&
          currentCoupleIdToDisconnect != targetCouple.coupleId) {
        batch.update(
          _firestore.collection('couples').doc(currentCoupleIdToDisconnect),
          {
            'status': 'disconnected',
            'updatedAt': FieldValue.serverTimestamp(),
          },
        );
      }
      batch.update(_firestore.collection('users').doc(currentUser.uid), {
        'activeCoupleId': targetCouple.coupleId,
        'partnerUid': partnerUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(
        _firestore
            .collection('users')
            .doc(currentUser.uid)
            .collection('location')
            .doc('settings'),
        {
          'uid': currentUser.uid,
          'coupleId': targetCouple.coupleId,
          'sharingEnabled': true,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();
      if (currentCoupleIdToDisconnect != null &&
          currentCoupleIdToDisconnect.isNotEmpty &&
          currentCoupleIdToDisconnect != targetCouple.coupleId) {
        await _revokeLocalPendingInvitesForCouple(currentCoupleIdToDisconnect);
      }
      return targetCouple.copyWith(status: 'active', updatedAt: now);
    }

    // Mode Lokal
    final couples = _readLocalMap(_kLocalCouplesMap);
    final restored = targetCouple.copyWith(status: 'active', updatedAt: now);
    couples[targetCouple.coupleId] = restored.toMap();

    if (currentCoupleIdToDisconnect != null &&
        currentCoupleIdToDisconnect.isNotEmpty &&
        currentCoupleIdToDisconnect != targetCouple.coupleId) {
      final rawCur = couples[currentCoupleIdToDisconnect];
      if (rawCur != null) {
        final cur = CoupleSpace.fromMap(
          Map<String, dynamic>.from(rawCur as Map),
        );
        couples[currentCoupleIdToDisconnect] = cur
            .copyWith(status: 'disconnected', updatedAt: now)
            .toMap();
      }
    }
    await _writeLocalMap(_kLocalCouplesMap, couples);

    final users = _readLocalMap(_kLocalUsersMap);
    final uMap = Map<String, dynamic>.from(users[currentUser.uid] as Map);
    final updatedUser = UserProfile.fromMap(uMap).copyWith(
      activeCoupleId: targetCouple.coupleId,
      partnerUid: partnerUid,
      updatedAt: now,
    );
    uMap.addAll(updatedUser.toMap());
    users[currentUser.uid] = uMap;
    await _writeLocalMap(_kLocalUsersMap, users);

    _localAuthController.add(updatedUser);
    _localCoupleController.add(restored);
    return restored;
  }

  /// Mendapatkan kode undangan lokal yang masih berlaku untuk ruang pasangan (jika ada).
  String? getLatestPendingInviteCodeSync(String? coupleId) {
    if (coupleId == null || coupleId.isEmpty) return null;
    final invites = _readLocalMap(_kLocalInvitesMap);
    DateTime? latestTime;
    String? latestCode;

    for (final entry in invites.values) {
      final map = Map<String, dynamic>.from(entry as Map);
      if (map['coupleId'] == coupleId && map['status'] == 'pending') {
        final inv = CoupleInvitation.fromMap(
          map,
          rawCode: map['rawCodePreview'] as String?,
        );
        if (!inv.isExpired() && inv.rawCodeForCreatorOnly != null) {
          if (latestTime == null || inv.createdAt.isAfter(latestTime)) {
            latestTime = inv.createdAt;
            latestCode = inv.rawCodeForCreatorOnly;
          }
        }
      }
    }
    return latestCode;
  }

  /// Mendapatkan daftar akun lokal pada perangkat ini untuk mempermudah pengujian perpindahan antara Akun 1 (Biru) dan Akun 2 (Pink).
  List<UserProfile> listLocalAccountsSync() {
    if (isFirebaseAvailable) return const [];
    final users = _readLocalMap(_kLocalUsersMap);
    final result = <UserProfile>[];
    for (final entry in users.values) {
      final map = Map<String, dynamic>.from(entry as Map);
      result.add(UserProfile.fromMap(map));
    }
    result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }

  /// Beralih akun lokal secara instan untuk menguji alur 2 pengguna di 1 perangkat.
  Future<UserProfile> switchLocalAccount(String targetUid) async {
    final users = _readLocalMap(_kLocalUsersMap);
    final raw = users[targetUid];
    if (raw == null) {
      throw StateError('Akun lokal tidak ditemukan.');
    }
    final profile = UserProfile.fromMap(Map<String, dynamic>.from(raw as Map));
    await _prefs.setString(_kLocalCurrentUserId, profile.uid);
    _localAuthController.add(profile);
    _notifyLocalCouple(profile.activeCoupleId);
    return profile;
  }

  UserProfile? getCurrentUserSync() {
    if (isFirebaseAvailable) {
      final fbUser = _fbAuth.currentUser;
      if (fbUser == null) return null;
      return UserProfile(
        uid: fbUser.uid,
        email: fbUser.email ?? '',
        displayName: fbUser.displayName ?? 'Anggota',
        emailVerified: fbUser.emailVerified,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
    }

    final uid = _prefs.getString(_kLocalCurrentUserId);
    if (uid == null) return null;
    final users = _readLocalMap(_kLocalUsersMap);
    final raw = users[uid];
    if (raw == null) return null;
    return UserProfile.fromMap(Map<String, dynamic>.from(raw as Map));
  }

  /// Pendaftaran akun baru dengan Email & Password (AUTH-01 & AUTH-02).
  Future<UserProfile> signUp({
    required String email,
    required String password,
    required String displayName,
    String? birthdayIso,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = displayName.trim();
    if (cleanName.isEmpty || cleanName.length > 50) {
      throw ArgumentError('Nama tampilan harus diisi (1–50 karakter).');
    }
    if (!cleanEmail.contains('@')) {
      throw ArgumentError('Format alamat email tidak valid.');
    }
    if (password.length < 8) {
      throw ArgumentError('Password minimal terdiri dari 8 karakter.');
    }

    final now = DateTime.now();

    if (isFirebaseAvailable) {
      try {
        final cred = await _fbAuth.createUserWithEmailAndPassword(
          email: cleanEmail,
          password: password,
        );
        final fbUser = cred.user!;
        await fbUser.updateDisplayName(cleanName);
        try {
          await fbUser.sendEmailVerification();
        } catch (e) {
          SafeLogger.warn('Auth', 'Gagal mengirim email verifikasi awal');
        }

        final profile = UserProfile(
          uid: fbUser.uid,
          email: cleanEmail,
          displayName: cleanName,
          birthday: birthdayIso,
          emailVerified: fbUser.emailVerified,
          createdAt: now,
          updatedAt: now,
        );

        await _firestore.collection('users').doc(fbUser.uid).set({
          'uid': profile.uid,
          'email': profile.email,
          'displayName': profile.displayName,
          'birthday': profile.birthday,
          'activeCoupleId': null,
          'partnerUid': null,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });

        return profile;
      } on fb_auth.FirebaseAuthException catch (e) {
        if (e.code == 'operation-not-allowed' ||
            e.code == 'configuration-not-found' ||
            (e.message?.contains('CONFIGURATION_NOT_FOUND') ?? false)) {
          throw StateError(
            'Firebase Authentication belum diaktifkan di Firebase Console.\n'
            'Buka Firebase Console > Authentication > Sign-in method, lalu aktifkan provider "Email/Password".',
          );
        }
        if (e.code == 'email-already-in-use') {
          throw StateError('Alamat email ini sudah terdaftar. Silakan login.');
        }
        if (e.code == 'weak-password') {
          throw StateError('Password terlalu lemah. Gunakan minimal 8 karakter.');
        }
        throw StateError(e.message ?? 'Pendaftaran gagal (${e.code}).');
      }
    }

    // Mode Lokal
    final users = _readLocalMap(_kLocalUsersMap);
    for (final entry in users.values) {
      final map = Map<String, dynamic>.from(entry as Map);
      if ((map['email'] as String?)?.toLowerCase() == cleanEmail) {
        throw StateError('Email sudah terdaftar pada perangkat ini.');
      }
    }

    final uid = 'usr_${_uuid.v4().substring(0, 8)}';
    final profile = UserProfile(
      uid: uid,
      email: cleanEmail,
      displayName: cleanName,
      birthday: birthdayIso,
      emailVerified: true,
      createdAt: now,
      updatedAt: now,
    );

    final record = profile.toMap()..['passwordHash'] = _hashPassword(password);
    users[uid] = record;
    await _writeLocalMap(_kLocalUsersMap, users);
    await _prefs.setString(_kLocalCurrentUserId, uid);
    _localAuthController.add(profile);
    return profile;
  }

  /// Masuk dengan Email & Password (AUTH-01).
  Future<UserProfile> signIn({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    if (isFirebaseAvailable) {
      try {
        final cred = await _fbAuth.signInWithEmailAndPassword(
          email: cleanEmail,
          password: password,
        );
        final fbUser = cred.user!;
        final doc = await _firestore.collection('users').doc(fbUser.uid).get();
        if (doc.exists && doc.data() != null) {
          return UserProfile.fromMap(doc.data()!);
        }
        final fallback = UserProfile(
          uid: fbUser.uid,
          email: cleanEmail,
          displayName: fbUser.displayName ?? 'Anggota',
          emailVerified: fbUser.emailVerified,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        await _firestore.collection('users').doc(fbUser.uid).set({
          'uid': fallback.uid,
          'email': fallback.email,
          'displayName': fallback.displayName,
          'activeCoupleId': null,
          'partnerUid': null,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return fallback;
      } on fb_auth.FirebaseAuthException catch (e) {
        if (e.code == 'operation-not-allowed' ||
            e.code == 'configuration-not-found' ||
            (e.message?.contains('CONFIGURATION_NOT_FOUND') ?? false)) {
          throw StateError(
            'Firebase Authentication belum diaktifkan di Firebase Console.\n'
            'Buka Firebase Console > Authentication > Sign-in method, lalu aktifkan provider "Email/Password".',
          );
        }
        if (e.code == 'user-not-found' ||
            e.code == 'wrong-password' ||
            e.code == 'invalid-credential') {
          throw StateError('Email atau password tidak sesuai.');
        }
        throw StateError(e.message ?? 'Gagal masuk (${e.code}).');
      }
    }

    // Mode Lokal
    final users = _readLocalMap(_kLocalUsersMap);
    final expectedHash = _hashPassword(password);
    for (final entry in users.values) {
      final map = Map<String, dynamic>.from(entry as Map);
      if ((map['email'] as String?)?.toLowerCase() == cleanEmail) {
        if (map['passwordHash'] != expectedHash) {
          throw StateError('Email atau password yang Anda masukkan salah.');
        }
        final profile = UserProfile.fromMap(map);
        await _prefs.setString(_kLocalCurrentUserId, profile.uid);
        _localAuthController.add(profile);
        _notifyLocalCouple(profile.activeCoupleId);
        return profile;
      }
    }
    throw StateError('Akun dengan email tersebut tidak ditemukan.');
  }

  /// Mengirim email reset password (AUTH-02).
  Future<void> sendPasswordResetEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!cleanEmail.contains('@')) {
      throw ArgumentError('Masukkan alamat email yang valid.');
    }
    if (isFirebaseAvailable) {
      await _fbAuth.sendPasswordResetEmail(email: cleanEmail);
      return;
    }
    // Di mode lokal, pastikan email terdaftar
    final users = _readLocalMap(_kLocalUsersMap);
    final exists = users.values.any((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return (m['email'] as String?)?.toLowerCase() == cleanEmail;
    });
    if (!exists) {
      throw StateError('Email belum terdaftar di penyimpanan lokal.');
    }
  }

  /// Memperbarui nama tampilan, ulang tahun, dan foto avatar pengguna (AUTH-03 & MOM-04).
  Future<UserProfile> updateProfile({
    required String uid,
    required String displayName,
    String? birthdayIso,
    String? avatarUrl,
    bool clearAvatar = false,
    String? gender,
  }) async {
    final cleanName = displayName.trim();
    if (cleanName.isEmpty || cleanName.length > 50) {
      throw ArgumentError('Nama tampilan harus 1–50 karakter.');
    }

    if (isFirebaseAvailable) {
      final updates = <String, dynamic>{
        'displayName': cleanName,
        'birthday': birthdayIso,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (gender != null) {
        updates['gender'] = gender;
      }
      if (clearAvatar) {
        updates['avatarUrl'] = null;
      } else if (avatarUrl != null) {
        updates['avatarUrl'] = avatarUrl;
      }

      await _firestore.collection('users').doc(uid).update(updates);
      final snap = await _firestore.collection('users').doc(uid).get();
      final updated = UserProfile.fromMap(snap.data()!);
      if (updated.activeCoupleId != null) {
        final coupleUpdates = <String, dynamic>{
          'memberNames.$uid': cleanName,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (clearAvatar) {
          coupleUpdates['memberAvatars.$uid'] = FieldValue.delete();
        } else if (avatarUrl != null) {
          coupleUpdates['memberAvatars.$uid'] = avatarUrl;
        }

        await _firestore
            .collection('couples')
            .doc(updated.activeCoupleId)
            .update(coupleUpdates);
      }
      return updated;
    }

    final users = _readLocalMap(_kLocalUsersMap);
    final raw = users[uid];
    if (raw == null) throw StateError('Profil pengguna tidak ditemukan.');
    final currentMap = Map<String, dynamic>.from(raw as Map);
    final updated = UserProfile.fromMap(currentMap).copyWith(
      displayName: cleanName,
      birthday: birthdayIso,
      avatarUrl: avatarUrl,
      clearAvatar: clearAvatar,
      gender: gender,
      updatedAt: DateTime.now(),
    );
    currentMap.addAll(updated.toMap());
    users[uid] = currentMap;
    await _writeLocalMap(_kLocalUsersMap, users);

    if (updated.activeCoupleId != null) {
      final couples = _readLocalMap(_kLocalCouplesMap);
      final cRaw = couples[updated.activeCoupleId!];
      if (cRaw != null) {
        final couple = CoupleSpace.fromMap(
          Map<String, dynamic>.from(cRaw as Map),
        );
        final nextNames = Map<String, String>.from(couple.memberNames)
          ..[uid] = cleanName;
        final nextAvatars = Map<String, String>.from(couple.memberAvatars);
        if (clearAvatar) {
          nextAvatars.remove(uid);
        } else if (avatarUrl != null) {
          nextAvatars[uid] = avatarUrl;
        }

        final nextCouple = couple.copyWith(
          memberNames: nextNames,
          memberAvatars: nextAvatars,
          updatedAt: DateTime.now(),
        );
        couples[couple.coupleId] = nextCouple.toMap();
        await _writeLocalMap(_kLocalCouplesMap, couples);
        _localCoupleController.add(nextCouple);
      }
    }

    _localAuthController.add(updated);
    return updated;
  }

  /// Keluar dari sesi saat ini (Logout).
  Future<void> signOut() async {
    if (isFirebaseAvailable) {
      await _fbAuth.signOut();
      return;
    }
    await _prefs.remove(_kLocalCurrentUserId);
    _localAuthController.add(null);
    _localCoupleController.add(null);
  }

  /// Memantau ruang pasangan aktif (`couples/{coupleId}`).
  Stream<CoupleSpace?> watchCoupleSpace(String? coupleId) {
    if (coupleId == null || coupleId.isEmpty) {
      return Stream.value(null);
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('couples')
          .doc(coupleId)
          .snapshots()
          .map((snap) {
            if (!snap.exists || snap.data() == null) return null;
            return CoupleSpace.fromMap(snap.data()!);
          });
    }

    Future.microtask(() => _notifyLocalCouple(coupleId));
    return _localCoupleController.stream;
  }

  CoupleSpace? getCoupleSpaceSync(String? coupleId) {
    if (coupleId == null) return null;
    final couples = _readLocalMap(_kLocalCouplesMap);
    final raw = couples[coupleId];
    if (raw == null) return null;
    return CoupleSpace.fromMap(Map<String, dynamic>.from(raw as Map));
  }

  /// Membuat ruang pasangan baru dan menghasilkan kode undangan 8 karakter sekali pakai (AUTH-04 & AUTH-05).
  Future<({CoupleSpace couple, CoupleInvitation invitation})>
  createCoupleSpaceAndInvite({
    required UserProfile creator,
    String? relationshipStartDateIso,
  }) async {
    final now = DateTime.now();
    final coupleId = 'cpl_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
    final rawInviteCode = _generateSecureInviteCode();
    final inviteHash = CoupleInvitation.hashInviteCode(rawInviteCode);
    final expiresAt = now.add(const Duration(minutes: 10));

    final couple = CoupleSpace(
      coupleId: coupleId,
      memberUids: [creator.uid],
      memberNames: {creator.uid: creator.displayName},
      status: 'pending',
      relationshipStartDate: relationshipStartDateIso,
      timezone: 'Asia/Jakarta',
      savingsBalanceIdr: 0,
      createdAt: now,
      updatedAt: now,
    );

    final invitation = CoupleInvitation(
      inviteCodeHash: inviteHash,
      rawCodeForCreatorOnly: rawInviteCode,
      coupleId: coupleId,
      creatorUid: creator.uid,
      creatorName: creator.displayName,
      status: 'pending',
      expiresAt: expiresAt,
      createdAt: now,
    );

    if (isFirebaseAvailable) {
      final batch = _firestore.batch();
      final coupleRef = _firestore.collection('couples').doc(coupleId);
      final memberRef = coupleRef.collection('members').doc(creator.uid);
      final inviteRef = _firestore.collection('invites').doc(inviteHash);
      final userRef = _firestore.collection('users').doc(creator.uid);

      batch.set(coupleRef, {
        'coupleId': coupleId,
        'memberUids': [creator.uid],
        'memberNames': {creator.uid: creator.displayName},
        'status': 'pending',
        'relationshipStartDate': relationshipStartDateIso,
        'timezone': 'Asia/Jakarta',
        'savingsBalanceIdr': 0,
        'savingsGoalTitle': null,
        'savingsGoalTargetIdr': null,
        'lastTransactionId': null,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      batch.set(memberRef, {
        'uid': creator.uid,
        'displayName': creator.displayName,
        'joinedAt': FieldValue.serverTimestamp(),
        'status': 'active',
      });

      batch.set(inviteRef, {
        'inviteCodeHash': inviteHash,
        'coupleId': coupleId,
        'creatorUid': creator.uid,
        'creatorName': creator.displayName,
        'status': 'pending',
        'expiresAt': Timestamp.fromDate(expiresAt),
        'createdAt': FieldValue.serverTimestamp(),
        'acceptedByUid': null,
      });

      batch.update(userRef, {
        'activeCoupleId': coupleId,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();
      await _cacheLocalPendingInvite(
        coupleId: coupleId,
        inviteHash: inviteHash,
        invitation: invitation,
        rawInviteCode: rawInviteCode,
      );
      return (couple: couple, invitation: invitation);
    }

    // Mode Lokal
    final couples = _readLocalMap(_kLocalCouplesMap);
    couples[coupleId] = couple.toMap();
    await _writeLocalMap(_kLocalCouplesMap, couples);

    await _cacheLocalPendingInvite(
      coupleId: coupleId,
      inviteHash: inviteHash,
      invitation: invitation,
      rawInviteCode: rawInviteCode,
    );

    final users = _readLocalMap(_kLocalUsersMap);
    final uMap = Map<String, dynamic>.from(users[creator.uid] as Map);
    final updatedUser = UserProfile.fromMap(uMap).copyWith(
      activeCoupleId: coupleId,
      updatedAt: now,
    );
    uMap.addAll(updatedUser.toMap());
    users[creator.uid] = uMap;
    await _writeLocalMap(_kLocalUsersMap, users);

    _localAuthController.add(updatedUser);
    _localCoupleController.add(couple);
    return (couple: couple, invitation: invitation);
  }

  /// Membuat ulang kode undangan baru jika kode sebelumnya kedaluwarsa (10 menit).
  Future<CoupleInvitation> regenerateInviteCode({
    required UserProfile creator,
    required String coupleId,
  }) async {
    final now = DateTime.now();
    final rawInviteCode = _generateSecureInviteCode();
    final inviteHash = CoupleInvitation.hashInviteCode(rawInviteCode);
    final expiresAt = now.add(const Duration(minutes: 10));

    final invitation = CoupleInvitation(
      inviteCodeHash: inviteHash,
      rawCodeForCreatorOnly: rawInviteCode,
      coupleId: coupleId,
      creatorUid: creator.uid,
      creatorName: creator.displayName,
      status: 'pending',
      expiresAt: expiresAt,
      createdAt: now,
    );

    if (isFirebaseAvailable) {
      await _firestore.collection('invites').doc(inviteHash).set({
        'inviteCodeHash': inviteHash,
        'coupleId': coupleId,
        'creatorUid': creator.uid,
        'creatorName': creator.displayName,
        'status': 'pending',
        'expiresAt': Timestamp.fromDate(expiresAt),
        'createdAt': FieldValue.serverTimestamp(),
        'acceptedByUid': null,
      });
      await _cacheLocalPendingInvite(
        coupleId: coupleId,
        inviteHash: inviteHash,
        invitation: invitation,
        rawInviteCode: rawInviteCode,
      );
      return invitation;
    }

    await _cacheLocalPendingInvite(
      coupleId: coupleId,
      inviteHash: inviteHash,
      invitation: invitation,
      rawInviteCode: rawInviteCode,
    );
    return invitation;
  }

  /// Menyimpan preview kode undangan terbaru secara lokal (baik mode Firebase maupun Lokal)
  /// dan menandai kode lama milik coupleId yang sama sebagai revoked agar UI selalu menampilkan kode aktif.
  Future<void> _cacheLocalPendingInvite({
    required String coupleId,
    required String inviteHash,
    required CoupleInvitation invitation,
    required String rawInviteCode,
  }) async {
    final invites = _readLocalMap(_kLocalInvitesMap);
    for (final key in invites.keys.toList()) {
      final entry = invites[key];
      if (entry is Map &&
          entry['coupleId'] == coupleId &&
          entry['status'] == 'pending') {
        final updated = Map<String, dynamic>.from(entry)
          ..['status'] = 'revoked';
        invites[key] = updated;
      }
    }
    invites[inviteHash] = invitation.toMap()
      ..['rawCodePreview'] = rawInviteCode;
    await _writeLocalMap(_kLocalInvitesMap, invites);
  }

  Future<void> _revokeLocalPendingInvitesForCouple(String coupleId) async {
    final invites = _readLocalMap(_kLocalInvitesMap);
    bool changed = false;
    for (final key in invites.keys.toList()) {
      final entry = invites[key];
      if (entry is Map &&
          entry['coupleId'] == coupleId &&
          entry['status'] == 'pending') {
        final updated = Map<String, dynamic>.from(entry)
          ..['status'] = 'revoked';
        invites[key] = updated;
        changed = true;
      }
    }
    if (changed) {
      await _writeLocalMap(_kLocalInvitesMap, invites);
    }
  }

  /// Bergabung ke ruang pasangan menggunakan kode undangan (AUTH-06 & AUTH-07).
  /// Divalidasi secara atomik:
  /// - Undangan harus berstatus `pending` dan belum kedaluwarsa.
  /// - Ruang pasangan belum penuh (`memberUids.length == 1`).
  /// - Pengguna ke-3 ditolak secara permanen.
  Future<CoupleSpace> joinCoupleWithInviteCode({
    required UserProfile joiner,
    required String rawInviteCode,
  }) async {
    final inviteHash = CoupleInvitation.hashInviteCode(rawInviteCode);
    final now = DateTime.now();

    if (isFirebaseAvailable) {
      return _firestore.runTransaction((tx) async {
        final inviteRef = _firestore.collection('invites').doc(inviteHash);
        final inviteSnap = await tx.get(inviteRef);
        if (!inviteSnap.exists || inviteSnap.data() == null) {
          throw StateError('Kode undangan tidak ditemukan atau tidak valid.');
        }

        final invite = CoupleInvitation.fromMap(inviteSnap.data()!);
        if (invite.status != 'pending') {
          throw StateError('Kode undangan ini sudah pernah digunakan.');
        }
        if (invite.isExpired(now: now)) {
          throw StateError(
            'Kode undangan sudah kedaluwarsa. Minta pasangan membuat kode baru.',
          );
        }
        if (invite.creatorUid == joiner.uid) {
          throw StateError('Anda tidak dapat menerima undangan milik sendiri.');
        }

        final coupleRef = _firestore.collection('couples').doc(invite.coupleId);
        final coupleSnap = await tx.get(coupleRef);
        if (!coupleSnap.exists || coupleSnap.data() == null) {
          throw StateError('Ruang pasangan tidak ditemukan.');
        }

        final couple = CoupleSpace.fromMap(coupleSnap.data()!);
        if (couple.memberUids.length >= 2 || couple.status != 'pending') {
          throw StateError(
            'Akses ditolak: Ruang pasangan ini sudah penuh (maksimal 2 akun).',
          );
        }

        final creatorUid = couple.memberUids.first;
        final updatedMembers = [creatorUid, joiner.uid];
        final updatedNames = Map<String, String>.from(couple.memberNames)
          ..[joiner.uid] = joiner.displayName;

        tx.update(inviteRef, {
          'status': 'accepted',
          'acceptedByUid': joiner.uid,
        });

        tx.update(coupleRef, {
          'memberUids': updatedMembers,
          'memberNames': updatedNames,
          'status': 'active',
          'updatedAt': FieldValue.serverTimestamp(),
        });

        tx.set(coupleRef.collection('members').doc(joiner.uid), {
          'uid': joiner.uid,
          'displayName': joiner.displayName,
          'joinedAt': FieldValue.serverTimestamp(),
          'status': 'active',
        });

        tx.update(_firestore.collection('users').doc(joiner.uid), {
          'activeCoupleId': couple.coupleId,
          'partnerUid': creatorUid,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        return couple.copyWith(
          memberUids: updatedMembers,
          memberNames: updatedNames,
          status: 'active',
          updatedAt: now,
        );
      });
    }

    // Mode Lokal
    final invites = _readLocalMap(_kLocalInvitesMap);
    final rawInvite = invites[inviteHash];
    if (rawInvite == null) {
      throw StateError('Kode undangan tidak ditemukan atau tidak valid.');
    }
    final invite = CoupleInvitation.fromMap(
      Map<String, dynamic>.from(rawInvite as Map),
    );
    if (invite.status != 'pending') {
      throw StateError('Kode undangan sudah pernah digunakan.');
    }
    if (invite.isExpired(now: now)) {
      throw StateError('Kode undangan sudah kedaluwarsa (lebih dari 10 menit).');
    }
    if (invite.creatorUid == joiner.uid) {
      throw StateError('Anda tidak dapat menerima undangan milik sendiri.');
    }

    final couples = _readLocalMap(_kLocalCouplesMap);
    final rawCouple = couples[invite.coupleId];
    if (rawCouple == null) {
      throw StateError('Ruang pasangan tidak ditemukan.');
    }
    final couple = CoupleSpace.fromMap(
      Map<String, dynamic>.from(rawCouple as Map),
    );
    if (couple.memberUids.length >= 2) {
      throw StateError(
        'Akses ditolak: Ruang pasangan sudah berisi 2 anggota aktif.',
      );
    }

    final creatorUid = couple.memberUids.first;
    final updatedMembers = [creatorUid, joiner.uid];
    final updatedNames = Map<String, String>.from(couple.memberNames)
      ..[joiner.uid] = joiner.displayName;

    final updatedCouple = couple.copyWith(
      memberUids: updatedMembers,
      memberNames: updatedNames,
      status: 'active',
      updatedAt: now,
    );
    couples[couple.coupleId] = updatedCouple.toMap();
    await _writeLocalMap(_kLocalCouplesMap, couples);

    invites[inviteHash] = (invite.toMap()
      ..['status'] = 'accepted'
      ..['acceptedByUid'] = joiner.uid);
    await _writeLocalMap(_kLocalInvitesMap, invites);

    final users = _readLocalMap(_kLocalUsersMap);
    // Update joiner
    final jMap = Map<String, dynamic>.from(users[joiner.uid] as Map);
    final updatedJoiner = UserProfile.fromMap(jMap).copyWith(
      activeCoupleId: couple.coupleId,
      partnerUid: creatorUid,
      updatedAt: now,
    );
    jMap.addAll(updatedJoiner.toMap());
    users[joiner.uid] = jMap;

    // Update creator
    if (users[creatorUid] != null) {
      final cMap = Map<String, dynamic>.from(users[creatorUid] as Map);
      final updatedCreator = UserProfile.fromMap(cMap).copyWith(
        partnerUid: joiner.uid,
        updatedAt: now,
      );
      cMap.addAll(updatedCreator.toMap());
      users[creatorUid] = cMap;
    }

    await _writeLocalMap(_kLocalUsersMap, users);
    _localAuthController.add(updatedJoiner);
    _localCoupleController.add(updatedCouple);
    return updatedCouple;
  }

  /// Memperbarui tanggal mulai hubungan atau target tabungan bersama pada dokumen `couples/{coupleId}`.
  Future<void> updateCoupleMetadata({
    required String coupleId,
    String? relationshipStartDateIso,
    String? savingsGoalTitle,
    int? savingsGoalTargetIdr,
  }) async {
    final now = DateTime.now();
    if (isFirebaseAvailable) {
      final updates = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (relationshipStartDateIso != null) {
        updates['relationshipStartDate'] = relationshipStartDateIso;
      }
      if (savingsGoalTitle != null) {
        updates['savingsGoalTitle'] = savingsGoalTitle;
      }
      if (savingsGoalTargetIdr != null) {
        updates['savingsGoalTargetIdr'] = savingsGoalTargetIdr;
      }
      await _firestore.collection('couples').doc(coupleId).update(updates);
      return;
    }

    final couples = _readLocalMap(_kLocalCouplesMap);
    final raw = couples[coupleId];
    if (raw == null) return;
    final couple = CoupleSpace.fromMap(Map<String, dynamic>.from(raw as Map));
    final updated = couple.copyWith(
      relationshipStartDate: relationshipStartDateIso,
      savingsGoalTitle: savingsGoalTitle,
      savingsGoalTargetIdr: savingsGoalTargetIdr,
      updatedAt: now,
    );
    couples[coupleId] = updated.toMap();
    await _writeLocalMap(_kLocalCouplesMap, couples);
    _localCoupleController.add(updated);
  }

  /// Memutuskan hubungan ruang pasangan (`disconnect`) secara langsung & mencabut izin akses lokasi (AUTH-08).
  Future<void> disconnectCoupleSpace({
    required UserProfile currentUser,
    required String coupleId,
  }) async {
    final now = DateTime.now();
    if (isFirebaseAvailable) {
      final batch = _firestore.batch();
      batch.update(_firestore.collection('couples').doc(coupleId), {
        'status': 'disconnected',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.update(_firestore.collection('users').doc(currentUser.uid), {
        'activeCoupleId': null,
        'partnerUid': null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(
        _firestore
            .collection('users')
            .doc(currentUser.uid)
            .collection('location')
            .doc('settings'),
        {
          'uid': currentUser.uid,
          'coupleId': null,
          'sharingEnabled': false,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();
      await _revokeLocalPendingInvitesForCouple(coupleId);
      return;
    }

    await _revokeLocalPendingInvitesForCouple(coupleId);

    final couples = _readLocalMap(_kLocalCouplesMap);
    final rawCouple = couples[coupleId];
    if (rawCouple != null) {
      final couple = CoupleSpace.fromMap(
        Map<String, dynamic>.from(rawCouple as Map),
      );
      couples[coupleId] = couple
          .copyWith(status: 'disconnected', updatedAt: now)
          .toMap();
      await _writeLocalMap(_kLocalCouplesMap, couples);
    }

    final users = _readLocalMap(_kLocalUsersMap);
    final uMap = Map<String, dynamic>.from(users[currentUser.uid] as Map);
    final updatedUser = UserProfile.fromMap(uMap).copyWith(
      clearActiveCouple: true,
      clearPartnerUid: true,
      updatedAt: now,
    );
    uMap.addAll(updatedUser.toMap());
    users[currentUser.uid] = uMap;
    await _writeLocalMap(_kLocalUsersMap, users);

    _localAuthController.add(updatedUser);
    _localCoupleController.add(null);
  }

  // Helper kriptografis untuk membuat 6 karakter kode undangan (tanpa karakter ambigu 0/O/1/I)
  // agar cocok 1:1 dengan 6 kotak digit pada layar pairing.
  String _generateSecureInviteCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(
      6,
      (_) => alphabet[rand.nextInt(alphabet.length)],
    ).join();
  }

  String _hashPassword(String password) {
    return CoupleInvitation.hashInviteCode('us_pwd_salt_$password');
  }

  void _notifyLocalCouple(String? coupleId) {
    if (coupleId == null) {
      _localCoupleController.add(null);
      return;
    }
    _localCoupleController.add(getCoupleSpaceSync(coupleId));
  }

  Map<String, dynamic> _readLocalMap(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeLocalMap(String key, Map<String, dynamic> value) async {
    await _prefs.setString(key, jsonEncode(value));
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Diinisialisasi di main.dart');
});

final authAndCoupleRepositoryProvider = Provider<AuthAndCoupleRepository>((
  ref,
) {
  final config = ref.watch(appBackendConfigProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  return AuthAndCoupleRepository(
    isFirebaseAvailable: config.isFirebaseAvailable,
    prefs: prefs,
  );
});

final currentUserStreamProvider = StreamProvider<UserProfile?>((ref) {
  final repo = ref.watch(authAndCoupleRepositoryProvider);
  return repo.watchCurrentUser();
});

final activeCoupleStreamProvider = StreamProvider<CoupleSpace?>((ref) {
  final userAsync = ref.watch(currentUserStreamProvider);
  final user = userAsync.value;
  final repo = ref.watch(authAndCoupleRepositoryProvider);
  return repo.watchCoupleSpace(user?.activeCoupleId).map((couple) {
    if (couple != null && couple.status == 'disconnected' && user != null) {
      repo.checkAndHealCoupleMembership(user);
    }
    return couple;
  });
});

final restorableCoupleSpacesProvider =
    FutureProvider.autoDispose<List<CoupleSpace>>((ref) async {
  final user = ref.watch(currentUserStreamProvider).value;
  if (user == null) return const [];
  // Ikut refresh ketika activeCoupleId atau isi data ruang aktif berubah
  ref.watch(
    currentUserStreamProvider.select((a) => a.value?.activeCoupleId),
  );
  final activeCouple = ref.watch(
    activeCoupleStreamProvider.select((a) => a.value),
  );
  final repo = ref.watch(authAndCoupleRepositoryProvider);
  return repo.findRestorableCoupleSpaces(
    user,
    currentActiveCouple: activeCouple,
  );
});
