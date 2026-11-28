import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/services/ota_update_service.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../../location/data/location_repository.dart';
import '../../location/domain/location_models.dart';
import '../../location/presentation/place_picker_dialog.dart';
import '../../moments/data/moments_repository.dart';
import '../../moments/presentation/relationship_date_picker.dart';

/// Layar "Pengaturan" (Tab Akun) persis sesuai Screenshot 1 & 2 desain Lovable UI v1:
/// - Judul "Pengaturan"
/// - Kartu Hero Pasangan dengan pita gradien atas Biru-ke-Pink, avatar bertumpuk (`R` Biru & `N` Pink),
///   status `• Terhubung eksklusif` hijau, dan kotak gradien `KODE PAIRING` dengan tombol Salin & Bagikan.
/// - Seksi `Privasi lokasi`: `Bagikan lokasi`, `Mode kejutan`, dan `Riwayat 24 jam`.
/// - Seksi `Tempat (geofencing)` + `+ Tambah`: `Rumah`, `Kampus`, `Kantor`.
/// - Seksi `Notifikasi`: `Pengingat hari penting` (`H-7, H-1, dan Hari H`) dengan switch Pink.
/// - Tombol kapsul `Putuskan pasangan` / Keluar dan footer `Us v1.0 • Ringan, tanpa iklan`.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _surpriseMode = false;
  bool _history24h = true;
  bool _importantDateReminder = true;
  bool _geofenceAlerts = true;

  @override
  void initState() {
    super.initState();
    _geofenceAlerts =
        ref.read(locationRepositoryProvider).isGeofenceAlertsEnabled;
  }

  IconData _iconFromName(String name) {
    switch (name) {
      case 'home':
        return Icons.home_rounded;
      case 'business':
      case 'work':
        return Icons.business_rounded;
      case 'school':
      case 'campus':
        return Icons.school_rounded;
      case 'apartment':
      case 'kost':
        return Icons.apartment_rounded;
      case 'favorite':
        return Icons.favorite_rounded;
      default:
        return Icons.place_rounded;
    }
  }

  String _nameFromIcon(IconData icon) {
    if (icon == Icons.home_rounded) return 'home';
    if (icon == Icons.business_rounded) return 'business';
    if (icon == Icons.school_rounded) return 'school';
    if (icon == Icons.apartment_rounded) return 'apartment';
    if (icon == Icons.favorite_rounded) return 'favorite';
    return 'place';
  }

  String _formatPairingDisplay(String raw) {
    final clean =
        raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase().padRight(6, '8');
    final six = clean.substring(0, 6);
    return '${six[0]} ${six[1]} ${six[2]}   ${six[3]} ${six[4]} ${six[5]}';
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).value;
    final couple = ref.watch(activeCoupleStreamProvider).value;
    final mySettings = ref.watch(myLocationSettingsStreamProvider).value;
    final savedPlaces = ref.watch(savedPlacesStreamProvider).value ?? const [];
    final authRepo = ref.watch(authAndCoupleRepositoryProvider);
    final otaRelease = ref.watch(latestOtaReleaseStreamProvider).value;

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final partnerName = couple?.partnerNameOf(user.uid) ?? 'Pasangan';
    final isConnected = couple != null && couple.memberUids.length >= 2;
    final isSharing = (mySettings?.sharingEnabled ?? true) && !_surpriseMode;

    final rawCode =
        authRepo.getLatestPendingInviteCodeSync(couple?.coupleId) ??
        couple?.coupleId ??
        '482916';
    final formattedPairingCode = _formatPairingDisplay(rawCode);

    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          children: [
            // 1. HEADER JUDUL: "Pengaturan"
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Pengaturan',
                  style: TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
                GestureDetector(
                  onTap: () => _showEditProfileDialog(context, ref, user, couple),
                  child: const Text(
                    'Ubah Profil',
                    style: TextStyle(
                      color: UsColors.primaryBlue,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 2. KARTU HERO PASANGAN + KODE PAIRING (Dengan Pita Gradien Atas Biru-ke-Pink)
            UsCard(
              showTopGradientBar: true,
              borderRadius: 26,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: () => _showEditProfileDialog(
                          context,
                          ref,
                          user,
                          couple,
                        ),
                        child: UsDualPartnerAvatar(
                          myName: user.displayName,
                          partnerName: partnerName,
                          myAvatarUrl: user.avatarUrl,
                          partnerAvatarUrl: couple?.partnerAvatarOf(user.uid),
                          isConnected: isConnected,
                          isMyColorBlue: user.isMale,
                          size: 52,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${user.displayName} & $partnerName',
                              style: const TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: UsColors.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  'Terhubung eksklusif',
                                  style: TextStyle(
                                    color: UsColors.success,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (couple != null)
                        IconButton(
                          tooltip: 'Atur Tanggal Jadian',
                          onPressed: () => pickAndSaveRelationshipDate(
                            context: context,
                            ref: ref,
                            couple: couple,
                            currentUid: user.uid,
                          ),
                          icon: const Icon(
                            Icons.calendar_month_outlined,
                            size: 22,
                            color: UsColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Kotak Gradien Pastel "STATUS / KODE PAIRING"
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFEEF4FF), Color(0xFFFDE8F1)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isConnected
                                    ? 'STATUS RUANG PASANGAN'
                                    : 'KODE PAIRING',
                                style: const TextStyle(
                                  color: UsColors.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.9,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ShaderMask(
                                shaderCallback: (bounds) =>
                                    UsColors.primaryActionGradient
                                        .createShader(bounds),
                                child: Text(
                                  isConnected
                                      ? 'Terhubung Eksklusif'
                                      : formattedPairingCode,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: isConnected ? 17.5 : 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: isConnected ? 0.2 : 1.6,
                                  ),
                                ),
                              ),
                              if (isConnected) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '${user.displayName} & $partnerName',
                                  style: const TextStyle(
                                    color: UsColors.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildCircleActionBtn(
                              icon: Icons.copy_rounded,
                              tooltip: isConnected
                                  ? 'Salin Info Pasangan'
                                  : 'Salin Kode Pairing',
                              onTap: () {
                                final textToCopy = isConnected
                                    ? 'Ruang Pasangan Us: ${user.displayName} & $partnerName (Terhubung)'
                                    : rawCode;
                                Clipboard.setData(
                                  ClipboardData(text: textToCopy),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isConnected
                                          ? 'Info pasangan disalin!'
                                          : 'Kode pairing disalin!',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 9),
                            _buildCircleActionBtn(
                              icon: Icons.share_outlined,
                              tooltip: isConnected
                                  ? 'Bagikan Status'
                                  : 'Bagikan Kode Pairing',
                              onTap: () async {
                                final textToShare = isConnected
                                    ? 'Kami resmi terhubung eksklusif di aplikasi Us! (${user.displayName} & $partnerName)'
                                    : 'Yuk gabung ke ruang berdua kita di aplikasi Us dengan kode pairing: $rawCode';
                                try {
                                  await SharePlus.instance.share(
                                    ShareParams(
                                      text: textToShare,
                                      subject: 'Ruang Pasangan Us',
                                    ),
                                  );
                                } catch (_) {
                                  Clipboard.setData(
                                    ClipboardData(text: textToShare),
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Pesan disalin ke papan klip!',
                                        ),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 3. SEKSI "Privasi lokasi"
            const Text(
              'Privasi lokasi',
              style: TextStyle(
                color: UsColors.textPrimary,
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),
            UsCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              borderRadius: 26,
              child: Column(
                children: [
                  _buildSwitchRow(
                    icon: Icons.location_on_outlined,
                    iconBg: UsColors.blueSurface,
                    iconColor: UsColors.primaryBlue,
                    title: 'Bagikan lokasi',
                    subtitle: 'Pasangan bisa melihat posisimu',
                    value: isSharing,
                    activeColor: UsColors.primaryBlue,
                    onChanged: (val) async {
                      setState(() {
                        if (val) _surpriseMode = false;
                      });
                      await ref
                          .read(locationRepositoryProvider)
                          .updateLocationSettings(
                            uid: user.uid,
                            coupleId: couple?.coupleId,
                            sharingEnabled: val,
                          );
                    },
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  _buildSwitchRow(
                    icon: Icons.card_giftcard_rounded,
                    iconBg: UsColors.pinkSurface,
                    iconColor: UsColors.primaryPink,
                    title: 'Mode kejutan',
                    subtitle: 'Sembunyikan lokasi sementara',
                    value: _surpriseMode,
                    activeColor: UsColors.primaryPink,
                    onChanged: (val) async {
                      setState(() => _surpriseMode = val);
                      await ref
                          .read(locationRepositoryProvider)
                          .updateLocationSettings(
                            uid: user.uid,
                            coupleId: couple?.coupleId,
                            sharingEnabled: !val,
                          );
                    },
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  _buildSwitchRow(
                    icon: Icons.history_rounded,
                    iconBg: UsColors.blueSurface,
                    iconColor: UsColors.primaryBlue,
                    title: 'Riwayat 24 jam',
                    subtitle: 'Matikan untuk hemat penyimpanan',
                    value: _history24h,
                    activeColor: UsColors.primaryBlue,
                    onChanged: (val) => setState(() => _history24h = val),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 4. SEKSI "Tempat (geofencing)" + "+ Tambah"
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Tempat (geofencing)',
                  style: TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                GestureDetector(
                  onTap: () => _showAddPlaceDialog(context),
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
            const SizedBox(height: 12),
            UsCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              borderRadius: 26,
              child: savedPlaces.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24, horizontal: 8),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.add_location_alt_outlined,
                              color: UsColors.textMuted,
                              size: 36,
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Belum ada tempat tersimpan.\nKetuk "+ Tambah" untuk mendaftarkan Rumah, Kost, atau Kantor.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: UsColors.textSecondary,
                                fontSize: 13.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      children: savedPlaces.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final place = entry.value;
                        return Column(
                          children: [
                            InkWell(
                              onTap: () => _showEditPlaceDialog(context, place),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 13),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: const BoxDecoration(
                                        color: UsColors.blueSurface,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        _iconFromName(place.iconName),
                                        color: UsColors.primaryBlue,
                                        size: 21,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            place.name,
                                            style: const TextStyle(
                                              color: UsColors.textPrimary,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            'Radius ${place.radiusMeters} m • geofence aktif',
                                            style: const TextStyle(
                                              color: UsColors.textSecondary,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: UsColors.textMuted,
                                      size: 22,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (idx < savedPlaces.length - 1)
                              const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          ],
                        );
                      }).toList(),
                    ),
            ),
            const SizedBox(height: 24),

            // 5. SEKSI "Notifikasi"
            const Text(
              'Notifikasi',
              style: TextStyle(
                color: UsColors.textPrimary,
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),
            UsCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              borderRadius: 26,
              child: Column(
                children: [
                  _buildSwitchRow(
                    icon: Icons.notifications_none_rounded,
                    iconBg: UsColors.pinkSurface,
                    iconColor: UsColors.primaryPink,
                    title: 'Pengingat hari penting',
                    subtitle: 'H-7, H-1, dan Hari H',
                    value: _importantDateReminder,
                    activeColor: UsColors.primaryPink,
                    onChanged: (val) async {
                      setState(() => _importantDateReminder = val);
                      if (val) {
                        await LocalReminderService.requestPermissions();
                      }
                    },
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  _buildSwitchRow(
                    icon: Icons.location_on_outlined,
                    iconBg: UsColors.blueSurface,
                    iconColor: UsColors.primaryBlue,
                    title: 'Notifikasi kedatangan & tempat',
                    subtitle: 'Kabari saat sampai/meninggalkan Kost, Kampus',
                    value: _geofenceAlerts,
                    activeColor: UsColors.primaryBlue,
                    onChanged: (val) async {
                      setState(() => _geofenceAlerts = val);
                      await ref
                          .read(locationRepositoryProvider)
                          .setGeofenceAlertsEnabled(val);
                      if (val) {
                        await LocalReminderService.requestPermissions();
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 5B. SEKSI "Pembaruan Aplikasi (OTA Direct Update)"
            const Text(
              'Pembaruan aplikasi',
              style: TextStyle(
                color: UsColors.textPrimary,
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),
            _buildOtaUpdateCard(
              context: context,
              user: user,
              couple: couple,
              otaRelease: otaRelease,
            ),
            const SizedBox(height: 24),

            // 6. TOMBOL PUTUSKAN PASANGAN (Jika Terhubung) & KELUAR DARI AKUN
            if (couple != null && couple.isActive) ...[
              GestureDetector(
                onTap: () =>
                    _confirmDisconnectCouple(context, authRepo, user, couple),
                child: Container(
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: const Color(0xFFFBCFE8),
                      width: 1.4,
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.heart_broken_outlined,
                        size: 20,
                        color: UsColors.danger,
                      ),
                      SizedBox(width: 9),
                      Text(
                        'Putuskan pasangan',
                        style: TextStyle(
                          color: UsColors.danger,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            GestureDetector(
              onTap: () => _confirmSignOut(context, authRepo),
              child: Container(
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.logout_rounded,
                      size: 20,
                      color: UsColors.textSecondary,
                    ),
                    SizedBox(width: 9),
                    Text(
                      'Keluar dari akun',
                      style: TextStyle(
                        color: UsColors.textSecondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Center(
              child: Text(
                'Us v${OtaUpdateService.currentVersionName} • Ringan, tanpa iklan',
                style: TextStyle(
                  color: UsColors.textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOtaUpdateCard({
    required BuildContext context,
    required UserProfile user,
    required CoupleSpace? couple,
    required OtaReleaseInfo? otaRelease,
  }) {
    final hasNewUpdate = otaRelease != null &&
        otaRelease.isNewerThan(
          OtaUpdateService.currentBuildNumber,
          OtaUpdateService.currentVersionName,
        );
    final hasAnyCloudUrl =
        otaRelease != null && otaRelease.apkDownloadUrl.trim().isNotEmpty;

    return UsCard(
      padding: const EdgeInsets.all(18),
      borderRadius: 26,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: hasNewUpdate
                      ? const Color(0xFFDCFCE7)
                      : UsColors.blueSurface,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  hasNewUpdate
                      ? Icons.system_update_rounded
                      : Icons.verified_rounded,
                  color: hasNewUpdate
                      ? const Color(0xFF16A34A)
                      : UsColors.primaryBlue,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasNewUpdate
                          ? 'Versi Baru Tersedia (v${otaRelease.versionText})'
                          : 'Versi Saat Ini: v${OtaUpdateService.currentVersionName} (Build ${OtaUpdateService.currentBuildNumber})',
                      style: const TextStyle(
                        color: UsColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hasNewUpdate
                          ? 'Ketuk tombol di bawah untuk memperbarui langsung tanpa install ulang.'
                          : 'Update langsung di dalam aplikasi tanpa kehilangan login & izin.',
                      style: const TextStyle(
                        color: UsColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (hasAnyCloudUrl) ...[
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () => _startInAppOtaDownload(
                context,
                otaRelease.apkDownloadUrl,
                otaRelease.versionText,
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: hasNewUpdate
                    ? const Color(0xFF16A34A)
                    : UsColors.primaryBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.downloading_rounded, size: 20),
              label: Text(
                hasNewUpdate
                    ? 'Perbarui Langsung ke v${otaRelease.versionText}'
                    : 'Unduh & Pasang Ulang v${otaRelease.versionText}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _showOtaLinkDialog(
              context: context,
              user: user,
              couple: couple,
              existingRelease: otaRelease,
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: UsColors.textPrimary,
              side: const BorderSide(color: Color(0xFFE2E8F0)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.cloud_upload_outlined, size: 19),
            label: const Text(
              'Kirim / Pasang Link Update APK (Untuk Berdua)',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _startInAppOtaDownload(
    BuildContext context,
    String apkUrl,
    String versionLabel,
  ) async {
    double progress = 0.0;
    String statusText = 'Menyiapkan pengunduhan...';
    String? pendingFilePath;
    StateSetter? dialogSetState;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            dialogSetState = setDialogState;
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Text(
                'Memperbarui ke v$versionLabel',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: progress > 0 && progress <= 1.0 ? progress : null,
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: UsColors.primaryBlue,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    statusText,
                    style: const TextStyle(
                      fontSize: 13,
                      color: UsColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (pendingFilePath != null) ...[
                    const SizedBox(height: 14),
                    ElevatedButton(
                      onPressed: () async {
                        final svc = ref.read(otaUpdateServiceProvider);
                        final res = await svc.triggerNativeInstall(
                          pendingFilePath!,
                        );
                        if (res == 'STARTED' && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Lanjutkan Pasang Update'),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );

    try {
      final svc = ref.read(otaUpdateServiceProvider);
      final targetPath = '${Directory.systemTemp.path}/Us-App-Update.apk';
      final result = await svc.downloadAndInstallApk(
        apkUrl: apkUrl,
        onProgress: (p, text) {
          dialogSetState?.call(() {
            progress = p;
            statusText = text;
          });
        },
      );
      if (result == 'NEED_PERMISSION') {
        dialogSetState?.call(() {
          pendingFilePath = targetPath;
          statusText =
              'Izinkan "Instal aplikasi tidak dikenal" yang baru terbuka, lalu ketuk tombol di bawah untuk menyelesaikan update.';
        });
      } else {
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengunduh pembaruan: $e'),
            backgroundColor: UsColors.danger,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  Future<void> _showOtaLinkDialog({
    required BuildContext context,
    required UserProfile user,
    required CoupleSpace? couple,
    required OtaReleaseInfo? existingRelease,
  }) async {
    final urlCtrl = TextEditingController(
      text: (existingRelease?.apkDownloadUrl.trim().isNotEmpty ?? false)
          ? existingRelease!.apkDownloadUrl
          : OtaUpdateService.githubLatestApkDownloadUrl,
    );
    final verCtrl = TextEditingController(
      text: existingRelease != null
          ? '${existingRelease.versionText}+${existingRelease.buildNumber + 1}'
          : '${OtaUpdateService.currentVersionName}+${OtaUpdateService.currentBuildNumber + 1}',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text(
            'Pembaruan Aplikasi (OTA)',
            style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Masukkan link file APK (Google Drive / GitHub Release / Dropbox / Direct URL). Link ini akan otomatis muncul di HP Anda dan HP pasangan untuk di-update langsung dalam 1 ketukan tanpa install ulang.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: UsColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: verCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nomor Versi Baru (contoh: 1.0.8+9)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: urlCtrl,
                  decoration: InputDecoration(
                    labelText: 'Link Unduhan APK (Google Drive / Direct)',
                    hintText: 'https://drive.google.com/file/d/.../view',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            if (couple != null)
              OutlinedButton(
                onPressed: () async {
                  final rawUrl = urlCtrl.text.trim();
                  if (rawUrl.isEmpty) return;
                  final rawVer = verCtrl.text.trim();
                  final parts = rawVer.split('+');
                  final vName = parts.first.trim();
                  final bNum = parts.length > 1
                      ? (int.tryParse(parts[1].trim()) ??
                            (OtaUpdateService.currentBuildNumber + 1))
                      : (OtaUpdateService.currentBuildNumber + 1);
                  try {
                    await ref
                        .read(otaUpdateServiceProvider)
                        .publishOtaRelease(
                          coupleId: couple.coupleId,
                          creatorUid: user.uid,
                          versionName: vName,
                          buildNumber: bNum,
                          apkUrl: rawUrl,
                        );
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Link update berhasil dikirim ke HP Anda & pasangan!',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                },
                child: const Text('Kirim ke Pasangan'),
              ),
            ElevatedButton(
              onPressed: () {
                final rawUrl = urlCtrl.text.trim();
                if (rawUrl.isEmpty) return;
                final rawVer = verCtrl.text.trim();
                Navigator.pop(ctx);
                _startInAppOtaDownload(context, rawUrl, rawVer);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: UsColors.primaryBlue,
                foregroundColor: Colors.white,
              ),
              child: const Text('Update HP Ini'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCircleActionBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Icon(
            icon,
            size: 19,
            color: UsColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildSwitchRow({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required Color activeColor,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: iconBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 21),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: UsColors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: UsColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: activeColor,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Future<void> _showAddPlaceDialog(BuildContext context) async {
    final user = ref.read(currentUserStreamProvider).value;
    final couple = ref.read(activeCoupleStreamProvider).value;
    if (user == null || couple == null) return;

    final myLoc = ref.read(myLocationStreamProvider).value;
    final initialPos = myLoc != null
        ? LatLng(myLoc.latitude, myLoc.longitude)
        : null;

    final result = await PlacePickerDialog.show(
      context,
      initialName: '',
      initialPosition: initialPos,
      initialRadius: 150,
      initialIcon: Icons.place_rounded,
    );

    if (result != null) {
      final locRepo = ref.read(locationRepositoryProvider);
      final newPlace = SavedPlace(
        id: const Uuid().v4(),
        name: result.name,
        latitude: result.latitude,
        longitude: result.longitude,
        radiusMeters: result.radiusMeters,
        iconName: _nameFromIcon(result.icon),
        createdByUid: user.uid,
        createdAt: DateTime.now(),
      );
      await locRepo.saveSavedPlace(
        coupleId: couple.coupleId,
        place: newPlace,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Tempat "${result.name}" berhasil ditambahkan ke zona geofencing.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _showEditPlaceDialog(
    BuildContext context,
    SavedPlace place,
  ) async {
    final couple = ref.read(activeCoupleStreamProvider).value;
    if (couple == null) return;

    // Tampilkan opsi edit atau hapus tempat
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        decoration: const BoxDecoration(
          color: UsColors.whiteSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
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
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              place.name,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: UsColors.textPrimary,
              ),
            ),
            Text(
              'Radius ${place.radiusMeters} m',
              style: const TextStyle(
                fontSize: 13,
                color: UsColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(
                Icons.edit_location_alt_rounded,
                color: UsColors.primaryBlue,
              ),
              title: const Text(
                'Ubah Lokasi atau Radius',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              contentPadding: EdgeInsets.zero,
              onTap: () => Navigator.of(ctx).pop('edit'),
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: UsColors.danger,
              ),
              title: const Text(
                'Hapus Tempat Ini',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: UsColors.danger,
                ),
              ),
              contentPadding: EdgeInsets.zero,
              onTap: () => Navigator.of(ctx).pop('delete'),
            ),
          ],
        ),
      ),
    );

    if (action == 'edit' && context.mounted) {
      final result = await PlacePickerDialog.show(
        context,
        initialName: place.name,
        initialPosition: LatLng(place.latitude, place.longitude),
        initialRadius: place.radiusMeters,
        initialIcon: _iconFromName(place.iconName),
      );

      if (result != null) {
        final locRepo = ref.read(locationRepositoryProvider);
        final updated = place.copyWith(
          name: result.name,
          latitude: result.latitude,
          longitude: result.longitude,
          radiusMeters: result.radiusMeters,
          iconName: _nameFromIcon(result.icon),
        );
        await locRepo.saveSavedPlace(
          coupleId: couple.coupleId,
          place: updated,
        );
      }
    } else if (action == 'delete' && context.mounted) {
      final locRepo = ref.read(locationRepositoryProvider);
      await locRepo.deleteSavedPlace(
        coupleId: couple.coupleId,
        placeId: place.id,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Tempat "${place.name}" telah dihapus.'),
          ),
        );
      }
    }
  }

  Future<void> _confirmDisconnectCouple(
    BuildContext context,
    AuthAndCoupleRepository authRepo,
    UserProfile user,
    CoupleSpace couple,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: UsColors.whiteSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text(
          'Putuskan Ruang Pasangan',
          style: TextStyle(fontWeight: FontWeight.w800, color: UsColors.danger),
        ),
        content: const Text(
          'Apakah Anda yakin ingin memutuskan hubungan ruang pasangan ini?\n\n'
          'Koneksi eksklusif dengan pasangan akan dihentikan dan Anda berdua dapat menghubungkan pasangan kembali menggunakan kode pairing baru.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: UsColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Putuskan'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await LocalReminderService.cancelOngoingDistanceNotification();
      await authRepo.disconnectCoupleSpace(
        currentUser: user,
        coupleId: couple.coupleId,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ruang pasangan telah diputuskan.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    AuthAndCoupleRepository authRepo,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: UsColors.whiteSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text(
          'Keluar dari Akun',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Apakah Anda yakin ingin keluar dari sesi akun ini di perangkat ini?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: UsColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await LocalReminderService.cancelOngoingDistanceNotification();
      await authRepo.signOut();
    }
  }

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile user,
    CoupleSpace? couple,
  ) async {
    final nameCtrl = TextEditingController(text: user.displayName);
    final urlCtrl = TextEditingController(text: user.avatarUrl ?? '');
    String? selectedAvatar = user.avatarUrl;
    bool clearAvatar = false;
    bool isMale = user.isMale;

    final presetEmojis = [
      '👦🏻',
      '👧🏻',
      '🐱',
      '🐰',
      '🐼',
      '🐻',
      '🐶',
      '🦊',
      '🌸',
      '☕',
      '✨',
      '🧸',
    ];

    final presetPhotos = [
      (
        'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&fit=crop',
        'Wanita 1',
      ),
      (
        'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&fit=crop',
        'Pria 1',
      ),
      (
        'https://images.unsplash.com/photo-1494790108377-be9c29b29330?w=200&fit=crop',
        'Wanita 2',
      ),
      (
        'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=200&fit=crop',
        'Pria 2',
      ),
      ('https://api.dicebear.com/7.x/adventurer/png?seed=UsBlue', 'Avatar 1'),
      ('https://api.dicebear.com/7.x/adventurer/png?seed=UsPink', 'Avatar 2'),
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final initial = nameCtrl.text.trim().isNotEmpty
              ? nameCtrl.text.trim()[0].toUpperCase()
              : (user.displayName.isNotEmpty
                    ? user.displayName[0].toUpperCase()
                    : 'U');

          return Container(
            decoration: const BoxDecoration(
              color: UsColors.whiteSurface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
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
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Ubah Profil & Foto Akun',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: UsColors.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: UsPinAvatar(
                      letter: initial,
                      avatarUrl: clearAvatar ? null : selectedAvatar,
                      isBlue: isMale,
                      width: 78,
                      showFace: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Tombol Unggah Foto dari Perangkat (Galeri & Kamera)
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: UsColors.primaryBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () async {
                            try {
                              final picker = ImagePicker();
                              final file = await picker.pickImage(
                                source: ImageSource.gallery,
                                maxWidth: 512,
                                maxHeight: 512,
                                imageQuality: 85,
                              );
                              if (file != null) {
                                final bytes = await file.readAsBytes();
                                final b64 =
                                    'data:image/jpeg;base64,${base64Encode(bytes)}';
                                setModalState(() {
                                  clearAvatar = false;
                                  selectedAvatar = b64;
                                  urlCtrl.clear();
                                });
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal membuka galeri: $e'),
                                  ),
                                );
                              }
                            }
                          },
                          icon: const Icon(Icons.photo_library_rounded, size: 18),
                          label: const Text(
                            'Pilih dari Galeri',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: UsColors.textPrimary,
                            side: const BorderSide(
                              color: Color(0xFFCBD5E1),
                              width: 1.2,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: () async {
                            try {
                              final picker = ImagePicker();
                              final file = await picker.pickImage(
                                source: ImageSource.camera,
                                maxWidth: 512,
                                maxHeight: 512,
                                imageQuality: 85,
                              );
                              if (file != null) {
                                final bytes = await file.readAsBytes();
                                final b64 =
                                    'data:image/jpeg;base64,${base64Encode(bytes)}';
                                setModalState(() {
                                  clearAvatar = false;
                                  selectedAvatar = b64;
                                  urlCtrl.clear();
                                });
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal membuka kamera: $e'),
                                  ),
                                );
                              }
                            }
                          },
                          icon: const Icon(Icons.camera_alt_rounded, size: 18),
                          label: const Text(
                            'Kamera',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton.icon(
                      onPressed: () {
                        setModalState(() {
                          clearAvatar = true;
                          selectedAvatar = null;
                          urlCtrl.clear();
                        });
                      },
                      icon: const Icon(
                        Icons.refresh_rounded,
                        size: 16,
                        color: UsColors.textSecondary,
                      ),
                      label: const Text(
                        'Reset ke Inisial Huruf',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: UsColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Nama Panggilan',
                      hintText: 'Nama panggilan kamu',
                      prefixIcon: const Icon(Icons.person_outline_rounded),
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
                  const SizedBox(height: 14),
                  const Text(
                    'Warna & Identitas Pin:',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: UsColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            setModalState(() {
                              isMale = true;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: isMale
                                  ? const Color(0xFFEFF6FF)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isMale
                                    ? UsColors.primaryBlue
                                    : const Color(0xFFE2E8F0),
                                width: isMale ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(
                                    color: UsColors.primaryBlue,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Pria (Biru)',
                                  style: TextStyle(
                                    color: isMale
                                        ? UsColors.primaryBlue
                                        : UsColors.textSecondary,
                                    fontWeight: isMale
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            setModalState(() {
                              isMale = false;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: !isMale
                                  ? const Color(0xFFFDF2F8)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: !isMale
                                    ? UsColors.primaryPink
                                    : const Color(0xFFE2E8F0),
                                width: !isMale ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(
                                    color: UsColors.primaryPink,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Wanita (Pink)',
                                  style: TextStyle(
                                    color: !isMale
                                        ? UsColors.primaryPink
                                        : UsColors.textSecondary,
                                    fontWeight: !isMale
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Pilih Avatar / Emoji Lucu:',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: UsColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presetEmojis.map((emoji) {
                      final isSelected =
                          !clearAvatar && selectedAvatar == 'emoji:$emoji';
                      return InkWell(
                        onTap: () {
                          setModalState(() {
                            clearAvatar = false;
                            selectedAvatar = 'emoji:$emoji';
                            urlCtrl.clear();
                          });
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFE0E7FF)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? UsColors.primaryBlue
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Atau Masukkan URL Foto Profil:',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: UsColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: urlCtrl,
                    onChanged: (val) {
                      setModalState(() {
                        if (val.trim().isNotEmpty) {
                          clearAvatar = false;
                          selectedAvatar = val.trim();
                        }
                      });
                    },
                    decoration: InputDecoration(
                      labelText: 'URL Gambar (https://...)',
                      hintText: 'https://images.unsplash.com/...',
                      prefixIcon: const Icon(Icons.link_rounded),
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
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: presetPhotos.map((photo) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () {
                              setModalState(() {
                                clearAvatar = false;
                                selectedAvatar = photo.$1;
                                urlCtrl.text = photo.$1;
                              });
                            },
                            child: Text(
                              photo.$2,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 22),
                  UsGradientButton(
                    label: 'Simpan Perubahan',
                    icon: Icons.check_circle_rounded,
                    onPressed: () async {
                      final newName = nameCtrl.text.trim();
                      if (newName.isEmpty) return;
                      await ref
                          .read(authAndCoupleRepositoryProvider)
                          .updateProfile(
                            uid: user.uid,
                            displayName: newName,
                            avatarUrl: clearAvatar ? null : selectedAvatar,
                            clearAvatar: clearAvatar,
                            gender: isMale ? 'pria' : 'wanita',
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
