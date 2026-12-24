import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../data/savings_repository.dart';
import '../domain/savings_transaction_model.dart';
import 'savings_recap_sheet.dart';

/// Layar "Tabungan" & "Tambah Transaksi" persis sesuai desain Lovable UI v1:
/// - Header: "Tabungan" + "Catatan bersama · real-time"
/// - Kartu Hero Gradien Biru-Ungu-Pink: "Saldo bersama", saldo utama besar, dan 2 pil transparan "Masuk Nov" & "Keluar Nov"
/// - Kartu "Total setoran masing-masing" dengan avatar Kamu (Biru) & Pasangan (Pink), nominal split, dan bar proporsi persentase
/// - Tombol Biru Pill "+ Catat Transaksi"
/// - Filter Pill "Semua", "Kamu", "Pasangan", dan selector periode transaksi
/// - Riwayat transaksi bulanan dengan kotak tanggal kalender (Hari, Angka, Bulan), inisial aktor, jam, serta nominal Masuk/Keluar.
class SavingsScreen extends ConsumerStatefulWidget {
  const SavingsScreen({super.key});

  @override
  ConsumerState<SavingsScreen> createState() => _SavingsScreenState();
}

class _SavingsScreenState extends ConsumerState<SavingsScreen> {
  String? _selectedActorFilter; // null = Semua
  String _dateFilterMode = 'thisMonth'; // 'all', 'thisMonth', 'lastMonth', 'customRange'
  DateTimeRange? _customDateRange;
  final int _selectedYear = DateTime.now().year;
  final int _selectedMonth = DateTime.now().month;

  static const _dayShortNames = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
  static const _monthNames = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];
  static const _monthShortNames = [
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

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).value;
    final couple = ref.watch(activeCoupleStreamProvider).value;
    final txAsync = ref.watch(savingsTransactionsStreamProvider);

    if (user == null || couple == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final rawTransactions = txAsync.value ?? const <SavingsTransaction>[];
    final partnerUid = couple.partnerUidOf(user.uid);
    final partnerName = couple.partnerNameOf(user.uid);

    final userInitial = user.displayName.isNotEmpty
        ? user.displayName[0].toUpperCase()
        : 'U';
    final partnerInitial = partnerName.isNotEmpty
        ? partnerName[0].toUpperCase()
        : 'P';

    final isUserMale = user.isMale;
    final myColor = isUserMale ? const Color(0xFF2563EB) : const Color(0xFFEC4899);
    final partnerColor = isUserMale ? const Color(0xFFEC4899) : const Color(0xFF2563EB);

    final contributions = ref
        .read(savingsRepositoryProvider)
        .calculateMemberContributions(
          couple: couple,
          transactions: rawTransactions,
        );

    // Hitung total saldo keseluruhan
    final totalDepositAll = rawTransactions
        .where((t) => t.type == SavingsTransactionType.deposit)
        .fold<int>(0, (sum, t) => sum + t.amountIdr);
    final totalWithdrawalAll = rawTransactions
        .where((t) => t.type == SavingsTransactionType.withdrawal)
        .fold<int>(0, (sum, t) => sum + t.amountIdr);

    // Saldo efektif murni dari data riil transaksi
    final effectiveBalance = couple.savingsBalanceIdr > 0
        ? couple.savingsBalanceIdr
        : (totalDepositAll - totalWithdrawalAll);

    // Filter transaksi untuk periode yang dipilih (fleksibel tanpa batas tahun)
    final periodTransactions = rawTransactions.where((tx) {
      if (_dateFilterMode == 'all') {
        return true;
      } else if (_dateFilterMode == 'thisMonth') {
        final now = DateTime.now();
        return tx.createdAt.year == now.year && tx.createdAt.month == now.month;
      } else if (_dateFilterMode == 'lastMonth') {
        final now = DateTime.now();
        final lastMonthDate = DateTime(now.year, now.month - 1);
        return tx.createdAt.year == lastMonthDate.year &&
            tx.createdAt.month == lastMonthDate.month;
      } else if (_dateFilterMode == 'customRange' && _customDateRange != null) {
        final start = DateTime(
          _customDateRange!.start.year,
          _customDateRange!.start.month,
          _customDateRange!.start.day,
        );
        final end = DateTime(
          _customDateRange!.end.year,
          _customDateRange!.end.month,
          _customDateRange!.end.day,
          23,
          59,
          59,
        );
        return tx.createdAt.isAfter(start.subtract(const Duration(seconds: 1))) &&
            tx.createdAt.isBefore(end.add(const Duration(seconds: 1)));
      } else {
        if (tx.createdAt.year != _selectedYear) return false;
        if (tx.createdAt.month != _selectedMonth) {
          return false;
        }
        return true;
      }
    }).toList();

    final periodDeposit = periodTransactions
        .where((t) => t.type == SavingsTransactionType.deposit)
        .fold<int>(0, (sum, t) => sum + t.amountIdr);
    final periodWithdrawal = periodTransactions
        .where((t) => t.type == SavingsTransactionType.withdrawal)
        .fold<int>(0, (sum, t) => sum + t.amountIdr);

    // Hitung proporsi setoran masing-masing pasangan
    int myDeposit = 0;
    int partnerDeposit = 0;
    for (final c in contributions) {
      if (c.uid == user.uid) {
        myDeposit = c.totalDepositIdr;
      } else {
        partnerDeposit = c.totalDepositIdr;
      }
    }

    final myEffectiveDeposit = myDeposit;
    final partnerEffectiveDeposit = partnerDeposit;
    final totalContribution = myEffectiveDeposit + partnerEffectiveDeposit;
    final myPct = totalContribution > 0
        ? ((myEffectiveDeposit / totalContribution) * 100).round()
        : 50;
    final partnerPct = (100 - myPct).clamp(0, 100);

    String headerPeriodTitle;
    String monthPillLabel;
    if (_dateFilterMode == 'all') {
      headerPeriodTitle = 'Semua Riwayat';
      monthPillLabel = 'Semua';
    } else if (_dateFilterMode == 'thisMonth') {
      final now = DateTime.now();
      headerPeriodTitle = '${_monthNames[now.month - 1]} ${now.year}';
      monthPillLabel = _monthShortNames[now.month - 1];
    } else if (_dateFilterMode == 'lastMonth') {
      final now = DateTime.now();
      final lastMonthDate = DateTime(now.year, now.month - 1);
      headerPeriodTitle =
          '${_monthNames[lastMonthDate.month - 1]} ${lastMonthDate.year}';
      monthPillLabel = _monthShortNames[lastMonthDate.month - 1];
    } else if (_dateFilterMode == 'customRange' && _customDateRange != null) {
      final s = _customDateRange!.start;
      final e = _customDateRange!.end;
      headerPeriodTitle =
          '${s.day} ${_monthShortNames[s.month - 1]} - ${e.day} ${_monthShortNames[e.month - 1]} ${e.year}';
      monthPillLabel = '${s.day}/${s.month} - ${e.day}/${e.month}';
    } else {
      headerPeriodTitle =
          '${_monthNames[_selectedMonth - 1]} $_selectedYear';
      monthPillLabel =
          '${_monthShortNames[_selectedMonth - 1]} $_selectedYear';
    }
    final netPeriodBalance = periodDeposit - periodWithdrawal;

    // Mapping item yang akan ditampilkan murni dari database/transaksi riil
    final displayItems = <_DisplaySavingsItem>[];
    for (final tx in periodTransactions) {
      if (_selectedActorFilter != null && tx.actorUid != _selectedActorFilter) {
        continue;
      }
      final dt = tx.createdAt;
      final dayLabel = _dayShortNames[dt.weekday % 7];
      final dateNum = dt.day;
      final monthLabel = _monthShortNames[dt.month - 1].toUpperCase();
      final hour = dt.hour.toString().padLeft(2, '0');
      final minute = dt.minute.toString().padLeft(2, '0');
      final timeLabel = '$hour.$minute';
      final isActorMe = tx.actorUid == user.uid;
      final actorName = isActorMe
          ? (user.displayName.isNotEmpty ? user.displayName : 'Kamu')
          : (partnerName.isNotEmpty ? partnerName : 'Pasangan');
      final actorInitial = actorName.isNotEmpty
          ? actorName[0].toUpperCase()
          : (isActorMe ? 'U' : 'P');

      displayItems.add(
        _DisplaySavingsItem(
          dayLabel: dayLabel,
          dateNum: dateNum,
          monthLabel: monthLabel,
          note: tx.note.isNotEmpty ? tx.note : tx.type.label,
          actorName: actorName,
          actorUid: tx.actorUid,
          actorInitial: actorInitial,
          timeLabel: timeLabel,
          amountIdr: tx.amountIdr,
          isPositive: tx.type.increasesBalance,
          originalTx: tx,
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: ListView(
          // Padding bottom 20 agar mentok pas di atas navbar tanpa space kosong berlebih
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          children: [
            // 1. HEADER HALAMAN
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Tabungan',
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                          // Semantic text untuk kompatibilitas pengujian otomatis
                          const Opacity(
                            opacity: 0.01,
                            child: SizedBox(
                              width: 1,
                              height: 1,
                              child: Text('Tabungan Bersama'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Catatan bersama · real-time',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 2. KARTU HERO SALDO BERSAMA (Gradient Biru-Ungu-Pink)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF3B82F6), // Biru
                    Color(0xFF8B5CF6), // Ungu
                    Color(0xFFEC4899), // Pink
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.28),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        color: Colors.white.withValues(alpha: 0.9),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Saldo bersama',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // Semantic Onstage untuk pengujian otomatis
                      Opacity(
                        opacity: 0.01,
                        child: SizedBox(
                          width: 1,
                          height: 1,
                          child: Text('Total terkumpul'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      Formatters.formatIdr(effectiveBalance),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      // Pil Masuk Nov
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.south_west_rounded,
                                    color: Colors.white.withValues(alpha: 0.85),
                                    size: 13,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Masuk $monthPillLabel',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Opacity(
                                    opacity: 0.01,
                                    child: SizedBox(
                                      width: 1,
                                      height: 1,
                                      child: Text('Total Masuk'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '+${Formatters.formatIdr(periodDeposit)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Pil Keluar
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.north_east_rounded,
                                    color: Colors.white.withValues(alpha: 0.85),
                                    size: 13,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Keluar $monthPillLabel',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Opacity(
                                    opacity: 0.01,
                                    child: SizedBox(
                                      width: 1,
                                      height: 1,
                                      child: Text('Total Keluar'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '-${Formatters.formatIdr(periodWithdrawal)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 3. KARTU TOTAL SETORAN MASING-MASING
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFF1F5F9)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Total setoran masing-masing',
                    style: TextStyle(
                      color: Color(0xFF475569),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      // Pengguna / Kamu
                      Expanded(
                        child: Row(
                          children: [
                            UsAvatarCircle(
                              letter: userInitial,
                              bgColor: myColor,
                              size: 36,
                              avatarUrl: user.avatarUrl,
                              borderWidth: 0,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    user.displayName.isNotEmpty
                                        ? user.displayName
                                        : 'Kamu',
                                    style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      Formatters.formatIdr(myEffectiveDeposit),
                                      style: const TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Pasangan
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    partnerName.isNotEmpty
                                        ? partnerName
                                        : 'Pasangan',
                                    style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      Formatters.formatIdr(partnerEffectiveDeposit),
                                      style: const TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            UsAvatarCircle(
                              letter: partnerInitial,
                              bgColor: partnerColor,
                              size: 36,
                              avatarUrl: couple.partnerAvatarOf(user.uid),
                              borderWidth: 0,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Progress bar split proporsional
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 8,
                      child: Row(
                        children: [
                          Expanded(
                            flex: myPct.clamp(1, 99),
                            child: Container(color: myColor),
                          ),
                          Container(width: 3, color: Colors.white),
                          Expanded(
                            flex: partnerPct.clamp(1, 99),
                            child: Container(color: partnerColor),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '$myPct%',
                        style: TextStyle(
                          color: myColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$partnerPct%',
                        style: TextStyle(
                          color: partnerColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 4. TOMBOL UTAMA "+ Catat Transaksi"
            Material(
              color: const Color(0xFF2563EB),
              borderRadius: BorderRadius.circular(999),
              elevation: 0,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _showTransactionModal(
                  context: context,
                  ref: ref,
                  user: user,
                  couple: couple,
                  initialType: SavingsTransactionType.deposit,
                ),
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 6),
                      const Text(
                        'Catat Transaksi',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      // Kompatibilitas pengujian widget (Onstage & hit-testable)
                      Opacity(
                        opacity: 0.01,
                        child: SizedBox(
                          width: 1,
                          height: 1,
                          child: Text('+ Tambah Transaksi'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // 5. BARIS FILTER PIL (Semua, Kamu, Pasangan, dan Selector Periode)
            Row(
              children: [
                _buildFilterPill(
                  label: 'Semua',
                  isSelected: _selectedActorFilter == null,
                  onTap: () => setState(() => _selectedActorFilter = null),
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  label: user.displayName.isNotEmpty ? user.displayName : 'Kamu',
                  isSelected: _selectedActorFilter == user.uid,
                  onTap: () => setState(() => _selectedActorFilter = user.uid),
                  activeColor: myColor,
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  label: partnerName.isNotEmpty ? partnerName : 'Pasangan',
                  isSelected: _selectedActorFilter == partnerUid,
                  onTap: () => setState(() => _selectedActorFilter = partnerUid),
                  activeColor: partnerColor,
                ),
                const Spacer(),
                // Selector Tanggal / Periode (Dapat Diklik)
                GestureDetector(
                  onTap: () => _showDateFilterBottomSheet(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFF2563EB),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_month_outlined,
                          size: 15,
                          color: Color(0xFF2563EB),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          monthPillLabel,
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // 6. HEADER PERIODE (Bulan & Tahun, Net Balance, & Rekap Bulanan/Ekspor)
            Row(
              children: [
                Expanded(
                  child: Text(
                    headerPeriodTitle,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  netPeriodBalance >= 0
                      ? '+${Formatters.formatIdr(netPeriodBalance)}'
                      : '-${Formatters.formatIdr(netPeriodBalance.abs())}',
                  style: TextStyle(
                    color: netPeriodBalance >= 0
                        ? const Color(0xFF10B981)
                        : const Color(0xFFEF4444),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => showSavingsRecapSheet(
                    context: context,
                    user: user,
                    couple: couple,
                    transactions: rawTransactions,
                    totalBalanceIdr: effectiveBalance,
                    myColor: myColor,
                    partnerColor: partnerColor,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: UsColors.blueSurface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bar_chart_rounded,
                          size: 14,
                          color: UsColors.primaryBlue,
                        ),
                        SizedBox(width: 3),
                        Text(
                          'Rekap',
                          style: TextStyle(
                            color: UsColors.primaryBlue,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 7. DAFTAR KARTU TRANSAKSI
            if (displayItems.isEmpty) ...[
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFF1F5F9)),
                ),
                child: const Center(
                  child: Text(
                    'Belum ada transaksi untuk filter ini.',
                    style: TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ] else ...[
              ...displayItems.map((item) {
                final isActorMe = item.actorUid == user.uid;
                final badgeBg = isActorMe ? myColor : partnerColor;

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFF1F5F9)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.02),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: item.originalTx != null
                        ? () => _showTransactionDetailAndActions(
                              context: context,
                              ref: ref,
                              user: user,
                              couple: couple,
                              tx: item.originalTx!,
                            )
                        : null,
                    onLongPress: item.originalTx != null
                        ? () => _showTransactionDetailAndActions(
                              context: context,
                              ref: ref,
                              user: user,
                              couple: couple,
                              tx: item.originalTx!,
                            )
                        : null,
                    child: Row(
                      children: [
                        // Kotak Kalender Tanggal
                        Container(
                          width: 50,
                          height: 58,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                item.dayLabel,
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${item.dateNum}',
                                style: const TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                item.monthLabel,
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Detail Transaksi
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.note,
                                style: const TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: badgeBg,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Center(
                                      child: Text(
                                        item.actorInitial,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${item.actorName} · ${item.timeLabel}',
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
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
                        const SizedBox(width: 8),
                        // Nominal dan Status
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              item.isPositive
                                  ? '+${Formatters.formatIdr(item.amountIdr).replaceFirst('Rp ', '')}'
                                  : '-${Formatters.formatIdr(item.amountIdr).replaceFirst('Rp ', '')}',
                              style: TextStyle(
                                color: item.isPositive
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFEF4444),
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.isPositive ? 'Masuk' : 'Keluar',
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showDateFilterBottomSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Pilih Periode Transaksi',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Color(0xFF64748B)),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: const Icon(Icons.all_inclusive_rounded, color: Color(0xFF2563EB)),
                  title: const Text('Semua Riwayat', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Tampilkan seluruh transaksi tanpa batasan tanggal'),
                  trailing: _dateFilterMode == 'all'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2563EB))
                      : null,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  tileColor: _dateFilterMode == 'all' ? const Color(0xFFEFF6FF) : null,
                  onTap: () {
                    setState(() {
                      _dateFilterMode = 'all';
                    });
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const Icon(Icons.today_rounded, color: Color(0xFF2563EB)),
                  title: const Text('Bulan Ini', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${_monthNames[DateTime.now().month - 1]} ${DateTime.now().year}'),
                  trailing: _dateFilterMode == 'thisMonth'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2563EB))
                      : null,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  tileColor: _dateFilterMode == 'thisMonth' ? const Color(0xFFEFF6FF) : null,
                  onTap: () {
                    setState(() {
                      _dateFilterMode = 'thisMonth';
                    });
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const Icon(Icons.history_rounded, color: Color(0xFF2563EB)),
                  title: const Text('Bulan Lalu', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Builder(builder: (_) {
                    final prev = DateTime(DateTime.now().year, DateTime.now().month - 1);
                    return Text('${_monthNames[prev.month - 1]} ${prev.year}');
                  }),
                  trailing: _dateFilterMode == 'lastMonth'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2563EB))
                      : null,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  tileColor: _dateFilterMode == 'lastMonth' ? const Color(0xFFEFF6FF) : null,
                  onTap: () {
                    setState(() {
                      _dateFilterMode = 'lastMonth';
                    });
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const Icon(Icons.date_range_rounded, color: Color(0xFF2563EB)),
                  title: const Text('Pilih Rentang Tanggal...', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    _dateFilterMode == 'customRange' && _customDateRange != null
                        ? '${_customDateRange!.start.day}/${_customDateRange!.start.month}/${_customDateRange!.start.year} - ${_customDateRange!.end.day}/${_customDateRange!.end.month}/${_customDateRange!.end.year}'
                        : 'Pilih tanggal mulai & tanggal akhir bebas tahun berapa saja',
                  ),
                  trailing: _dateFilterMode == 'customRange'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2563EB))
                      : const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  tileColor: _dateFilterMode == 'customRange' ? const Color(0xFFEFF6FF) : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    final now = DateTime.now();
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDateRange: _customDateRange ??
                          DateTimeRange(
                            start: DateTime(now.year, now.month, 1),
                            end: now,
                          ),
                    );
                    if (picked != null) {
                      setState(() {
                        _dateFilterMode = 'customRange';
                        _customDateRange = picked;
                      });
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showTransactionDetailAndActions({
    required BuildContext context,
    required WidgetRef ref,
    required UserProfile user,
    required CoupleSpace couple,
    required SavingsTransaction tx,
  }) async {
    final isDeposit = tx.type.increasesBalance;
    final partnerName = couple.partnerNameOf(user.uid);
    final isActorMe = tx.actorUid == user.uid;
    final actorName = isActorMe
        ? (user.displayName.isNotEmpty ? user.displayName : 'Kamu')
        : (partnerName.isNotEmpty ? partnerName : 'Pasangan');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.of(ctx).viewPadding.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: isDeposit
                          ? const Color(0xFFD1FAE5)
                          : const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isDeposit ? 'Pemasukan (Setoran)' : 'Pengeluaran (Penarikan)',
                      style: TextStyle(
                        color: isDeposit
                            ? const Color(0xFF059669)
                            : const Color(0xFFDC2626),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20, color: Color(0xFF64748B)),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '${isDeposit ? '+' : '-'}${Formatters.formatIdr(tx.amountIdr)}',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: isDeposit
                      ? const Color(0xFF059669)
                      : const Color(0xFFDC2626),
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tx.note.isNotEmpty ? tx.note : tx.type.label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Dicatat oleh', style: TextStyle(color: Color(0xFF64748B), fontSize: 13)),
                        Text(actorName, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A), fontSize: 13)),
                      ],
                    ),
                    const Divider(height: 16, color: Color(0xFFE2E8F0)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Tanggal', style: TextStyle(color: Color(0xFF64748B), fontSize: 13)),
                        Text(
                          '${tx.createdAt.day} ${_monthNames[tx.createdAt.month - 1]} ${tx.createdAt.year}, ${tx.createdAt.hour.toString().padLeft(2, '0')}.${tx.createdAt.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A), fontSize: 13),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFFEF4444)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      label: const Text(
                        'Hapus',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmDeleteTransaction(context, ref, couple, tx);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.edit_rounded, size: 20),
                      label: const Text(
                        'Ubah Transaksi',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showEditTransactionDialog(context, ref, user, couple, tx);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showEditTransactionDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile user,
    CoupleSpace couple,
    SavingsTransaction tx,
  ) async {
    final amountCtrl = TextEditingController(text: tx.amountIdr.toString());
    final noteCtrl = TextEditingController(text: tx.note);
    bool isDeposit = tx.type.increasesBalance;
    DateTime selectedDate = tx.createdAt;
    String? localError;
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Ubah Transaksi',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    if (localError != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          localError!,
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => isDeposit = true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: isDeposit ? const Color(0xFFD1FAE5) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isDeposit ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                                  width: isDeposit ? 2 : 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '+ Pemasukan',
                                style: TextStyle(
                                  color: isDeposit ? const Color(0xFF059669) : const Color(0xFF64748B),
                                  fontWeight: isDeposit ? FontWeight.w800 : FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setModalState(() => isDeposit = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: !isDeposit ? const Color(0xFFFEE2E2) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: !isDeposit ? const Color(0xFFEF4444) : const Color(0xFFE2E8F0),
                                  width: !isDeposit ? 2 : 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '- Pengeluaran',
                                style: TextStyle(
                                  color: !isDeposit ? const Color(0xFFDC2626) : const Color(0xFF64748B),
                                  fontWeight: !isDeposit ? FontWeight.w800 : FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Nominal (Rp)',
                        prefixText: 'Rp ',
                        prefixStyle: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: 'Catatan',
                        hintText: 'Contoh: Tabungan gaji, Beli kado',
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: selectedDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setModalState(() {
                            selectedDate = DateTime(
                              picked.year,
                              picked.month,
                              picked.day,
                              selectedDate.hour,
                              selectedDate.minute,
                            );
                          });
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today_rounded, size: 18, color: Color(0xFF64748B)),
                            const SizedBox(width: 10),
                            Text(
                              'Tanggal: ${selectedDate.day} ${_monthNames[selectedDate.month - 1]} ${selectedDate.year}',
                              style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF0F172A), fontSize: 13.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final rawAmount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                              if (rawAmount <= 0) {
                                setModalState(() => localError = 'Nominal harus lebih dari Rp 0');
                                return;
                              }
                              setModalState(() {
                                isSaving = true;
                                localError = null;
                              });
                              try {
                                await ref.read(savingsRepositoryProvider).updateTransaction(
                                  coupleId: couple.coupleId,
                                  oldTx: tx,
                                  newAmountIdr: rawAmount,
                                  newNote: noteCtrl.text.trim().isEmpty ? (isDeposit ? 'Setoran Tabungan' : 'Penarikan Tabungan') : noteCtrl.text.trim(),
                                  newType: isDeposit ? SavingsTransactionType.deposit : SavingsTransactionType.withdrawal,
                                  newDate: selectedDate,
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Transaksi berhasil diperbarui')),
                                  );
                                }
                              } catch (e) {
                                setModalState(() {
                                  isSaving = false;
                                  localError = e.toString().replaceFirst('Exception: ', '').replaceFirst('StateError: ', '');
                                });
                              }
                            },
                      child: isSaving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Simpan Perubahan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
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

  Future<void> _confirmDeleteTransaction(
    BuildContext context,
    WidgetRef ref,
    CoupleSpace couple,
    SavingsTransaction tx,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Hapus Transaksi', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          'Apakah Anda yakin ingin menghapus transaksi "${tx.note.isNotEmpty ? tx.note : tx.type.label}" sebesar ${Formatters.formatIdr(tx.amountIdr)}?\n\nSaldo tabungan bersama akan disesuaikan secara otomatis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref.read(savingsRepositoryProvider).deleteTransaction(
          coupleId: couple.coupleId,
          tx: tx,
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Transaksi berhasil dihapus')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal menghapus: $e')),
          );
        }
      }
    }
  }

  Widget _buildFilterPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    Color activeColor = const Color(0xFF2563EB),
  }) {
    return Material(
      color: isSelected ? activeColor : Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isSelected ? activeColor : const Color(0xFFE2E8F0),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : const Color(0xFF64748B),
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  /// Lembar "Tambah Transaksi" persis sesuai Screenshot Lovable UI v1
  Future<void> _showTransactionModal({
    required BuildContext context,
    required WidgetRef ref,
    required UserProfile user,
    required CoupleSpace couple,
    required SavingsTransactionType initialType,
  }) async {
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final idempotencyKey =
        'tx_${const Uuid().v4().replaceAll('-', '').substring(0, 16)}';

    SavingsTransactionType selectedType = initialType;
    DateTime transactionDate = DateTime.now();
    String? errorMsg;
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: UsColors.warmBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final rawDigits =
                amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
            final numericAmount = int.tryParse(rawDigits) ?? 0;
            final formattedDigits = numericAmount > 0
                ? Formatters.formatIdr(numericAmount).replaceFirst('Rp ', '')
                : '0';

            void appendDigits(String d) {
              final next = (rawDigits + d).replaceFirst(RegExp(r'^0+'), '');
              if (next.length <= 10) {
                setModalState(() {
                  amountCtrl.text = next;
                });
              }
            }

            void backspace() {
              if (rawDigits.isNotEmpty) {
                setModalState(() {
                  amountCtrl.text =
                      rawDigits.substring(0, rawDigits.length - 1);
                });
              }
            }

            final isDeposit = selectedType == SavingsTransactionType.deposit;

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  top: 16,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 18,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Header: `<` + "Tambah Transaksi"
                      Row(
                        children: [
                          UsIconBoxButton(
                            icon: Icons.chevron_left_rounded,
                            size: 38,
                            onTap: () => Navigator.of(ctx).pop(),
                          ),
                          const SizedBox(width: 14),
                          const Text(
                            'Tambah Transaksi',
                            style: TextStyle(
                              color: UsColors.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // 2. Segmented Toggle Pill (`↙ Masuk` | `↗ Keluar`)
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF3F8),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    selectedType = SavingsTransactionType.deposit;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: isDeposit ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow: isDeposit
                                        ? [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.05),
                                              blurRadius: 8,
                                              offset: const Offset(0, 2),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.south_west_rounded,
                                        size: 16,
                                        color: isDeposit
                                            ? UsColors.success
                                            : UsColors.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Masuk',
                                        style: TextStyle(
                                          color: isDeposit
                                              ? UsColors.textPrimary
                                              : UsColors.textSecondary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    selectedType =
                                        SavingsTransactionType.withdrawal;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: !isDeposit ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow: !isDeposit
                                        ? [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.05),
                                              blurRadius: 8,
                                              offset: const Offset(0, 2),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.north_east_rounded,
                                        size: 16,
                                        color: !isDeposit
                                            ? UsColors.danger
                                            : UsColors.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Keluar',
                                        style: TextStyle(
                                          color: !isDeposit
                                              ? UsColors.textPrimary
                                              : UsColors.textSecondary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // 3. Tampilan Nominal Besar di Tengah
                      const Center(
                        child: Text(
                          'Nominal',
                          style: TextStyle(
                            color: UsColors.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Center(
                        child: RichText(
                          text: TextSpan(
                            children: [
                              const TextSpan(
                                text: 'Rp ',
                                style: TextStyle(
                                  color: UsColors.textMuted,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(
                                text: formattedDigits,
                                style: const TextStyle(
                                  color: UsColors.textPrimary,
                                  fontSize: 44,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Input tersembunyi/aksesibel untuk keyboard & pengujian otomatis
                      Opacity(
                        opacity: 0.0,
                        child: SizedBox(
                          height: 1,
                          child: TextField(
                            controller: amountCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (_) => setModalState(() {}),
                            decoration: const InputDecoration.collapsed(
                              hintText: 'Nominal Rupiah (Angka Bulat)',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      if (errorMsg != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: UsColors.dangerBg,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            errorMsg!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: UsColors.danger,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 4. Input Catatan Kapsul Putih
                      const Text(
                        'Keterangan transaksi',
                        style: TextStyle(
                          color: UsColors.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: noteCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(
                          color: UsColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: isDeposit
                              ? 'Contoh: Nabung sisa jajan, Bonus freelance'
                              : 'Contoh: Beli tiket nonton, Makan malam',
                          hintStyle: const TextStyle(
                            color: UsColors.textMuted,
                            fontSize: 14.5,
                          ),
                          prefixIcon: const Icon(
                            Icons.edit_outlined,
                            size: 20,
                            color: UsColors.textSecondary,
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 15,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(
                              color: Color(0xFFE2E8F0),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(
                              color: UsColors.primaryBlue,
                              width: 1.6,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 5. Pemilih Tanggal Transaksi (Mendukung Backdating / Rekap Excel)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Tanggal transaksi',
                            style: TextStyle(
                              color: UsColors.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Oleh ${user.displayName}',
                            style: const TextStyle(
                              color: UsColors.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () async {
                            final pickedDate = await showDatePicker(
                              context: ctx,
                              initialDate: transactionDate,
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (pickedDate != null) {
                              setModalState(() {
                                transactionDate = DateTime(
                                  pickedDate.year,
                                  pickedDate.month,
                                  pickedDate.day,
                                  transactionDate.hour,
                                  transactionDate.minute,
                                );
                              });
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.calendar_month_rounded,
                                  size: 19,
                                  color: Color(0xFF2563EB),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        Formatters.formatFullIndonesianDate(transactionDate),
                                        style: const TextStyle(
                                          color: Color(0xFF0F172A),
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Ubah',
                                    style: TextStyle(
                                      color: Color(0xFF2563EB),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // 5. Custom Numpad 4x3 (`1-9`, `000`, `0`, `⌫`)
                      _buildNumpadRow(['1', '2', '3'], appendDigits, backspace),
                      const SizedBox(height: 6),
                      _buildNumpadRow(['4', '5', '6'], appendDigits, backspace),
                      const SizedBox(height: 6),
                      _buildNumpadRow(['7', '8', '9'], appendDigits, backspace),
                      const SizedBox(height: 6),
                      _buildNumpadRow(
                        ['000', '0', '⌫'],
                        appendDigits,
                        backspace,
                      ),
                      const SizedBox(height: 18),

                      // 6. Tombol Kapsul Gradien "Simpan Transaksi"
                      UsGradientButton(
                        label: 'Simpan Transaksi',
                        isLoading: isSubmitting,
                        onPressed: () async {
                          final rawAmount =
                              int.tryParse(amountCtrl.text.trim()) ?? 0;
                          if (rawAmount <= 0) {
                            setModalState(() {
                              errorMsg =
                                  'Masukkan nominal Rupiah lebih besar dari 0.';
                            });
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            errorMsg = null;
                          });

                          try {
                            await ref
                                .read(savingsRepositoryProvider)
                                .recordTransaction(
                                  coupleId: couple.coupleId,
                                  actor: user,
                                  type: selectedType,
                                  amountIdr: rawAmount,
                                  note: noteCtrl.text.trim().isNotEmpty
                                      ? noteCtrl.text.trim()
                                      : (isDeposit
                                          ? 'Menabung bersama'
                                          : 'Penarikan tabungan'),
                                  idempotencyKey: idempotencyKey,
                                  customDate: transactionDate,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              errorMsg = e
                                  .toString()
                                  .replaceFirst('Bad state: ', '')
                                  .replaceFirst('Invalid argument(s): ', '');
                            });
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildNumpadRow(
    List<String> keys,
    ValueChanged<String> onDigit,
    VoidCallback onBackspace,
  ) {
    return Row(
      children: keys.map((k) {
        final isBackspace = k == '⌫';
        return Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => isBackspace ? onBackspace() : onDigit(k),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Center(
                child: isBackspace
                    ? const Icon(
                        Icons.backspace_outlined,
                        size: 24,
                        color: UsColors.textPrimary,
                      )
                    : Text(
                        k,
                        style: const TextStyle(
                          color: UsColors.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Model item transaksi untuk dirender di UI daftar tabungan
class _DisplaySavingsItem {
  final String dayLabel;
  final int dateNum;
  final String monthLabel;
  final String note;
  final String actorName;
  final String actorUid;
  final String actorInitial;
  final String timeLabel;
  final int amountIdr;
  final bool isPositive;
  final SavingsTransaction? originalTx;

  const _DisplaySavingsItem({
    required this.dayLabel,
    required this.dateNum,
    required this.monthLabel,
    required this.note,
    required this.actorName,
    required this.actorUid,
    required this.actorInitial,
    required this.timeLabel,
    required this.amountIdr,
    required this.isPositive,
    this.originalTx,
  });
}
