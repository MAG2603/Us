import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_backend_config.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../domain/savings_transaction_model.dart';

/// Repository untuk mengelola Buku Besar Tabungan Bersama (`couples/{coupleId}/transactions/{transactionId}`).
/// Mematuhi sepenuhnya aturan keamanan `security.md` Section 7 & 16.5 serta `firestore.rules`:
/// - Satu saldo gabungan untuk pasangan (`savingsBalanceIdr`).
/// - Setiap transaksi bersifat *append-only* (tidak dapat diedit atau dihapus).
/// - Menggunakan `idempotencyKey` sebagai `transactionId` untuk mencegah duplikasi pengiriman.
/// - Menjalankan transaksi atomik yang memperbarui `couples/{coupleId}` dan membuat `transactions/{txId}`
///   secara bersamaan, divalidasi oleh `getAfter()` di Firestore Security Rules.
class SavingsRepository {
  final bool isFirebaseAvailable;
  final SharedPreferences _prefs;
  final AuthAndCoupleRepository _authCoupleRepo;

  final StreamController<List<SavingsTransaction>> _localTxController =
      StreamController<List<SavingsTransaction>>.broadcast();

  static const _kLocalTxPrefix = 'us_local_tx_';

  SavingsRepository({
    required this.isFirebaseAvailable,
    required SharedPreferences prefs,
    required AuthAndCoupleRepository authCoupleRepo,
  }) : _prefs = prefs,
       _authCoupleRepo = authCoupleRepo;

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Memantau riwayat transaksi secara kronologis (terbaru di atas).
  Stream<List<SavingsTransaction>> watchTransactions(String? coupleId) {
    if (coupleId == null || coupleId.isEmpty) {
      return Stream.value(const []);
    }

    if (isFirebaseAvailable) {
      return _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('transactions')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((snap) {
            return snap.docs
                .map((d) => SavingsTransaction.fromMap(d.data()))
                .toList();
          });
    }

    Future.microtask(() {
      _localTxController.add(_readLocalTransactions(coupleId));
    });
    return _localTxController.stream;
  }

  /// Mencatat transaksi baru (Deposit, Withdrawal, atau Koreksi Reversal/Adjustment) secara atomik.
  /// Mendukung `customDate` untuk pencatatan historis (backdating) dari pembukuan terdahulu (misal Excel).
  Future<SavingsTransaction> recordTransaction({
    required String coupleId,
    required UserProfile actor,
    required SavingsTransactionType type,
    required int amountIdr,
    required String note,
    required String idempotencyKey,
    String? reversesTransactionId,
    DateTime? customDate,
  }) async {
    final cleanKey = idempotencyKey.trim();
    if (cleanKey.isEmpty) {
      throw ArgumentError('Idempotency key wajib disertakan.');
    }
    if (amountIdr <= 0) {
      throw ArgumentError('Nominal transaksi harus lebih besar dari Rp 0.');
    }
    final cleanNote = note.trim();
    if (cleanNote.length > 200) {
      throw ArgumentError('Catatan maksimal 200 karakter.');
    }
    if ((type == SavingsTransactionType.reversal ||
            type == SavingsTransactionType.adjustment) &&
        (reversesTransactionId == null || reversesTransactionId.isEmpty)) {
      throw ArgumentError(
        'Transaksi koreksi wajib merujuk pada ID transaksi asli.',
      );
    }

    final now = DateTime.now();
    final txDate = customDate ?? now;

    if (isFirebaseAvailable) {
      return _firestore.runTransaction((tx) async {
        final coupleRef = _firestore.collection('couples').doc(coupleId);
        final txRef = coupleRef.collection('transactions').doc(cleanKey);

        final existingTxSnap = await tx.get(txRef);
        if (existingTxSnap.exists && existingTxSnap.data() != null) {
          // Idempotent: jika request dengan idempotencyKey yang sama sudah berhasil, kembalikan hasilnya tanpa menduplikasi.
          return SavingsTransaction.fromMap(existingTxSnap.data()!);
        }

        final coupleSnap = await tx.get(coupleRef);
        if (!coupleSnap.exists || coupleSnap.data() == null) {
          throw StateError('Data ruang pasangan tidak ditemukan.');
        }

        final couple = CoupleSpace.fromMap(coupleSnap.data()!);
        if (!couple.memberUids.contains(actor.uid)) {
          throw StateError('Anda bukan anggota aktif dari ruang pasangan ini.');
        }

        final currentBalance = couple.savingsBalanceIdr;
        final nextBalance = SavingsTransaction.computeNextBalance(
          currentBalanceIdr: currentBalance,
          type: type,
          amountIdr: amountIdr,
        );

        final txEntity = SavingsTransaction(
          transactionId: cleanKey,
          idempotencyKey: cleanKey,
          type: type,
          amountIdr: amountIdr,
          balanceBeforeIdr: currentBalance,
          balanceAfterIdr: nextBalance,
          actorUid: actor.uid,
          actorNameSnapshot: actor.displayName,
          note: cleanNote,
          status: 'posted',
          reversesTransactionId: reversesTransactionId,
          createdAt: txDate,
        );

        tx.set(txRef, {
          'transactionId': txEntity.transactionId,
          'idempotencyKey': txEntity.idempotencyKey,
          'type': txEntity.type.value,
          'amountIdr': txEntity.amountIdr,
          'balanceBeforeIdr': txEntity.balanceBeforeIdr,
          'balanceAfterIdr': txEntity.balanceAfterIdr,
          'actorUid': txEntity.actorUid,
          'actorNameSnapshot': txEntity.actorNameSnapshot,
          'note': txEntity.note,
          'status': 'posted',
          'reversesTransactionId': txEntity.reversesTransactionId,
          'createdAt': customDate != null
              ? Timestamp.fromDate(customDate)
              : FieldValue.serverTimestamp(),
        });

        tx.update(coupleRef, {
          'savingsBalanceIdr': nextBalance,
          'lastTransactionId': cleanKey,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        return txEntity;
      });
    }

    // Mode Lokal (dengan proteksi idempotency & perhitungan saldo atomik yang identik)
    final list = _readLocalTransactions(coupleId);
    for (final existing in list) {
      if (existing.idempotencyKey == cleanKey ||
          existing.transactionId == cleanKey) {
        return existing;
      }
    }

    final couple = _authCoupleRepo.getCoupleSpaceSync(coupleId);
    if (couple == null) {
      throw StateError('Ruang pasangan tidak ditemukan.');
    }
    if (!couple.memberUids.contains(actor.uid)) {
      throw StateError('Akses ditolak: Anda bukan anggota ruang pasangan ini.');
    }

    // Verifikasi saldo saat ini dari ledger yang sudah terposting
    final currentBalance = couple.savingsBalanceIdr;
    final nextBalance = SavingsTransaction.computeNextBalance(
      currentBalanceIdr: currentBalance,
      type: type,
      amountIdr: amountIdr,
    );

    final newTx = SavingsTransaction(
      transactionId: cleanKey,
      idempotencyKey: cleanKey,
      type: type,
      amountIdr: amountIdr,
      balanceBeforeIdr: currentBalance,
      balanceAfterIdr: nextBalance,
      actorUid: actor.uid,
      actorNameSnapshot: actor.displayName,
      note: cleanNote,
      status: 'posted',
      reversesTransactionId: reversesTransactionId,
      createdAt: txDate,
    );

    final nextList = [newTx, ...list];
    nextList.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _writeLocalTransactions(coupleId, nextList);

    // Update saldo pada couple space lokal
    final rawCouples = _prefs.getString('us_local_couples_map');
    if (rawCouples != null) {
      final map = Map<String, dynamic>.from(jsonDecode(rawCouples) as Map);
      final updatedCouple = couple.copyWith(
        savingsBalanceIdr: nextBalance,
        lastTransactionId: cleanKey,
        updatedAt: now,
      );
      map[coupleId] = updatedCouple.toMap();
      await _prefs.setString('us_local_couples_map', jsonEncode(map));
      // Trigger pembaruan stream couple
      await _authCoupleRepo.updateCoupleMetadata(coupleId: coupleId);
    }

    _localTxController.add(nextList);
    return newTx;
  }

  /// Memperbarui transaksi yang sudah ada (Edit Transaksi) dan menyesuaikan saldo tabungan bersama secara atomik.
  Future<void> updateTransaction({
    required String coupleId,
    required SavingsTransaction oldTx,
    required int newAmountIdr,
    required String newNote,
    required SavingsTransactionType newType,
    DateTime? newDate,
  }) async {
    if (newAmountIdr <= 0) {
      throw ArgumentError('Nominal transaksi harus lebih besar dari Rp 0.');
    }
    final cleanNote = newNote.trim();
    if (cleanNote.length > 200) {
      throw ArgumentError('Catatan maksimal 200 karakter.');
    }

    final oldImpact = oldTx.type.increasesBalance ? oldTx.amountIdr : -oldTx.amountIdr;
    final newImpact = newType.increasesBalance ? newAmountIdr : -newAmountIdr;
    final balanceDelta = newImpact - oldImpact;
    final targetDate = newDate ?? oldTx.createdAt;

    if (isFirebaseAvailable) {
      await _firestore.runTransaction((tx) async {
        final coupleRef = _firestore.collection('couples').doc(coupleId);
        final txRef = coupleRef.collection('transactions').doc(oldTx.transactionId);

        final coupleSnap = await tx.get(coupleRef);
        if (!coupleSnap.exists || coupleSnap.data() == null) {
          throw StateError('Data ruang pasangan tidak ditemukan.');
        }

        final couple = CoupleSpace.fromMap(coupleSnap.data()!);
        final newBalance = couple.savingsBalanceIdr + balanceDelta;
        if (newBalance < 0) {
          throw StateError('Saldo tabungan tidak boleh menjadi minus (Rp $newBalance).');
        }

        tx.update(txRef, {
          'amountIdr': newAmountIdr,
          'note': cleanNote,
          'type': newType.value,
          'status': 'posted',
          'balanceAfterIdr': oldTx.balanceBeforeIdr + newImpact,
          'createdAt': Timestamp.fromDate(targetDate),
        });

        tx.update(coupleRef, {
          'savingsBalanceIdr': newBalance,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
      return;
    }

    // Mode Lokal
    final couple = _authCoupleRepo.getCoupleSpaceSync(coupleId);
    if (couple == null) throw StateError('Ruang pasangan tidak ditemukan.');
    final newBalance = couple.savingsBalanceIdr + balanceDelta;
    if (newBalance < 0) {
      throw StateError('Saldo tabungan tidak boleh menjadi minus.');
    }

    final list = _readLocalTransactions(coupleId);
    final idx = list.indexWhere((t) => t.transactionId == oldTx.transactionId);
    if (idx != -1) {
      list[idx] = list[idx].copyWith(
        amountIdr: newAmountIdr,
        note: cleanNote,
        type: newType,
        createdAt: targetDate,
      );
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _writeLocalTransactions(coupleId, list);
      _localTxController.add(list);
    }

    final rawCouples = _prefs.getString('us_local_couples_map');
    if (rawCouples != null) {
      final map = Map<String, dynamic>.from(jsonDecode(rawCouples) as Map);
      final updatedCouple = couple.copyWith(
        savingsBalanceIdr: newBalance,
        updatedAt: DateTime.now(),
      );
      map[coupleId] = updatedCouple.toMap();
      await _prefs.setString('us_local_couples_map', jsonEncode(map));
      await _authCoupleRepo.updateCoupleMetadata(coupleId: coupleId);
    }
  }

  /// Menghapus transaksi dan mengembalikan perubahan saldo secara atomik.
  Future<void> deleteTransaction({
    required String coupleId,
    required SavingsTransaction tx,
  }) async {
    final balanceDelta = tx.type.increasesBalance ? -tx.amountIdr : tx.amountIdr;

    if (isFirebaseAvailable) {
      await _firestore.runTransaction((transaction) async {
        final coupleRef = _firestore.collection('couples').doc(coupleId);
        final txRef = coupleRef.collection('transactions').doc(tx.transactionId);

        final coupleSnap = await transaction.get(coupleRef);
        if (!coupleSnap.exists || coupleSnap.data() == null) {
          throw StateError('Data ruang pasangan tidak ditemukan.');
        }

        final couple = CoupleSpace.fromMap(coupleSnap.data()!);
        final newBalance = couple.savingsBalanceIdr + balanceDelta;
        if (newBalance < 0) {
          throw StateError('Saldo tabungan tidak boleh menjadi minus jika transaksi ini dihapus.');
        }

        transaction.delete(txRef);
        transaction.update(coupleRef, {
          'savingsBalanceIdr': newBalance,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
      return;
    }

    // Mode Lokal
    final couple = _authCoupleRepo.getCoupleSpaceSync(coupleId);
    if (couple == null) throw StateError('Ruang pasangan tidak ditemukan.');
    final newBalance = couple.savingsBalanceIdr + balanceDelta;
    if (newBalance < 0) {
      throw StateError('Saldo tabungan tidak boleh menjadi minus.');
    }

    final list = _readLocalTransactions(coupleId);
    list.removeWhere((t) => t.transactionId == tx.transactionId);
    await _writeLocalTransactions(coupleId, list);
    _localTxController.add(list);

    final rawCouples = _prefs.getString('us_local_couples_map');
    if (rawCouples != null) {
      final map = Map<String, dynamic>.from(jsonDecode(rawCouples) as Map);
      final updatedCouple = couple.copyWith(
        savingsBalanceIdr: newBalance,
        updatedAt: DateTime.now(),
      );
      map[coupleId] = updatedCouple.toMap();
      await _prefs.setString('us_local_couples_map', jsonEncode(map));
      await _authCoupleRepo.updateCoupleMetadata(coupleId: coupleId);
    }
  }

  /// Menghitung ringkasan kontribusi per anggota sebagai laporan informatif (SAV-09).
  List<MemberContributionSummary> calculateMemberContributions({
    required CoupleSpace couple,
    required List<SavingsTransaction> transactions,
  }) {
    final Map<String, int> deposits = {};
    final Map<String, int> withdrawals = {};

    for (final uid in couple.memberUids) {
      deposits[uid] = 0;
      withdrawals[uid] = 0;
    }

    for (final tx in transactions) {
      if (tx.type.increasesBalance) {
        deposits[tx.actorUid] = (deposits[tx.actorUid] ?? 0) + tx.amountIdr;
      } else {
        withdrawals[tx.actorUid] =
            (withdrawals[tx.actorUid] ?? 0) + tx.amountIdr;
      }
    }

    return couple.memberUids.map((uid) {
      return MemberContributionSummary(
        uid: uid,
        displayName: couple.memberNames[uid] ?? 'Anggota',
        totalDepositIdr: deposits[uid] ?? 0,
        totalWithdrawalIdr: withdrawals[uid] ?? 0,
      );
    }).toList();
  }

  List<SavingsTransaction> _readLocalTransactions(String coupleId) {
    final raw = _prefs.getString('$_kLocalTxPrefix$coupleId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final items = decoded
          .map(
            (e) =>
                SavingsTransaction.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return items;
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeLocalTransactions(
    String coupleId,
    List<SavingsTransaction> items,
  ) async {
    final encoded = jsonEncode(items.map((e) => e.toMap()).toList());
    await _prefs.setString('$_kLocalTxPrefix$coupleId', encoded);
  }
}

final savingsRepositoryProvider = Provider<SavingsRepository>((ref) {
  final config = ref.watch(appBackendConfigProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  final authRepo = ref.watch(authAndCoupleRepositoryProvider);
  return SavingsRepository(
    isFirebaseAvailable: config.isFirebaseAvailable,
    prefs: prefs,
    authCoupleRepo: authRepo,
  );
});

final savingsTransactionsStreamProvider =
    StreamProvider<List<SavingsTransaction>>((ref) {
      final coupleAsync = ref.watch(activeCoupleStreamProvider);
      final coupleId = coupleAsync.value?.coupleId;
      final repo = ref.watch(savingsRepositoryProvider);
      return repo.watchTransactions(coupleId);
    });
