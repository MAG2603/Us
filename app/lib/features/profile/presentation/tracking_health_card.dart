import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../location/data/location_repository.dart';
import '../../moments/data/moments_repository.dart';

/// Kartu diagnostik "Kesehatan Pelacakan" pada tab Akun (Pengaturan).
/// Menampilkan status real-time setiap izin penting (Lokasi, Latar Belakang, GPS,
/// Optimasi Baterai, Notifikasi) agar langsung terlihat jika ada izin yang mati.
class TrackingHealthCard extends ConsumerStatefulWidget {
  const TrackingHealthCard({super.key});

  @override
  ConsumerState<TrackingHealthCard> createState() => _TrackingHealthCardState();
}

class _TrackingHealthCardState extends ConsumerState<TrackingHealthCard> {
  TrackingHealthStatus? _status;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    final res = await ref.read(locationRepositoryProvider).getTrackingHealthStatus();
    if (mounted) {
      setState(() {
        _status = res;
        _isLoading = false;
      });
    }
  }

  Widget _buildRow({
    required String label,
    required bool isOk,
    String? fixLabel,
    VoidCallback? onFix,
  }) {
    final color = isOk ? const Color(0xFF16A34A) : const Color(0xFFD97706);
    final bg = isOk ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(
              isOk ? Icons.check_rounded : Icons.priority_high_rounded,
              size: 15,
              color: color,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: UsColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (!isOk && fixLabel != null && onFix != null)
            TextButton(
              onPressed: onFix,
              style: TextButton.styleFrom(
                foregroundColor: UsColors.primaryBlue,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                fixLabel,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            )
          else
            Text(
              isOk ? 'Aktif' : 'Perlu cek',
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = _status;
    if (st == null) return const SizedBox.shrink();

    final repo = ref.read(locationRepositoryProvider);
    final allOk = st.allHealthy;

    return UsCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
      borderRadius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                allOk ? Icons.verified_user_rounded : Icons.health_and_safety_rounded,
                color: allOk ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  allOk
                      ? 'Pelacakan siap 24/7'
                      : 'Beberapa izin perlu diaktifkan',
                  style: const TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Periksa ulang',
                onPressed: _isLoading ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded, size: 19),
                color: UsColors.textSecondary,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const Divider(height: 12, color: Color(0xFFF1F5F9)),
          _buildRow(
            label: 'GPS perangkat',
            isOk: st.isGpsEnabled,
            fixLabel: 'Aktifkan',
            onFix: () async {
              await Geolocator.openLocationSettings();
              await _refresh();
            },
          ),
          _buildRow(
            label: 'Izin lokasi presisi',
            isOk: st.hasLocationPermission,
            fixLabel: 'Izinkan',
            onFix: () async {
              await repo.requestDevicePermission();
              await _refresh();
            },
          ),
          _buildRow(
            label: 'Izin latar belakang (Selalu)',
            isOk: st.hasBackgroundLocationPermission,
            fixLabel: 'Atur',
            onFix: () async {
              await Geolocator.openAppSettings();
              await _refresh();
            },
          ),
          _buildRow(
            label: 'Abaikan optimasi baterai',
            isOk: st.isBatteryOptimizationIgnored,
            fixLabel: 'Izinkan',
            onFix: () async {
              await repo.requestIgnoreBatteryOptimizations();
              await Future<void>.delayed(const Duration(milliseconds: 500));
              await _refresh();
            },
          ),
          _buildRow(
            label: 'Izin notifikasi',
            isOk: st.hasNotificationPermission,
            fixLabel: 'Izinkan',
            onFix: () async {
              await LocalReminderService.requestPermissions();
              await _refresh();
            },
          ),
        ],
      ),
    );
  }
}
