import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';

/// Kartu pemulihan satu ketukan untuk mengaktifkan kembali ruang pasangan lama
/// (`status == 'disconnected'`) yang masih menyimpan data tabungan, tanggal mulai bersama,
/// hari penting, tempat geofence, dan riwayat singgah di Firestore.
class RestoreCoupleSpaceBanner extends ConsumerStatefulWidget {
  final EdgeInsetsGeometry margin;

  const RestoreCoupleSpaceBanner({
    super.key,
    this.margin = EdgeInsets.zero,
  });

  @override
  ConsumerState<RestoreCoupleSpaceBanner> createState() =>
      _RestoreCoupleSpaceBannerState();
}

class _RestoreCoupleSpaceBannerState
    extends ConsumerState<RestoreCoupleSpaceBanner> {
  bool _isRestoring = false;

  String _summarizeCouple(CoupleSpace couple) {
    final parts = <String>[];
    if (couple.savingsBalanceIdr > 0) {
      parts.add('Tabungan ${Formatters.formatIdr(couple.savingsBalanceIdr)}');
    }
    final startDate =
        Formatters.tryParseCalendarDate(couple.relationshipStartDate);
    if (startDate != null) {
      parts.add('Mulai ${Formatters.formatReadableDate(startDate)}');
    }
    if (parts.isEmpty) {
      final names = couple.memberNames.values.where((n) => n.trim().isNotEmpty);
      if (names.isNotEmpty) {
        return 'Ruang ${names.join(' & ')}';
      }
      return 'Riwayat lama masih tersimpan di server.';
    }
    return parts.join(' • ');
  }

  Future<void> _confirmAndRestore(
    BuildContext context,
    UserProfile user,
    CoupleSpace targetCouple,
    String? currentCoupleId,
  ) async {
    final summary = _summarizeCouple(targetCouple);
    final names = targetCouple.memberNames.values
        .where((n) => n.trim().isNotEmpty)
        .join(' & ');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: UsColors.whiteSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text(
          'Pulihkan Data Pasangan Lama?',
          style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800),
        ),
        content: Text(
          'Ruang lama${names.isNotEmpty ? ' ($names)' : ''} akan diaktifkan kembali:\n\n'
          '• $summary\n'
          '• Termasuk hari penting, tempat geofence, dan riwayat tabungan.\n\n'
          'HP pasangan akan otomatis ikut berpindah ke ruang lama saat dibuka.',
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: UsColors.primaryBlue,
              foregroundColor: Colors.white,
            ),
            child: const Text('Ya, Pulihkan'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isRestoring = true);
    try {
      await ref.read(authAndCoupleRepositoryProvider).restorePreviousCoupleSpace(
            currentUser: user,
            targetCouple: targetCouple,
            currentCoupleIdToDisconnect: currentCoupleId,
          );
      ref.invalidate(restorableCoupleSpacesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Data pasangan lama berhasil dipulihkan! HP pasangan otomatis tersinkron saat dibuka.',
            ),
            backgroundColor: Color(0xFF16A34A),
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memulihkan data lama: $e'),
            backgroundColor: UsColors.danger,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRestoring = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).value;
    final candidates = ref.watch(restorableCoupleSpacesProvider).value;
    if (user == null || candidates == null || candidates.isEmpty) {
      return const SizedBox.shrink();
    }

    final bestOldCouple = candidates.first;
    final summary = _summarizeCouple(bestOldCouple);

    return Padding(
      padding: widget.margin,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFF93C5FD),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: UsColors.primaryBlue.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: UsColors.primaryBlue.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.restore_rounded,
                color: UsColors.primaryBlue,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Data pasangan lama ditemukan',
                    style: TextStyle(
                      color: Color(0xFF1E3A8A),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    style: const TextStyle(
                      color: Color(0xFF1D4ED8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isRestoring
                  ? null
                  : () => _confirmAndRestore(
                        context,
                        user,
                        bestOldCouple,
                        user.activeCoupleId,
                      ),
              style: ElevatedButton.styleFrom(
                backgroundColor: UsColors.primaryBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: _isRestoring
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Pulihkan',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
