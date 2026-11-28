import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/us_colors.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../data/location_repository.dart';
import '../domain/location_models.dart';
import 'in_app_street_view_screen.dart';

/// Provider riwayat singgah lokasi 24 jam pasangan
final partner24hStayHistoryStreamProvider =
    StreamProvider.autoDispose<List<LocationStay>>((ref) {
  final user = ref.watch(currentUserStreamProvider).value;
  final couple = ref.watch(activeCoupleStreamProvider).value;
  if (user == null || couple == null || couple.memberUids.length < 2) {
    return Stream.value(const []);
  }
  final partnerUid = couple.memberUids.firstWhere(
    (u) => u != user.uid,
    orElse: () => '',
  );
  if (partnerUid.isEmpty) return Stream.value(const []);

  final locRepo = ref.watch(locationRepositoryProvider);
  return locRepo.watch24hStayHistory(
    coupleId: couple.coupleId,
    uid: partnerUid,
  );
});

/// Halaman "Riwayat Lokasi" 24 jam persis sesuai desain Love8 (`media_1794290604662_a7c2fc3b.jpg`):
/// - Top bar: tombol `<` kembali, judul "Lokasi", ikon bantuan & filter di kanan
/// - Subjudul: "Riwayat Lokasi" besar dengan tombol filter funnel di kanan
/// - Banner tanggal ungu lembut: `• 10 Nov Hari ini`, `• 09 Nov Kemarin`
/// - Vertical Timeline: jam kedatangan di kiri (`00.00`, `08.36`) dengan garis penghubung
/// - Kartu putih elegan: pin `📍 tinggal` (atau nama tempat), alamat lengkap, jam rentang & total durasi `🕒 00:00-13:00 | 13h`
class LocationHistoryScreen extends ConsumerStatefulWidget {
  final String partnerName;
  final String? partnerAvatarUrl;

  const LocationHistoryScreen({
    super.key,
    required this.partnerName,
    this.partnerAvatarUrl,
  });

  static Future<void> open(
    BuildContext context, {
    required String partnerName,
    String? partnerAvatarUrl,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocationHistoryScreen(
          partnerName: partnerName,
          partnerAvatarUrl: partnerAvatarUrl,
        ),
      ),
    );
  }

  @override
  ConsumerState<LocationHistoryScreen> createState() =>
      _LocationHistoryScreenState();
}

class _LocationHistoryScreenState extends ConsumerState<LocationHistoryScreen> {
  @override
  Widget build(BuildContext context) {
    final historyAsync = ref.watch(partner24hStayHistoryStreamProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Color(0xFF0F172A),
            size: 20,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Lokasi',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Info',
            icon: const Icon(
              Icons.headset_mic_outlined,
              color: Color(0xFF475569),
              size: 22,
            ),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Riwayat mencatat tempat singgah 24 jam terakhir secara otomatis & hemat database.',
                  ),
                  duration: Duration(seconds: 3),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Tampilan Peta',
            icon: const Icon(
              Icons.map_outlined,
              color: Color(0xFF475569),
              size: 22,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: historyAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: UsColors.primaryPink),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Gagal memuat riwayat lokasi: $err',
              textAlign: TextAlign.center,
              style: const TextStyle(color: UsColors.textMuted),
            ),
          ),
        ),
        data: (stays) {
          // Filter hanya dalam 24 jam terakhir
          final cutoff = DateTime.now().subtract(const Duration(hours: 24));
          final validStays = stays
              .where((s) => s.arrivedAt.isAfter(cutoff) || s.isOngoing)
              .toList();

          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              // Header Besar "Riwayat Lokasi"
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Riwayat Lokasi',
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '24 jam terakhir • ${widget.partnerName}',
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: IconButton(
                          icon: const Icon(
                            Icons.tune_rounded,
                            color: Color(0xFF334155),
                            size: 20,
                          ),
                          tooltip: 'Filter Riwayat',
                          onPressed: () {
                            _showFilterSheet(context);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              if (validStays.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: UsColors.primaryPink.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.location_history_rounded,
                              color: UsColors.primaryPink,
                              size: 34,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Belum Ada Riwayat Singgah',
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Riwayat tempat yang dikunjungi ${widget.partnerName} dalam 24 jam terakhir akan otomatis dicatat rapi di sini.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 13.5,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                ..._buildGroupedTimelineSlivers(validStays),

              // Ruang ekstra di bawah
              const SliverToBoxAdapter(
                child: SizedBox(height: 36),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Mengelompokkan riwayat singgah berdasarkan tanggal persis seperti Love8
  List<Widget> _buildGroupedTimelineSlivers(List<LocationStay> stays) {
    // Kelompokkan berdasarkan tanggal YYYY-MM-DD
    final Map<String, List<LocationStay>> grouped = {};
    for (final stay in stays) {
      final key =
          '${stay.arrivedAt.year}-${stay.arrivedAt.month.toString().padLeft(2, '0')}-${stay.arrivedAt.day.toString().padLeft(2, '0')}';
      grouped.putIfAbsent(key, () => []).add(stay);
    }

    final slivers = <Widget>[];

    grouped.forEach((dateKey, dayStays) {
      final firstStayDate = dayStays.first.arrivedAt;
      final dateLabel = _formatDateHeader(firstStayDate);

      // 1. Banner Tanggal Ungu Lembut Love8
      slivers.add(
        SliverToBoxAdapter(
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F0FB), // Ungu muda lembut khas Love8
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: Color(0xFF6366F1),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  dateLabel,
                  style: const TextStyle(
                    color: Color(0xFF4F46E5),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // 2. Daftar Item Timeline pada Tanggal Tersebut
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final stay = dayStays[index];
                final isLast = index == dayStays.length - 1;
                return _buildTimelineItem(stay, isLast: isLast);
              },
              childCount: dayStays.length,
            ),
          ),
        ),
      );
    });

    return slivers;
  }

  /// Format header tanggal sesuai gaya Love8: "10 Nov Hari ini", "09 Nov Kemarin", atau "08 Nov"
  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;

    final months = [
      '',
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
    final monthStr = months[date.month];
    final baseStr = '${date.day} $monthStr';

    if (diff == 0) {
      return '$baseStr Hari ini';
    } else if (diff == 1) {
      return '$baseStr Kemarin';
    } else {
      return baseStr;
    }
  }

  /// Membangun satu baris timeline lengkap dengan jam di kiri & kartu putih di kanan
  Widget _buildTimelineItem(LocationStay stay, {required bool isLast}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Sisi Kiri: Waktu Kedatangan & Garis Vertikal Timeline
          SizedBox(
            width: 48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                Text(
                  stay.arrivalTimeFormatted,
                  style: const TextStyle(
                    color: Color(0xFF1E293B),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Center(
                    child: Container(
                      width: 1.5,
                      color: isLast
                          ? Colors.transparent
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Sisi Kanan: Kartu Putih Elegan Khas Love8
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GestureDetector(
                onTap: () {
                  // Buka Street View 360 lokasi singgah tersebut
                  InAppStreetViewScreen.open(
                    context,
                    latitude: stay.latitude,
                    longitude: stay.longitude,
                    title: 'Singgah ${stay.placeName}',
                    placeName: stay.fullAddress,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.035),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Kartu: Pin Hitam + Status "tinggal" / Nama Tempat
                      Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            decoration: const BoxDecoration(
                              color: Color(0xFF0F172A), // Pin hitam bulat khas Love8
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.location_on_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              stay.placeName,
                              style: const TextStyle(
                                color: Color(0xFF0F172A),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (stay.isOngoing)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCFCE7),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 7,
                                    color: Color(0xFF16A34A),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Sekarang',
                                    style: TextStyle(
                                      color: Color(0xFF15803D),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Alamat Lengkap Sesuai Love8
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: Colors.transparent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFF94A3B8),
                                width: 1.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              stay.fullAddress,
                              style: const TextStyle(
                                color: Color(0xFF475569),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Jam Rentang & Total Durasi
                      Row(
                        children: [
                          const Icon(
                            Icons.access_time_filled_rounded,
                            size: 13,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            stay.formattedTimeRange,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showFilterSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Filter Riwayat',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history_rounded, color: UsColors.primaryPink),
                  title: const Text('Semua Riwayat (24 Jam)'),
                  trailing: const Icon(Icons.check_rounded, color: UsColors.primaryPink),
                  onTap: () => Navigator.pop(ctx),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.delete_sweep_outlined, color: Color(0xFF64748B)),
                  title: const Text('Pembersihan Otomatis'),
                  subtitle: const Text('Data lebih dari 24 jam otomatis dihapus untuk hemat database'),
                  onTap: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
