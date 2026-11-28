/// Jenis transaksi pada buku besar tabungan bersama (`couples/{coupleId}/transactions/{transactionId}`).
enum SavingsTransactionType {
  deposit('deposit', 'Pemasukan', true),
  withdrawal('withdrawal', 'Pengeluaran', false),
  reversal('reversal', 'Koreksi Pengurang', false),
  adjustment('adjustment', 'Koreksi Penambah', true);

  final String value;
  final String label;
  final bool increasesBalance;

  const SavingsTransactionType(
    this.value,
    this.label,
    this.increasesBalance,
  );

  static SavingsTransactionType fromString(String raw) {
    return SavingsTransactionType.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => SavingsTransactionType.deposit,
    );
  }
}

/// Entitas transaksi tabungan bersama yang bersifat *append-only* (tidak dapat diubah/dihapus).
/// Sesuai PRD Section 5.4 & 16.5 dan Security Section 7.1:
/// - Nominal disimpan sebagai integer Rupiah (`amountIdr > 0`).
/// - Menyimpan `idempotencyKey` yang sama dengan `transactionId` untuk mencegah duplikasi.
/// - Menyimpan `balanceBeforeIdr` dan `balanceAfterIdr` untuk audit matematis atomik.
class SavingsTransaction {
  final String transactionId;
  final String idempotencyKey;
  final SavingsTransactionType type;
  final int amountIdr;
  final int balanceBeforeIdr;
  final int balanceAfterIdr;
  final String actorUid;
  final String actorNameSnapshot;
  final String note;
  final String status; // 'posted'
  final String? reversesTransactionId;
  final DateTime createdAt;

  const SavingsTransaction({
    required this.transactionId,
    required this.idempotencyKey,
    required this.type,
    required this.amountIdr,
    required this.balanceBeforeIdr,
    required this.balanceAfterIdr,
    required this.actorUid,
    required this.actorNameSnapshot,
    required this.note,
    this.status = 'posted',
    this.reversesTransactionId,
    required this.createdAt,
  });

  SavingsTransaction copyWith({
    String? transactionId,
    String? idempotencyKey,
    SavingsTransactionType? type,
    int? amountIdr,
    int? balanceBeforeIdr,
    int? balanceAfterIdr,
    String? actorUid,
    String? actorNameSnapshot,
    String? note,
    String? status,
    String? reversesTransactionId,
    DateTime? createdAt,
  }) {
    return SavingsTransaction(
      transactionId: transactionId ?? this.transactionId,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      type: type ?? this.type,
      amountIdr: amountIdr ?? this.amountIdr,
      balanceBeforeIdr: balanceBeforeIdr ?? this.balanceBeforeIdr,
      balanceAfterIdr: balanceAfterIdr ?? this.balanceAfterIdr,
      actorUid: actorUid ?? this.actorUid,
      actorNameSnapshot: actorNameSnapshot ?? this.actorNameSnapshot,
      note: note ?? this.note,
      status: status ?? this.status,
      reversesTransactionId:
          reversesTransactionId ?? this.reversesTransactionId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  int get signedDeltaIdr => type.increasesBalance ? amountIdr : -amountIdr;

  /// Validasi aturan bisnis buku besar sebelum dan sesudah penulisan.
  static int computeNextBalance({
    required int currentBalanceIdr,
    required SavingsTransactionType type,
    required int amountIdr,
  }) {
    if (amountIdr <= 0) {
      throw ArgumentError('Nominal transaksi harus lebih besar dari Rp 0.');
    }
    final next = type.increasesBalance
        ? currentBalanceIdr + amountIdr
        : currentBalanceIdr - amountIdr;
    if (next < 0) {
      throw StateError(
        'Saldo tabungan bersama tidak mencukupi untuk penarikan ini.',
      );
    }
    return next;
  }

  Map<String, dynamic> toMap() {
    return {
      'transactionId': transactionId,
      'idempotencyKey': idempotencyKey,
      'type': type.value,
      'amountIdr': amountIdr,
      'balanceBeforeIdr': balanceBeforeIdr,
      'balanceAfterIdr': balanceAfterIdr,
      'actorUid': actorUid,
      'actorNameSnapshot': actorNameSnapshot,
      'note': note,
      'status': status,
      'reversesTransactionId': reversesTransactionId,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory SavingsTransaction.fromMap(Map<String, dynamic> map) {
    return SavingsTransaction(
      transactionId: map['transactionId'] as String,
      idempotencyKey:
          map['idempotencyKey'] as String? ?? map['transactionId'] as String,
      type: SavingsTransactionType.fromString(
        map['type'] as String? ?? 'deposit',
      ),
      amountIdr: (map['amountIdr'] as num).toInt(),
      balanceBeforeIdr: (map['balanceBeforeIdr'] as num?)?.toInt() ?? 0,
      balanceAfterIdr: (map['balanceAfterIdr'] as num?)?.toInt() ?? 0,
      actorUid: map['actorUid'] as String? ?? '',
      actorNameSnapshot: map['actorNameSnapshot'] as String? ?? 'Anggota',
      note: map['note'] as String? ?? '',
      status: map['status'] as String? ?? 'posted',
      reversesTransactionId: map['reversesTransactionId'] as String?,
      createdAt: _parseDate(map['createdAt']),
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

/// Ringkasan kontribusi per anggota sebagai laporan informatif (bukan saldo terpisah).
class MemberContributionSummary {
  final String uid;
  final String displayName;
  final int totalDepositIdr;
  final int totalWithdrawalIdr;

  const MemberContributionSummary({
    required this.uid,
    required this.displayName,
    required this.totalDepositIdr,
    required this.totalWithdrawalIdr,
  });

  int get netContributionIdr => totalDepositIdr - totalWithdrawalIdr;
}
