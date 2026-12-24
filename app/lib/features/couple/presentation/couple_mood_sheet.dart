import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/us_colors.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../data/couple_status_service.dart';

/// Modal bottom sheet untuk mengirim sapaan cepat ("Kangen" / poke) atau catatan mood singkat
/// yang langsung tampil di Beranda dan sebagai gelembung kecil di atas pin Peta pasangan.
Future<void> showCoupleMoodSheet({
  required BuildContext context,
  required WidgetRef ref,
  required UserProfile user,
  required CoupleSpace couple,
}) async {
  final customCtrl = TextEditingController();
  bool isSending = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> send(String msg, {bool isPoke = false}) async {
            final clean = msg.trim();
            if (clean.isEmpty || isSending) return;
            setSheetState(() => isSending = true);
            try {
              await ref.read(coupleStatusServiceProvider).sendStatus(
                    coupleId: couple.coupleId,
                    sender: user,
                    message: clean,
                    isPoke: isPoke,
                  );
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isPoke
                          ? 'Sapaan terkirim ke pasangan! 💕'
                          : 'Status diperbarui: "$clean"',
                    ),
                    backgroundColor: UsColors.primaryPink,
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            } catch (e) {
              setSheetState(() => isSending = false);
              if (ctx.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Gagal mengirim status: $e'),
                    backgroundColor: UsColors.danger,
                  ),
                );
              }
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              14,
              22,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                  'Kirim Sapaan / Status Singkat',
                  style: TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Langsung tampil di Beranda dan di atas pin Peta pasangan.',
                  style: TextStyle(
                    color: UsColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: CoupleStatusService.quickMoodPresets.map((preset) {
                    final isKangen = preset.toLowerCase().contains('kangen');
                    return ActionChip(
                      label: Text(
                        preset,
                        style: TextStyle(
                          color: isKangen
                              ? const Color(0xFFBE185D)
                              : UsColors.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      backgroundColor: isKangen
                          ? UsColors.pinkSurface
                          : const Color(0xFFF1F5F9),
                      side: BorderSide(
                        color: isKangen
                            ? const Color(0xFFF9A8D4)
                            : const Color(0xFFE2E8F0),
                      ),
                      onPressed: isSending
                          ? null
                          : () => send(preset, isPoke: isKangen),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: customCtrl,
                  maxLength: 100,
                  decoration: InputDecoration(
                    hintText: 'Tulis catatan singkat sendiri...',
                    counterText: '',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: isSending
                      ? null
                      : () => send(customCtrl.text, isPoke: false),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: UsColors.primaryPink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.favorite_rounded, size: 18),
                  label: Text(
                    isSending ? 'Mengirim...' : 'Kirim Status',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
  customCtrl.dispose();
}
