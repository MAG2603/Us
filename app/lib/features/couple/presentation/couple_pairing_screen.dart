import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/widgets/ota_update_banner.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';
import '../../auth/domain/user_and_couple_models.dart';
import '../../location/data/location_repository.dart';
import '../../moments/data/moments_repository.dart';
import '../../moments/domain/important_date_model.dart';
import 'restore_couple_banner.dart';

/// Layar Onboarding 2 Langkah sesuai desain Lovable UI v1 dengan ukuran proporsional & tegas:
/// - Langkah 1 dari 2 (`media_1794074662856_419a814a.jpg`): **`Hubungkan pasangan`**
///   - Segmented Toggle: `Kode saya` | `Masukkan kode`
///   - Ilustrasi koneksi avatar `R` (Biru) — `♥` — `?` (Lingkaran pink garis putus-putus)
///   - 6 kotak digit kode pairing berukuran tegas (3 kotak awal biru lembut, 3 kotak akhir pink lembut)
///   - Tombol `Salin` & `Bagikan`, indikator `• Menunggu pasangan terhubung...`, dan tombol gradien `Lanjut`.
/// - Langkah 2 dari 2 (`media_1794074662845_40ce7822.jpg`): **`Izin akses`**
///   - Ikon perisai gradien Biru-ke-Pink + `Hampir selesai!`
///   - Kartu `Akses lokasi` (`Selalu izinkan` / `Saat aplikasi dipakai`)
///   - Kartu `Notifikasi` (`Pengingat H-7, H-1, Hari H & geofence`)
///   - Tombol gradien `Izinkan & Masuk`.
class CouplePairingScreen extends ConsumerStatefulWidget {
  const CouplePairingScreen({super.key});

  @override
  ConsumerState<CouplePairingScreen> createState() =>
      _CouplePairingScreenState();
}

class _CouplePairingScreenState extends ConsumerState<CouplePairingScreen> {
  final _inviteCodeCtrl = TextEditingController();

  CoupleInvitation? _activeInvitation;
  bool _isBusy = false;
  String? _errorMessage;

  // Onboarding UI state sesuai Lovable v1
  int _onboardingStep = 1; // 1 = Hubungkan pasangan, 2 = Izin akses
  bool _isEnterCodeTab = false; // false = Kode saya, true = Masukkan kode
  bool _alwaysAllowLocation = true;
  bool _enableNotifications = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkExistingActiveCouple();
    });
  }

  Future<void> _checkExistingActiveCouple() async {
    final user = ref.read(currentUserStreamProvider).value;
    if (user != null && mounted) {
      await ref
          .read(authAndCoupleRepositoryProvider)
          .checkAndHealCoupleMembership(user);
    }
  }

  @override
  void dispose() {
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  Future<String?> _createOrRegenerateCode(
    UserProfile user,
    CoupleSpace? couple,
  ) async {
    if (_isBusy) return null;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final authRepo = ref.read(authAndCoupleRepositoryProvider);
      final canReusePendingSpace = couple != null &&
          couple.status == 'pending' &&
          couple.memberUids.length == 1 &&
          couple.memberUids.contains(user.uid);

      late final CoupleInvitation invitation;
      late final String targetCoupleId;

      if (canReusePendingSpace) {
        invitation = await authRepo.regenerateInviteCode(
          creator: user,
          coupleId: couple.coupleId,
        );
        targetCoupleId = couple.coupleId;
      } else {
        final result = await authRepo.createCoupleSpaceAndInvite(creator: user);
        invitation = result.invitation;
        targetCoupleId = result.couple.coupleId;

        // Pastikan kegagalan penambahan tanggal ulang tahun tidak menggagalkan
        // penampilan kode pairing yang baru dibuat.
        if (user.birthday != null && user.birthday!.isNotEmpty) {
          try {
            await ref.read(momentsRepositoryProvider).addImportantDate(
                  coupleId: targetCoupleId,
                  creatorUid: user.uid,
                  title: 'Ulang Tahun ${user.displayName}',
                  dateIso: user.birthday!,
                  category: MomentCategory.birthday,
                  isRecurringYearly: true,
                );
          } catch (_) {}
        }
      }

      if (mounted) {
        setState(() => _activeInvitation = invitation);
      }
      return invitation.rawCodeForCreatorOnly;
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Bad state: ', '');
        });
      }
      return null;
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _joinWithCode(UserProfile user) async {
    final normalizedCode = _inviteCodeCtrl.text
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (normalizedCode.length < 6) {
      setState(() {
        _errorMessage =
            'Masukkan 6 karakter kode pairing dari pasanganmu terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final couple = await ref
          .read(authAndCoupleRepositoryProvider)
          .joinCoupleWithInviteCode(
            joiner: user,
            rawInviteCode: normalizedCode,
          );

      if (user.birthday != null && user.birthday!.isNotEmpty) {
        try {
          await ref.read(momentsRepositoryProvider).addImportantDate(
                coupleId: couple.coupleId,
                creatorUid: user.uid,
                title: 'Ulang Tahun ${user.displayName}',
                dateIso: user.birthday!,
                category: MomentCategory.birthday,
                isRecurringYearly: true,
              );
        } catch (_) {}
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }



  Future<void> _completePermissionsAndEnter(
    UserProfile user,
    CoupleSpace? couple,
  ) async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final isWidgetTest =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isWidgetTest) {
        final locRepo = ref.read(locationRepositoryProvider);
        try {
          await locRepo.requestDevicePermission();
          if (couple != null) {
            await locRepo.updateLocationSettings(
              uid: user.uid,
              coupleId: couple.coupleId,
              sharingEnabled: true,
            );
          }
        } catch (_) {}
        try {
          await LocalReminderService.requestPermissions();
        } catch (_) {}
      }

      if (couple == null || couple.memberUids.length < 2) {
        if (mounted) {
          setState(() {
            _onboardingStep = 1;
            _errorMessage =
                'Menunggu pasangan memasukkan kode pairing. Bagikan kode di atas kepada pasanganmu agar dapat terhubung.';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceFirst('Bad state: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentUserStreamProvider);
    final coupleAsync = ref.watch(activeCoupleStreamProvider);
    final authRepo = ref.watch(authAndCoupleRepositoryProvider);

    final user = userAsync.value;
    final couple = coupleAsync.value;

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final isPendingMine = couple != null &&
        couple.status == 'pending' &&
        couple.memberUids.length == 1 &&
        couple.memberUids.contains(user.uid);
    final activeInv = _activeInvitation;
    final isActiveInvValid = activeInv != null &&
        activeInv.creatorUid == user.uid &&
        !activeInv.isExpired() &&
        (couple == null ||
            couple.status != 'disconnected' ||
            activeInv.coupleId != couple.coupleId);
    final displayInviteCode = isActiveInvValid
        ? activeInv.rawCodeForCreatorOnly
        : (isPendingMine
            ? authRepo.getLatestPendingInviteCodeSync(couple.coupleId)
            : null);

    final cleanChars = (displayInviteCode ?? '')
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .toUpperCase();
    final sixBoxes = List<String>.generate(
      6,
      (i) => i < cleanChars.length ? cleanChars[i] : '•',
    );

    final myInitial = user.displayName.trim().isNotEmpty
        ? user.displayName.trim()[0].toUpperCase()
        : 'R';

    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: SafeArea(
        child: Stack(
          children: [
            // Konten Utama Langkah 1 atau Langkah 2 sesuai Lovable UI v1
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(0.0, constraints.maxHeight - 40),
                        ),
                        child: IntrinsicHeight(
                          child: _onboardingStep == 1
                              ? _buildStep1Pairing(
                                  context: context,
                                  user: user,
                                  couple: couple,
                                  myInitial: myInitial,
                                  sixBoxes: sixBoxes,
                                  displayInviteCode: displayInviteCode,
                                  authRepo: authRepo,
                                )
                              : _buildStep2Permissions(
                                  context: context,
                                  user: user,
                                  couple: couple,
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

          ],
        ),
      ),
    );
  }

  /// LANGKAH 1 DARI 2: "Hubungkan pasangan" (`media_1794074662856_419a814a.jpg`)
  Widget _buildStep1Pairing({
    required BuildContext context,
    required UserProfile user,
    required CoupleSpace? couple,
    required String myInitial,
    required List<String> sixBoxes,
    required String? displayInviteCode,
    required AuthAndCoupleRepository authRepo,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Header Atas: Tombol `<` + "Hubungkan pasangan" + "Langkah 1 dari 2"
        Row(
          children: [
            GestureDetector(
              onTap: () => authRepo.signOut(),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.chevron_left_rounded,
                  color: UsColors.textPrimary,
                  size: 26,
                ),
              ),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hubungkan pasangan',
                    style: TextStyle(
                      color: UsColors.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Langkah 1 dari 2',
                    style: TextStyle(
                      color: UsColors.textMuted,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        // Banner update otomatis (tanpa perlu pairing selesai)
        const OtaUpdateBanner(
          margin: EdgeInsets.only(top: 14),
        ),

        // Banner pemulihan ruang lama jika pengguna baru saja menekan "Putuskan pasangan"
        const RestoreCoupleSpaceBanner(
          margin: EdgeInsets.only(top: 10),
        ),
        const SizedBox(height: 22),

        // 2. Segmented Pill Toggle: "Kode saya" | "Masukkan kode"
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0xFFEDF1F7),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _isEnterCodeTab = false;
                    _errorMessage = null;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: !_isEnterCodeTab
                          ? Colors.white
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: !_isEnterCodeTab
                          ? [
                              BoxShadow(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.06),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Kode saya',
                      style: TextStyle(
                        color: !_isEnterCodeTab
                            ? UsColors.textPrimary
                            : UsColors.textSecondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _isEnterCodeTab = true;
                    _errorMessage = null;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: _isEnterCodeTab
                          ? Colors.white
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: _isEnterCodeTab
                          ? [
                              BoxShadow(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.06),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Masukkan kode',
                      style: TextStyle(
                        color: _isEnterCodeTab
                            ? UsColors.textPrimary
                            : UsColors.textSecondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        if (_errorMessage != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: UsColors.dangerBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              _errorMessage!,
              style: const TextStyle(
                color: UsColors.danger,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],

        const Spacer(flex: 2),
        const SizedBox(height: 20),

        // 3. Ilustrasi Maskot Pasangan Berdampingan Membentuk Hati
        Center(
          child: Image.asset(
            'assets/images/us_heart_mascot.png',
            height: 96,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(height: 28),

        if (!_isEnterCodeTab) ...[
          const Text(
            'Bagikan kode ini ke pasanganmu',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: UsColors.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 16),

          // 4. 6 Kotak Digit Kode Pairing Berukuran Tegas (3 Biru Lembut + 3 Pink Lembut)
          Row(
            children: List.generate(6, (idx) {
              final isBlueSide = idx < 3;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.5),
                  child: GestureDetector(
                    onTap: () {
                      if (displayInviteCode == null) {
                        _createOrRegenerateCode(user, couple);
                      }
                    },
                    child: Container(
                      height: 62,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isBlueSide
                              ? const Color(0xFFDBEAFE)
                              : const Color(0xFFFCE7F3),
                          width: 1.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0F172A)
                                .withValues(alpha: 0.04),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        sixBoxes[idx],
                        style: TextStyle(
                          color: isBlueSide
                              ? UsColors.primaryBlue
                              : UsColors.primaryPink,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 14),
          const Text(
            'Berlaku 10 menit • hanya untuk 1 pasangan',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: UsColors.textMuted,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: displayInviteCode == null
                ? ElevatedButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _createOrRegenerateCode(user, couple),
                    icon: const Icon(Icons.qr_code_rounded, size: 20),
                    label: const Text(
                      'Buat Kode Pairing Baru',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: UsColors.primaryBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  )
                : TextButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _createOrRegenerateCode(user, couple),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text(
                      'Buat Kode Baru',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: UsColors.primaryBlue,
                    ),
                  ),
          ),
          const SizedBox(height: 18),

          // 5. Tombol "Salin" & "Bagikan"
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    if (_isBusy) return;
                    final code = displayInviteCode ??
                        await _createOrRegenerateCode(user, couple);
                    if (code == null || code.isEmpty) return;
                    await Clipboard.setData(ClipboardData(text: code));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Kode pairing $code berhasil disalin!'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  child: Container(
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF0F172A).withValues(alpha: 0.05),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.copy_rounded,
                          size: 19,
                          color: UsColors.textPrimary,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Salin',
                          style: TextStyle(
                            color: UsColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    if (_isBusy) return;
                    final code = displayInviteCode ??
                        await _createOrRegenerateCode(user, couple);
                    if (code == null || code.isEmpty) return;
                    final shareText =
                        'Yuk gabung ke ruang berdua kita di aplikasi Us dengan kode pairing: $code';
                    try {
                      await SharePlus.instance.share(
                        ShareParams(
                          text: shareText,
                          subject: 'Kode Pairing Pasangan di Aplikasi Us',
                        ),
                      );
                    } catch (_) {
                      await Clipboard.setData(ClipboardData(text: shareText));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Pesan undangan disalin ke papan klip!',
                            ),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      }
                    }
                  },
                  child: Container(
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF0F172A).withValues(alpha: 0.05),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.share_outlined,
                          size: 19,
                          color: UsColors.textPrimary,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Bagikan',
                          style: TextStyle(
                            color: UsColors.textPrimary,
                            fontSize: 15,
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
        ] else ...[
          // Mode "Masukkan kode" dari pasangan
          const Text(
            'Masukkan kode pairing dari pasanganmu',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: UsColors.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: TextField(
              controller: _inviteCodeCtrl,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              onSubmitted: (_) => _joinWithCode(user),
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
                color: UsColors.primaryBlue,
              ),
              decoration: InputDecoration(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 18,
                ),
                hintText: 'Contoh: A7K9M2',
                hintStyle: const TextStyle(
                  color: UsColors.textMuted,
                  fontSize: 17,
                  letterSpacing: 1,
                  fontWeight: FontWeight.w600,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: const BorderSide(
                    color: UsColors.primaryBlue,
                    width: 1.8,
                  ),
                ),
              ),
            ),
          ),
        ],

        const Spacer(flex: 3),
        const SizedBox(height: 22),

        // 6. Status "● Menunggu pasangan terhubung..." + Pintasan Pasangan Dummy + Tombol Gradien "Lanjut"
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8.5,
              height: 8.5,
              decoration: BoxDecoration(
                color: (couple != null && couple.memberUids.length >= 2)
                    ? const Color(0xFF10B981)
                    : UsColors.primaryPink.withValues(alpha: 0.8),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                (couple != null && couple.memberUids.length >= 2)
                    ? 'Pasangan terhubung! Siap melanjutkan.'
                    : 'Menunggu pasangan terhubung...',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: UsColors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Indikator Titik Halaman (Langkah 2 dari 3 Onboarding) sesuai media_1794097314019_a3a264ce.png
        const UsPageIndicator(currentStep: 2, totalSteps: 3),
        const SizedBox(height: 18),

        GestureDetector(
          onTap: _isBusy
              ? null
              : () async {
                  if (_isEnterCodeTab &&
                      _inviteCodeCtrl.text.trim().isNotEmpty) {
                    await _joinWithCode(user);
                  } else {
                    if (displayInviteCode == null) {
                      final createdCode =
                          await _createOrRegenerateCode(user, couple);
                      if (createdCode == null || createdCode.isEmpty) return;
                    }
                    if (mounted && _errorMessage == null) {
                      setState(() => _onboardingStep = 2);
                    }
                  }
                },
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              gradient: UsColors.primaryActionGradient,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: UsColors.primaryPink.withValues(alpha: 0.26),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: _isBusy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.4,
                    ),
                  )
                : const Text(
                    'Lanjut',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  /// LANGKAH 2 DARI 2: "Izin akses" (`media_1794074662845_40ce7822.jpg`)
  Widget _buildStep2Permissions({
    required BuildContext context,
    required UserProfile user,
    required CoupleSpace? couple,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Header Atas: Tombol `<` + "Izin akses" + "Langkah 2 dari 2"
        Row(
          children: [
            GestureDetector(
              onTap: () => setState(() => _onboardingStep = 1),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.chevron_left_rounded,
                  color: UsColors.textPrimary,
                  size: 26,
                ),
              ),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Izin akses',
                    style: TextStyle(
                      color: UsColors.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Langkah 2 dari 2',
                    style: TextStyle(
                      color: UsColors.textMuted,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),

        // 2. Lingkaran Ikon Perisai Gradien + "Hampir selesai!"
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              gradient: UsColors.primaryActionGradient,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF9333EA).withValues(alpha: 0.28),
                  blurRadius: 26,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              color: Colors.white,
              size: 38,
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Hampir selesai!',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: UsColors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            'Dua izin ini membuat lokasi tetap akurat dan pengingat tidak terlewat.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: UsColors.textSecondary,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              height: 1.48,
            ),
          ),
        ),
        const SizedBox(height: 24),

        // 3. Kartu Putih 1: "Akses lokasi" ("Dikirim saat berpindah > 50 meter")
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: UsColors.blueSurface,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.location_on_outlined,
                      color: UsColors.primaryBlue,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Akses lokasi',
                          style: TextStyle(
                            color: UsColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Dikirim saat berpindah > 50 meter',
                          style: TextStyle(
                            color: UsColors.textMuted,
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

              // Opsi 1: Selalu izinkan
              GestureDetector(
                onTap: () => setState(() => _alwaysAllowLocation = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),
                  decoration: BoxDecoration(
                    color: _alwaysAllowLocation
                        ? UsColors.blueSurface
                        : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _alwaysAllowLocation
                          ? UsColors.primaryBlue
                          : UsColors.borderSubtle,
                      width: _alwaysAllowLocation ? 1.8 : 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _alwaysAllowLocation
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: _alwaysAllowLocation
                            ? UsColors.primaryBlue
                            : UsColors.textMuted,
                        size: 23,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Selalu izinkan',
                              style: TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Paling akurat, disarankan',
                              style: TextStyle(
                                color: UsColors.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Opsi 2: Saat aplikasi dipakai
              GestureDetector(
                onTap: () => setState(() => _alwaysAllowLocation = false),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),
                  decoration: BoxDecoration(
                    color: !_alwaysAllowLocation
                        ? UsColors.blueSurface
                        : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: !_alwaysAllowLocation
                          ? UsColors.primaryBlue
                          : UsColors.borderSubtle,
                      width: !_alwaysAllowLocation ? 1.8 : 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        !_alwaysAllowLocation
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: !_alwaysAllowLocation
                            ? UsColors.primaryBlue
                            : const Color(0xFFCBD5E1),
                        size: 23,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Saat aplikasi dipakai',
                              style: TextStyle(
                                color: UsColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Lokasi berhenti di latar belakang',
                              style: TextStyle(
                                color: UsColors.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 4. Kartu Putih 2: "Notifikasi" ("Pengingat H-7, H-1, Hari H & geofence")
        GestureDetector(
          onTap: () =>
              setState(() => _enableNotifications = !_enableNotifications),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: UsColors.pinkSurface,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.notifications_none_rounded,
                    color: UsColors.primaryPink,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notifikasi',
                        style: TextStyle(
                          color: UsColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Pengingat H-7, H-1, Hari H & geofence',
                        style: TextStyle(
                          color: UsColors.textMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _enableNotifications
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: _enableNotifications
                      ? UsColors.primaryPink
                      : const Color(0xFFCBD5E1),
                  size: 25,
                ),
              ],
            ),
          ),
        ),

        const Spacer(),
        const SizedBox(height: 16),

        // Indikator Titik Halaman (Langkah 3 dari 3 Onboarding) sesuai media_1794097314019_a3a264ce.png
        const UsPageIndicator(currentStep: 3, totalSteps: 3),
        const SizedBox(height: 20),

        // 5. Tombol Gradien Bawah: "Izinkan & Masuk"
        GestureDetector(
          onTap: _isBusy
              ? null
              : () => _completePermissionsAndEnter(user, couple),
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              gradient: UsColors.primaryActionGradient,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: UsColors.primaryPink.withValues(alpha: 0.26),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: _isBusy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.4,
                    ),
                  )
                : const Text(
                    'Izinkan & Masuk',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
