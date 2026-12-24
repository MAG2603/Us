import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../domain/savings_transaction_model.dart';

/// Modal bottom sheet "Rekap Bulanan & Ekspor Tabungan" tanpa membatasi tujuan/target.
/// Menampilkan perbandingan pemasukan per bulan (warna Biru/Pink konsisten di kedua HP),
/// tombol bagikan ringkasan teks, serta salin CSV.
Future<void> showSavingsRecapSheet({
  required BuildContext context,
  required UserProfile user,
  required CoupleSpace couple,
  required List<SavingsTransaction> transactions,
  required int totalBalanceIdr,
  required Color myColor,
  required Color partnerColor,
}) async {
  const monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  final partnerName = couple.partnerNameOf(user.uid);
  final myName = user.displayName.isNotEmpty ? user.displayName : 'Kamu';

  // Kelompokkan setoran per bulan (YYYY-MM)
  final Map<String, ({int myIn, int partnerIn, int out})> monthly = {};
  for (final tx in transactions) {
    final key =
        '${tx.createdAt.year}-${tx.createdAt.month.toString().padLeft(2, '0')}';
    final cur = monthly[key] ?? (myIn: 0, partnerIn: 0, out: 0);
    if (tx.type == SavingsTransactionType.deposit ||
        tx.type == SavingsTransactionType.adjustment) {
      if (tx.actorUid == user.uid) {
        monthly[key] = (
          myIn: cur.myIn + tx.amountIdr,
          partnerIn: cur.partnerIn,
          out: cur.out,
        );
      } else {
        monthly[key] = (
          myIn: cur.myIn,
          partnerIn: cur.partnerIn + tx.amountIdr,
          out: cur.out,
        );
      }
    } else {
      monthly[key] = (
        myIn: cur.myIn,
        partnerIn: cur.partnerIn,
        out: cur.out + tx.amountIdr,
      );
    }
  }

  final sortedKeys = monthly.keys.toList()..sort((a, b) => b.compareTo(a));

  String buildTextSummary() {
    final buf = StringBuffer()
      ..writeln('Rekap Tabungan Bersama ($myName & $partnerName)')
      ..writeln('Total Saldo: ${Formatters.formatIdr(totalBalanceIdr)}')
      ..writeln('Jumlah Transaksi: ${transactions.length}')
      ..writeln('');
    for (final key in sortedKeys.take(12)) {
      final parts = key.split('-');
      final mIdx = int.parse(parts[1]) - 1;
      final label = '${monthNames[mIdx]} ${parts[0]}';
      final row = monthly[key]!;
      buf.writeln(
        '• $label: $myName ${Formatters.formatIdr(row.myIn)}, '
        '$partnerName ${Formatters.formatIdr(row.partnerIn)}'
        '${row.out > 0 ? ', Keluar ${Formatters.formatIdr(row.out)}' : ''}',
      );
    }
    return buf.toString().trim();
  }

  String buildCsv() {
    final buf = StringBuffer('Tanggal,Jenis,Oleh,Nominal,Catatan\n');
    for (final tx in transactions) {
      final date =
          '${tx.createdAt.year}-${tx.createdAt.month.toString().padLeft(2, '0')}-${tx.createdAt.day.toString().padLeft(2, '0')}';
      final safeNote = tx.note.replaceAll('"', '""');
      final safeActor = tx.actorNameSnapshot.replaceAll('"', '""');
      buf.writeln(
        '$date,${tx.type.label},"$safeActor",${tx.amountIdr},"$safeNote"',
      );
    }
    return buf.toString();
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.4,
        maxChildSize: 0.88,
        builder: (ctx, scrollCtrl) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Rekap Bulanan & Ekspor',
                  style: TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Total saldo: ${Formatters.formatIdr(totalBalanceIdr)} • ${transactions.length} transaksi',
                  style: const TextStyle(
                    color: UsColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: sortedKeys.isEmpty
                      ? const Center(
                          child: Text(
                            'Belum ada transaksi untuk direkap.',
                            style: TextStyle(color: UsColors.textMuted),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          itemCount: sortedKeys.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final key = sortedKeys[i];
                            final parts = key.split('-');
                            final mLabel =
                                '${monthNames[int.parse(parts[1]) - 1]} ${parts[0]}';
                            final row = monthly[key]!;
                            final totalIn = row.myIn + row.partnerIn;
                            final myFlex = totalIn == 0
                                ? 1
                                : ((row.myIn / totalIn) * 100).round().clamp(1, 99);
                            final partnerFlex = (100 - myFlex).clamp(1, 99);

                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        mLabel,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: UsColors.textPrimary,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        '+${Formatters.formatIdr(totalIn)}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF16A34A),
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (totalIn > 0)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: SizedBox(
                                        height: 7,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              flex: myFlex,
                                              child: Container(color: myColor),
                                            ),
                                            Container(
                                              width: 2,
                                              color: Colors.white,
                                            ),
                                            Expanded(
                                              flex: partnerFlex,
                                              child: Container(
                                                color: partnerColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '$myName: ${Formatters.formatIdr(row.myIn)}',
                                        style: TextStyle(
                                          color: myColor,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        '$partnerName: ${Formatters.formatIdr(row.partnerIn)}',
                                        style: TextStyle(
                                          color: partnerColor,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (row.out > 0) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Penarikan: -${Formatters.formatIdr(row.out)}',
                                      style: const TextStyle(
                                        color: UsColors.danger,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: buildCsv()));
                          Navigator.of(ctx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Data CSV disalin ke papan klip!'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.table_chart_outlined, size: 18),
                        label: const Text(
                          'Salin CSV',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            await SharePlus.instance.share(
                              ShareParams(
                                text: buildTextSummary(),
                                subject: 'Rekap Tabungan Bersama',
                              ),
                            );
                          } catch (_) {
                            Clipboard.setData(
                              ClipboardData(text: buildTextSummary()),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Ringkasan rekap disalin ke papan klip!',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: UsColors.primaryBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text(
                          'Bagikan Rekap',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
