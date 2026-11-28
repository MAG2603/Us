import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../data/moments_repository.dart';
import '../domain/important_date_model.dart';

/// Membuka pemilih tanggal jadian, menyimpannya ke ruang pasangan, lalu
/// menyelaraskan entri "Anniversary" di daftar momen.
///
/// Dipanggil setelah kedua akun terhubung (dari Beranda, Momen, atau Profil),
/// bukan saat pembuatan undangan.
Future<void> pickAndSaveRelationshipDate({
  required BuildContext context,
  required WidgetRef ref,
  required CoupleSpace couple,
  required String currentUid,
}) async {
  final now = DateTime.now();
  final initial = couple.hasRelationshipStartDate
      ? Formatters.parseCalendarDate(couple.relationshipStartDate!)
      : DateTime(now.year - 1, now.month, now.day);

  final picked = await showDatePicker(
    context: context,
    initialDate: initial.isAfter(now) ? now : initial,
    firstDate: DateTime(1970),
    lastDate: now,
    helpText: 'Tanggal jadian',
    confirmText: 'Simpan',
    cancelText: 'Batal',
  );
  if (picked == null) return;

  final iso = Formatters.toIsoDateString(picked);
  await ref
      .read(authAndCoupleRepositoryProvider)
      .updateCoupleMetadata(
        coupleId: couple.coupleId,
        relationshipStartDateIso: iso,
      );

  final momentsRepo = ref.read(momentsRepositoryProvider);
  final existing = ref.read(importantDatesStreamProvider).value ?? const [];
  for (final item in existing) {
    if (item.category == MomentCategory.anniversary) {
      await momentsRepo.deleteImportantDate(
        coupleId: couple.coupleId,
        dateId: item.dateId,
      );
    }
  }
  await momentsRepo.addImportantDate(
    coupleId: couple.coupleId,
    creatorUid: currentUid,
    title: 'Anniversary',
    dateIso: iso,
    category: MomentCategory.anniversary,
    isRecurringYearly: true,
  );
}
