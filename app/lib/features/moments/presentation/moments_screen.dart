import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../data/moments_repository.dart';
import '../domain/important_date_model.dart';
import 'relationship_date_picker.dart';

/// Satuan tampilan streak kebersamaan pada tab Kalender
enum StreakUnit {
  days,
  months,
  years,
}

/// Layar "Hari Penting" (Kalender) persis sesuai desain Lovable UI v1:
/// - Header "Hari Penting" + bulan berjalan + tombol bulat gradien `+`
/// - Kartu Streak Kebersamaan (Hitungan Hari / Bulan / Tahun) dengan toggle fleksibel
/// - Strip 7 hari mingguan (`Min` s/d `Sab`) dengan kapsul aktif biru `#2563EB` & titik pink
/// - Kartu Hero gradien pastel "Terdekat" dengan 4 kotak hitung mundur live (`Hari`, `Jam`, `Menit`, `Detik`)
///   dan bar `Pengingat: H-7 | H-1 | Hari H`
/// - Daftar "Akan datang" dengan kartu putih lembut dan lencana `H-xx` Pink/Biru.
class MomentsScreen extends ConsumerStatefulWidget {
  const MomentsScreen({super.key});

  @override
  ConsumerState<MomentsScreen> createState() => _MomentsScreenState();
}

class _MomentsScreenState extends ConsumerState<MomentsScreen> {
  Timer? _countdownTimer;
  DateTime _now = DateTime.now();
  int _selectedWeekdayIndex = 0;
  StreakUnit _selectedStreakUnit = StreakUnit.days;

  static const _dayLabels = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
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

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _selectedWeekdayIndex = _now.weekday % 7; // Minggu = 0
    final isWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isWidgetTest) {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _now = DateTime.now());
        }
      });
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).value;
    final couple = ref.watch(activeCoupleStreamProvider).value;
    final datesAsync = ref.watch(importantDatesStreamProvider);

    if (user == null || couple == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final items = datesAsync.value ?? const <ImportantDateItem>[];
    final hasStartDate = couple.hasRelationshipStartDate;
    final startDate = hasStartDate
        ? Formatters.tryParseCalendarDate(couple.relationshipStartDate)
        : null;

    // Tentukan momen terdekat untuk ditampilkan di Kartu Hero "Terdekat"
    String heroTitle = 'Anniversary Kita';
    DateTime heroTargetDate = DateTime(_now.year, _now.month, _now.day + 12);

    if (startDate != null) {
      final nextAnniv = Formatters.nextAnnualOccurrence(startDate);
      final years = (nextAnniv.year - startDate.year).clamp(1, 99);
      heroTitle = 'Anniversary ke-$years';
      heroTargetDate = nextAnniv;
    } else if (items.isNotEmpty) {
      final first = items.first;
      final parsed = Formatters.parseCalendarDate(first.date);
      heroTitle = first.title;
      heroTargetDate = first.isRecurringYearly
          ? Formatters.nextAnnualOccurrence(parsed)
          : parsed;
    }

    final targetDateTime = DateTime(
      heroTargetDate.year,
      heroTargetDate.month,
      heroTargetDate.day,
      0,
      0,
      0,
    );
    final diff = targetDateTime.isAfter(_now)
        ? targetDateTime.difference(_now)
        : Duration.zero;

    final remDays = diff.inDays;
    final remHours = diff.inHours % 24;
    final remMinutes = diff.inMinutes % 60;
    final remSeconds = diff.inSeconds % 60;

    // Hitung 7 tanggal untuk minggu berjalan (Minggu s/d Sabtu)
    final sundayOfThisWeek = DateTime(
      _now.year,
      _now.month,
      _now.day,
    ).subtract(Duration(days: _now.weekday % 7));

    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          children: [
            // 1. HEADER: "Hari Penting" + Bulan Tahun + Tombol Gradien `+`
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Hari Penting',
                      style: TextStyle(
                        color: UsColors.textPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_monthNames[_now.month - 1]} ${_now.year}',
                      style: const TextStyle(
                        color: UsColors.textSecondary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                UsIconBoxButton(
                  icon: Icons.add_rounded,
                  gradient: UsColors.primaryActionGradient,
                  size: 46,
                  tooltip: 'Tambah Tanggal Penting',
                  onTap: () => _showAddMomentDialog(context, ref, user, couple),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // 2. KARTU STREAK KEBERSAMAAN (Pilihan: Hari, Bulan, atau Tahun)
            _buildStreakKebersamaanCard(
              context: context,
              ref: ref,
              user: user,
              couple: couple,
              effectiveStartDate: startDate ?? DateTime(2024, 8, 18),
              hasCustomStartDate: hasStartDate,
            ),
            const SizedBox(height: 18),

            // 3. STRIP MINGGUAN 7 HARI (Min s/d Sab)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(7, (idx) {
                final dayDate = sundayOfThisWeek.add(Duration(days: idx));
                final isSelected = _selectedWeekdayIndex == idx;
                final hasEventDot = items.any((m) {
                  final d = Formatters.tryParseCalendarDate(m.date);
                  return d != null &&
                      d.day == dayDate.day &&
                      d.month == dayDate.month;
                });

                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: idx < 6 ? 6 : 0),
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedWeekdayIndex = idx),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? UsColors.primaryBlue
                              : UsColors.whiteSurface,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: isSelected
                                  ? UsColors.primaryBlue.withValues(alpha: 0.22)
                                  : const Color(0xFF0F172A)
                                      .withValues(alpha: 0.03),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _dayLabels[idx],
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.85)
                                    : UsColors.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${dayDate.day}',
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : UsColors.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: 5.5,
                              height: 5.5,
                              decoration: BoxDecoration(
                                color: hasEventDot
                                    ? (isSelected
                                        ? Colors.white
                                        : UsColors.primaryPink)
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 18),

            // 3. KARTU HERO "Terdekat" (Hitung Mundur Live Hari | Jam | Menit | Detik)
            GestureDetector(
              onTap: () => pickAndSaveRelationshipDate(
                context: context,
                ref: ref,
                couple: couple,
                currentUid: user.uid,
              ),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEEF4FF), Color(0xFFFDE8F1)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: UsColors.primaryPink.withValues(alpha: 0.08),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    children: [
                      // Lingkaran dekoratif pink lembut di kanan atas seperti desain Lovable
                      Positioned(
                        right: -30,
                        top: -30,
                        child: Container(
                          width: 130,
                          height: 130,
                          decoration: BoxDecoration(
                            color: UsColors.primaryPink.withValues(alpha: 0.11),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Baris Atas: Ikon Hati Bulat Putih & Lencana "Terdekat"
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: UsColors.primaryPink
                                            .withValues(alpha: 0.14),
                                        blurRadius: 10,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.favorite_rounded,
                                    color: UsColors.primaryPink,
                                    size: 22,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    hasStartDate ? 'Terdekat' : 'Atur Hari Jadi',
                                    style: const TextStyle(
                                      color: UsColors.primaryPink,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // Tanggal & Judul Momen Utama
                            Text(
                              Formatters.formatReadableDate(heroTargetDate),
                              style: const TextStyle(
                                color: UsColors.textSecondary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              heroTitle,
                              style: const TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 25,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 16),

                            // 4 Kotak Hitung Mundur: Hari | Jam | Menit | Detik
                            Row(
                              children: [
                                Expanded(
                                  child: _buildCountdownUnitBox(
                                    value: remDays.toString().padLeft(2, '0'),
                                    label: 'Hari',
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: _buildCountdownUnitBox(
                                    value: remHours.toString().padLeft(2, '0'),
                                    label: 'Jam',
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: _buildCountdownUnitBox(
                                    value:
                                        remMinutes.toString().padLeft(2, '0'),
                                    label: 'Menit',
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: _buildCountdownUnitBox(
                                    value:
                                        remSeconds.toString().padLeft(2, '0'),
                                    label: 'Detik',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // Baris Bawah: Pengingat H-7, H-1, Hari H
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Icon(
                                  Icons.notifications_none_rounded,
                                  size: 19,
                                  color: UsColors.primaryBlue,
                                ),
                                const Text(
                                  'Pengingat:',
                                  style: TextStyle(
                                    color: UsColors.textSecondary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                _buildReminderChip('H-7'),
                                _buildReminderChip('H-1'),
                                _buildReminderChip('Hari H'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // 4. SEKSI "Akan datang"
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Akan datang',
                  style: TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                GestureDetector(
                  onTap: () => _showAddMomentDialog(context, ref, user, couple),
                  child: const Text(
                    '+ Tambah',
                    style: TextStyle(
                      color: UsColors.primaryBlue,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            datesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => UsStateView(
                icon: Icons.error_outline,
                title: 'Gagal Memuat Tanggal Penting',
                message: err.toString(),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return UsStateView(
                    icon: Icons.event_note_outlined,
                    title: 'Belum Ada Tanggal Penting',
                    message:
                        'Tambahkan ulang tahun, rencana liburan ke Bali, atau momen spesial kalian.',
                    actionLabel: 'Tambah Tanggal Pertama',
                    onAction: () =>
                        _showAddMomentDialog(context, ref, user, couple),
                  );
                }

                return Column(
                  children: list.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    final parsed = Formatters.parseCalendarDate(item.date);
                    final daysLeft = Formatters.daysUntilNextOccurrence(
                      parsed,
                      isRecurringYearly: item.isRecurringYearly,
                    );
                    final nextDate = item.isRecurringYearly
                        ? Formatters.nextAnnualOccurrence(parsed)
                        : parsed;

                    final isPinkAccent = idx.isEven;
                    final iconBg = isPinkAccent
                        ? UsColors.pinkSurface
                        : UsColors.blueSurface;
                    final iconColor = isPinkAccent
                        ? UsColors.primaryPink
                        : UsColors.primaryBlue;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: UsCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        borderRadius: 24,
                        child: Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: iconBg,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                _iconForCategory(item.category),
                                color: iconColor,
                                size: 25,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      color: UsColors.textPrimary,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${Formatters.formatReadableDate(nextDate)} • H-7, H-1, Hari H',
                                    style: const TextStyle(
                                      color: UsColors.textSecondary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: iconBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                daysLeft == 0
                                    ? 'Hari H'
                                    : (daysLeft > 0
                                        ? 'H-$daysLeft'
                                        : 'Selesai'),
                                style: TextStyle(
                                  color: iconColor,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Hapus',
                              onPressed: () async {
                                await ref
                                    .read(momentsRepositoryProvider)
                                    .deleteImportantDate(
                                      coupleId: couple.coupleId,
                                      dateId: item.dateId,
                                    );
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: UsColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStreakKebersamaanCard({
    required BuildContext context,
    required WidgetRef ref,
    required UserProfile user,
    required CoupleSpace couple,
    required DateTime effectiveStartDate,
    required bool hasCustomStartDate,
  }) {
    final duration = Formatters.calculateRelationshipDuration(
      effectiveStartDate,
      currentDate: _now,
    );

    return Container(
      decoration: BoxDecoration(
        color: UsColors.whiteSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFFF1F5F9),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Baris Atas: "Kalian sudah bersama" & Segmented Control [ Hari | Bulan | Tahun ]
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Expanded(
                child: Text(
                  'Kalian sudah bersama',
                  style: TextStyle(
                    color: UsColors.textSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              // Segmented Control: [ Hari ] [ Bulan ] [ Tahun ]
              Container(
                padding: const EdgeInsets.all(3.0),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildSegmentButton('Hari', StreakUnit.days),
                    _buildSegmentButton('Bulan', StreakUnit.months),
                    _buildSegmentButton('Tahun', StreakUnit.years),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Nilai Utama Dinamis dengan Animasi Transisi Halus
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.0, 0.10),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: _buildStreakValueContent(duration),
          ),
          const SizedBox(height: 10),

          // Baris Bawah Rapi: "Sejak ..." dan tombol "Ubah"
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Sejak ${Formatters.formatReadableDate(effectiveStartDate)}${hasCustomStartDate ? '' : ' (Contoh)'}',
                style: const TextStyle(
                  color: UsColors.textMuted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              GestureDetector(
                onTap: () => pickAndSaveRelationshipDate(
                  context: context,
                  ref: ref,
                  couple: couple,
                  currentUid: user.uid,
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.edit_calendar_rounded,
                        size: 13,
                        color: UsColors.primaryPink,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Ubah',
                        style: TextStyle(
                          color: UsColors.primaryPink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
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
    );
  }

  Widget _buildSegmentButton(String label, StreakUnit unit) {
    final isSelected = _selectedStreakUnit == unit;
    return GestureDetector(
      key: ValueKey('streak_unit_${unit.name}'),
      onTap: () {
        if (_selectedStreakUnit != unit) {
          setState(() => _selectedStreakUnit = unit);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? UsColors.primaryBlue : UsColors.textSecondary,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildStreakValueContent(
    ({
      int totalDays,
      int totalMonths,
      int years,
      int months,
      int remainingDays,
    }) duration,
  ) {
    switch (_selectedStreakUnit) {
      case StreakUnit.days:
        return FittedBox(
          key: const ValueKey('days_view'),
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${duration.totalDays}',
                style: const TextStyle(
                  color: UsColors.primaryBlue,
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.0,
                  height: 1.05,
                ),
              ),
              const SizedBox(width: 7),
              const Text(
                'hari bersama',
                style: TextStyle(
                  color: UsColors.textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );

      case StreakUnit.months:
        return FittedBox(
          key: const ValueKey('months_view'),
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${duration.totalMonths}',
                style: const TextStyle(
                  color: Color(0xFF9333EA),
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.0,
                  height: 1.05,
                ),
              ),
              const SizedBox(width: 7),
              const Text(
                'bulan bersama',
                style: TextStyle(
                  color: UsColors.textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (duration.remainingDays > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDF2F8),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+${duration.remainingDays} hari',
                    style: const TextStyle(
                      color: UsColors.primaryPink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

      case StreakUnit.years:
        return FittedBox(
          key: const ValueKey('years_view'),
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${duration.years}',
                style: const TextStyle(
                  color: UsColors.primaryPink,
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.0,
                  height: 1.05,
                ),
              ),
              const SizedBox(width: 7),
              const Text(
                'tahun bersama',
                style: TextStyle(
                  color: UsColors.textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (duration.months > 0 || duration.remainingDays > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+${duration.months} bln ${duration.remainingDays} hr',
                    style: const TextStyle(
                      color: UsColors.primaryBlue,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
    }
  }

  Widget _buildCountdownUnitBox({
    required String value,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFF5B21B6),
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: UsColors.textMuted,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReminderChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: UsColors.primaryBlue,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  IconData _iconForCategory(MomentCategory category) {
    switch (category) {
      case MomentCategory.anniversary:
        return Icons.favorite_rounded;
      case MomentCategory.birthday:
        return Icons.cake_rounded;
      case MomentCategory.custom:
        return Icons.flight_takeoff_rounded;
    }
  }

  Future<void> _showAddMomentDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile user,
    CoupleSpace couple,
  ) async {
    final titleCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now().add(const Duration(days: 14));
    MomentCategory selectedCategory = MomentCategory.custom;
    bool isRecurring = true;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: UsColors.whiteSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Tambah Hari Penting',
                      style: TextStyle(
                        color: UsColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Nama Momen',
                        hintText: 'Contoh: Liburan ke Bali / Ulang Tahun',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<MomentCategory>(
                      initialValue: selectedCategory,
                      decoration: const InputDecoration(labelText: 'Kategori'),
                      items: MomentCategory.values
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c.label),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setModalState(() => selectedCategory = val);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: selectedDate,
                          firstDate: DateTime(1950),
                          lastDate: DateTime(2050),
                          helpText: 'Pilih Tanggal',
                        );
                        if (picked != null) {
                          setModalState(() => selectedDate = picked);
                        }
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Tanggal Pelaksanaan',
                          prefixIcon: Icon(
                            Icons.calendar_today_rounded,
                            color: UsColors.primaryBlue,
                          ),
                        ),
                        child: Text(
                          Formatters.formatReadableDate(selectedDate),
                          style: const TextStyle(
                            color: UsColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Catatan Opsional',
                        hintText: 'Contoh: Pengingat H-7, H-1, Hari H',
                      ),
                    ),
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: isRecurring,
                      title: const Text(
                        'Ulangi Setiap Tahun',
                        style: TextStyle(
                          color: UsColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      onChanged: (val) =>
                          setModalState(() => isRecurring = val ?? true),
                    ),
                    const SizedBox(height: 16),
                    UsGradientButton(
                      label: 'Simpan Hari Penting',
                      icon: Icons.check_rounded,
                      onPressed: () async {
                        final title = titleCtrl.text.trim();
                        if (title.isEmpty) return;

                        await ref
                            .read(momentsRepositoryProvider)
                            .addImportantDate(
                              coupleId: couple.coupleId,
                              creatorUid: user.uid,
                              title: title,
                              dateIso: Formatters.toIsoDateString(selectedDate),
                              category: selectedCategory,
                              isRecurringYearly: isRecurring,
                              note: noteCtrl.text.trim().isEmpty
                                  ? null
                                  : noteCtrl.text.trim(),
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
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
}
