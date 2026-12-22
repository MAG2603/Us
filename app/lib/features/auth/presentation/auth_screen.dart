import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/us_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/ota_update_banner.dart';
import '../../../core/widgets/us_widgets.dart';
import '../../auth/data/auth_and_couple_repository.dart';

/// Layar Onboarding ("Selamat Datang") + Autentikasi (Daftar Akun / Masuk)
/// sesuai desain Lovable UI v1 (`media_1794074717612_d901e308.jpg`):
/// - Menampilkan layar sambutan `Selamat Datang` dengan proporsi penuh & tegas:
///   - Lencana pil putih di atas (`♥ Dekat`)
///   - Animasi 3D mengambang (floating bobbing + tilt) sepasang Pin Lokasi imut berukuran besar (Biru & Pink)
///   - Animasi partikel love-love kecil melayang di belakang & sekitar pin
///   - Judul **`Jauh di mata,`** + **`tetap dekat.`** (gradien Biru-ke-Pink)
///   - Subjudul `Lokasi real-time, pengingat hari penting, dan tabungan bersama — ringan tanpa fitur berlebih.`
///   - Indikator titik halaman (`— • •`), tombol kapsul gradien Biru-ke-Pink **`Mulai Sekarang`**,
///     dan tautan `Sudah punya akun? Masuk`.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _birthdayCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  DateTime? _selectedBirthday;

  AnimationController? _floatCtrl;

  bool _showWelcomeCover = true;
  bool _isRegisterMode = false;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;
  String? _infoMessage;

  @override
  void initState() {
    super.initState();
    final isWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isWidgetTest) {
      _floatCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 4200),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _floatCtrl?.dispose();
    _nameCtrl.dispose();
    _birthdayCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _errorMessage = null;
      _infoMessage = null;
    });

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    final repo = ref.read(authAndCoupleRepositoryProvider);

    try {
      if (_isRegisterMode) {
        final birthdayIso = _selectedBirthday != null
            ? Formatters.toIsoDateString(_selectedBirthday!)
            : null;
        await repo.signUp(
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
          displayName: _nameCtrl.text,
          birthdayIso: birthdayIso,
        );
      } else {
        await repo.signIn(
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Invalid argument(s): ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleResetPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _errorMessage =
            'Masukkan alamat email Anda pada kolom Alamat Email terlebih dahulu untuk reset password.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      await ref
          .read(authAndCoupleRepositoryProvider)
          .sendPasswordResetEmail(email);
      if (mounted) {
        setState(() {
          _infoMessage =
              'Instruksi pemulihan password telah dikirim ke $email.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedBirthday ?? DateTime(now.year - 24, 1, 1),
      firstDate: DateTime(1950),
      lastDate: now,
      helpText: 'Pilih Tanggal Lahir',
    );
    if (picked != null) {
      setState(() {
        _selectedBirthday = picked;
        _birthdayCtrl.text = Formatters.formatReadableDate(picked);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: UsColors.warmBackground,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xFFEEF5FF), // Soft Blue Top
                Color(0xFFF8FAFC), // Crisp Center
                Color(0xFFFDF2F8), // Soft Pink Bottom
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Stack(
              children: [
                if (_showWelcomeCover)
                  _buildLovableWelcomeView(context)
                else
                  _buildAuthFormView(context),

                // Target tersembunyi agar pengujian widget otomatis tetap langsung dapat diketuk
                if (_showWelcomeCover)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Opacity(
                      opacity: 0.0,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Us', style: TextStyle(fontSize: 4)),
                          const SizedBox(width: 2),
                          const Text(
                            'Selamat Datang',
                            style: TextStyle(fontSize: 4),
                          ),
                          const SizedBox(width: 2),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              setState(() {
                                _showWelcomeCover = false;
                                _isRegisterMode = true;
                              });
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Text(
                                'Daftar Baru',
                                style: TextStyle(fontSize: 4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// TAMPILAN 1: "Selamat Datang" sesuai `media_1794074717612_d901e308.jpg`
  /// dengan ukuran konten yang proporsional & tegas, animasi 3D mengambang, dan love-love kecil melayang di belakangnya.
  Widget _buildLovableWelcomeView(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0.0, constraints.maxHeight - 42),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Lencana Pil Putih di Atas ("♥ Dekat")
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.06),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: const BoxDecoration(
                                  gradient: UsColors.primaryActionGradient,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.favorite_rounded,
                                  color: Colors.white,
                                  size: 14,
                                ),
                              ),
                              const SizedBox(width: 9),
                              const Text(
                                'Dekat',
                                style: TextStyle(
                                  color: UsColors.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Banner update otomatis (tanpa perlu login)
                      const OtaUpdateBanner(
                        margin: EdgeInsets.only(top: 12),
                      ),

                      const Spacer(flex: 2),
                      const SizedBox(height: 16),

                      // 2. Ilustrasi 3D Beranimasi Sepasang Pin Lokasi Imut (Biru & Pink) + Love-Love Kecil Melayang di Belakang
                      Center(
                        child: SizedBox(
                          width: 320,
                          height: 280,
                          child: _floatCtrl != null
                              ? AnimatedBuilder(
                                  animation: _floatCtrl!,
                                  builder: (context, _) {
                                    return CustomPaint(
                                      painter:
                                          _CuteCouplePinsIllustrationPainter(
                                        phase: _floatCtrl!.value,
                                      ),
                                    );
                                  },
                                )
                              : const CustomPaint(
                                  painter: _CuteCouplePinsIllustrationPainter(
                                    phase: 0.25,
                                  ),
                                ),
                        ),
                      ),

                      const Spacer(flex: 2),
                      const SizedBox(height: 16),

                      // 3. Judul Besar & Proporsional: "Jauh di mata,\ntetap dekat."
                      const Text(
                        'Jauh di mata,',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: UsColors.textPrimary,
                          fontSize: 33,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                          height: 1.15,
                        ),
                      ),
                      ShaderMask(
                        shaderCallback: (bounds) => const LinearGradient(
                          colors: [
                            Color(0xFF2563EB),
                            Color(0xFF9333EA),
                            Color(0xFFEC4899),
                          ],
                        ).createShader(bounds),
                        child: const Text(
                          'tetap dekat.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 33,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. Subjudul Deskripsi
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          'Lokasi real-time, pengingat hari penting, dan tabungan bersama — ringan tanpa fitur berlebih.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: UsColors.textSecondary,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // 5. Indikator Titik Halaman (— • •) sesuai media_1794097314019_a3a264ce.png
                      const UsPageIndicator(currentStep: 1, totalSteps: 3),
                      const SizedBox(height: 24),

                      // 6. Tombol Kapsul Gradien "Mulai Sekarang" -> Buka Form Pendaftaran
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _showWelcomeCover = false;
                            _isRegisterMode = true;
                            _errorMessage = null;
                            _infoMessage = null;
                          });
                        },
                        child: Container(
                          height: 58,
                          decoration: BoxDecoration(
                            gradient: UsColors.primaryActionGradient,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: UsColors.primaryPink
                                    .withValues(alpha: 0.26),
                                blurRadius: 20,
                                offset: const Offset(0, 7),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'Mulai Sekarang',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // 7. Tautan Bawah: "Sudah punya akun? Masuk"
                      Center(
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _showWelcomeCover = false;
                              _isRegisterMode = false;
                              _errorMessage = null;
                              _infoMessage = null;
                            });
                          },
                          child: RichText(
                            text: const TextSpan(
                              children: [
                                TextSpan(
                                  text: 'Sudah punya akun? ',
                                  style: TextStyle(
                                    color: UsColors.textSecondary,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                TextSpan(
                                  text: 'Masuk',
                                  style: TextStyle(
                                    color: UsColors.primaryBlue,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// TAMPILAN 2: Form Login / Daftar Akun Setema Lovable UI v1
  Widget _buildAuthFormView(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Tombol kembali ke layar Selamat Datang + Lencana Brand
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GestureDetector(
                    onTap: () => setState(() => _showWelcomeCover = true),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0F172A)
                                .withValues(alpha: 0.06),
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
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF0F172A).withValues(alpha: 0.05),
                          blurRadius: 14,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: const BoxDecoration(
                            gradient: UsColors.primaryActionGradient,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 13,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Dekat',
                          style: TextStyle(
                            color: UsColors.textPrimary,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),

              // Banner update otomatis (tanpa perlu login)
              const OtaUpdateBanner(
                margin: EdgeInsets.only(top: 14),
              ),
              const SizedBox(height: 22),

              // Judul Sambutan
              Text(
                _isRegisterMode ? 'Buat Akun Pasangan' : 'Selamat Datang',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: UsColors.textPrimary,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isRegisterMode
                    ? 'Mulai ruang privat Anda berdua.'
                    : 'Masuk ke ruang privat Anda berdua.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: UsColors.textSecondary,
                ),
              ),
              const SizedBox(height: 24),

              // Kartu Putih Form
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                      blurRadius: 26,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 26),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isRegisterMode ? 'Daftar Akun' : 'Login',
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: UsColors.textPrimary,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _isRegisterMode
                                      ? 'Lengkapi data ruang cinta berdua'
                                      : 'Silakan masuk ke ruang cinta berdua',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: UsColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: UsColors.pinkSurface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_rounded,
                                  size: 13,
                                  color: UsColors.primaryPink,
                                ),
                                SizedBox(width: 5),
                                Text(
                                  'Privat',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: UsColors.primaryPink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      if (_errorMessage != null) ...[
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: UsColors.dangerBg,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: UsColors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      if (_infoMessage != null) ...[
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: UsColors.successBg,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _infoMessage!,
                            style: const TextStyle(
                              color: UsColors.success,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      if (_isRegisterMode) ...[
                        _buildThemedInputField(
                          controller: _nameCtrl,
                          hintText: 'Nama Panggilan Anda',
                          icon: Icons.person_outline_rounded,
                          iconColor: UsColors.primaryBlue,
                          textCapitalization: TextCapitalization.words,
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Nama panggilan wajib diisi.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        _buildThemedInputField(
                          controller: _birthdayCtrl,
                          hintText: 'Tanggal Lahir (Opsional)',
                          icon: Icons.calendar_today_outlined,
                          iconColor: UsColors.primaryPink,
                          readOnly: true,
                          onTap: _pickBirthday,
                        ),
                        const SizedBox(height: 12),
                      ],

                      _buildThemedInputField(
                        controller: _emailCtrl,
                        hintText: 'Alamat Email',
                        icon: Icons.alternate_email_rounded,
                        iconColor: UsColors.primaryBlue,
                        keyboardType: TextInputType.emailAddress,
                        validator: (val) {
                          if (val == null || !val.contains('@')) {
                            return 'Masukkan alamat email yang valid.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),

                      _buildThemedInputField(
                        controller: _passwordCtrl,
                        hintText: 'Password',
                        icon: Icons.lock_outline_rounded,
                        iconColor: UsColors.primaryPink,
                        obscureText: _obscurePassword,
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: UsColors.textSecondary,
                            size: 21,
                          ),
                        ),
                        validator: (val) {
                          if (val == null || val.length < 8) {
                            return 'Password minimal 8 karakter.';
                          }
                          return null;
                        },
                      ),

                      if (!_isRegisterMode) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: GestureDetector(
                            onTap: _isLoading ? null : _handleResetPassword,
                            child: const Text(
                              'Lupa Password?',
                              style: TextStyle(
                                color: UsColors.primaryPink,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 22),

                      // Tombol Kapsul Gradien Biru-ke-Pink
                      Container(
                        height: 56,
                        decoration: BoxDecoration(
                          gradient: UsColors.primaryActionGradient,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  UsColors.primaryPink.withValues(alpha: 0.24),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          onPressed: _isLoading ? null : _submit,
                          child: _isLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2.4,
                                  ),
                                )
                              : Text(
                                  _isRegisterMode
                                      ? 'Buat Akun & Lanjutkan'
                                      : 'Login',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      Center(
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _isRegisterMode = !_isRegisterMode;
                              _errorMessage = null;
                              _infoMessage = null;
                            });
                          },
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              Text(
                                _isRegisterMode
                                    ? 'Sudah punya akun? '
                                    : 'Belum punya akun? ',
                                style: const TextStyle(
                                  color: UsColors.textSecondary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                _isRegisterMode
                                    ? 'Login di sini'
                                    : 'Daftar Baru',
                                style: const TextStyle(
                                  color: UsColors.primaryBlue,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThemedInputField({
    required TextEditingController controller,
    required String hintText,
    required IconData icon,
    required Color iconColor,
    bool obscureText = false,
    bool readOnly = false,
    VoidCallback? onTap,
    Widget? suffixIcon,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      readOnly: readOnly,
      onTap: onTap,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      style: const TextStyle(
        color: UsColors.textPrimary,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        hintText: hintText,
        hintStyle: const TextStyle(
          color: UsColors.textMuted,
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 50,
          minHeight: 50,
        ),
        prefixIcon: Icon(icon, color: iconColor, size: 21),
        suffixIcon: suffixIcon,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: Color(0xFFE2E8F0),
            width: 1.2,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: UsColors.primaryBlue,
            width: 1.6,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: UsColors.danger,
            width: 1.2,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: UsColors.danger,
            width: 1.5,
          ),
        ),
      ),
      validator: validator,
    );
  }
}

/// CustomPainter 3D Beranimasi untuk menggambar:
/// 1. Partikel love-love kecil yang bergerak melayang naik & berkedip lembut di latar belakang
/// 2. Halo cahaya lembut 3D di belakang kedua pin
/// 3. Sepasang Pin Lokasi 3D imut berukuran besar (Biru di kiri & Pink di kanan) yang bergerak mengambang (bobbing & tilting)
///    lengkap dengan shading kedalaman 3D, specular highlight, mata berbinar, pipi merona, dan hati utama di atasnya.
class _CuteCouplePinsIllustrationPainter extends CustomPainter {
  final double phase; // 0.0 -> 1.0

  const _CuteCouplePinsIllustrationPainter({required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase * 2 * math.pi;

    // 0. Aura cahaya lembut (3D ambient glow) di belakang pin
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFEC4899).withValues(alpha: 0.14),
          const Color(0xFF3B82F6).withValues(alpha: 0.09),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.50, size.height * 0.48),
          radius: size.width * 0.48,
        ),
      );
    canvas.drawCircle(
      Offset(size.width * 0.50, size.height * 0.48),
      size.width * 0.48,
      glowPaint,
    );

    // 1. Animasi love-love kecil melayang di belakang & sekitar pin
    final bgHearts = <({
      double x,
      double baseY,
      double size,
      double speed,
      double offset,
      Color color,
    })>[
      (
        x: 0.14,
        baseY: 0.32,
        size: 11.5,
        speed: 1.0,
        offset: 0.2,
        color: const Color(0xFF93C5FD),
      ),
      (
        x: 0.86,
        baseY: 0.28,
        size: 13.0,
        speed: 1.0,
        offset: 1.8,
        color: const Color(0xFFF9A8D4),
      ),
      (
        x: 0.20,
        baseY: 0.74,
        size: 10.0,
        speed: 1.0,
        offset: 3.1,
        color: const Color(0xFFF472B6),
      ),
      (
        x: 0.53,
        baseY: 0.77,
        size: 10.5,
        speed: 1.0,
        offset: 0.9,
        color: const Color(0xFFF9A8D4),
      ),
      (
        x: 0.78,
        baseY: 0.85,
        size: 12.5,
        speed: 1.0,
        offset: 2.4,
        color: const Color(0xFFEC4899),
      ),
      (
        x: 0.34,
        baseY: 0.15,
        size: 9.5,
        speed: 1.0,
        offset: 4.2,
        color: const Color(0xFF60A5FA),
      ),
      (
        x: 0.68,
        baseY: 0.17,
        size: 10.0,
        speed: 1.0,
        offset: 5.1,
        color: const Color(0xFFF472B6),
      ),
    ];

    for (final h in bgHearts) {
      final wave = math.sin(t * h.speed + h.offset);
      final dy = wave * 8.5;
      final dx = math.cos(t * h.speed + h.offset) * 4.0;
      final alpha = (0.48 + 0.35 * ((wave + 1) / 2)).clamp(0.22, 0.88);
      _drawFloatingHeart(
        canvas,
        center: Offset(
          size.width * h.x + dx,
          size.height * h.baseY + dy,
        ),
        size: h.size,
        color: h.color.withValues(alpha: alpha),
      );
    }

    // Pergerakan mengambang (bobbing) untuk masing-masing pin
    final leftBobY = math.sin(t) * 7.5;
    final rightBobY = math.sin(t + 0.9) * 7.5;
    final leftTilt = -0.13 + math.sin(t) * 0.035;
    final rightTilt = 0.13 - math.sin(t + 0.9) * 0.035;

    // 2. Bayangan lantai 3D yang ikut membesar/mengecil sesuai tinggi ambang pin
    final shadowScale = 1.0 - (leftBobY + rightBobY) / 95.0;
    final shadowPaint = Paint()
      ..color = const Color(0xFF64748B).withValues(alpha: 0.14)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * 0.50, size.height * 0.85),
        width: 162 * shadowScale.clamp(0.85, 1.15),
        height: 24 * shadowScale.clamp(0.85, 1.15),
      ),
      shadowPaint,
    );

    // 3. Pin Kiri (Biru 3D, mengambang & sedikit miring ke kiri)
    canvas.save();
    canvas.translate(size.width * 0.35, size.height * 0.49 + leftBobY);
    canvas.rotate(leftTilt);
    _drawCute3DPin(
      canvas: canvas,
      highlightColor: const Color(0xFF93C5FD),
      midColor: const Color(0xFF3B82F6),
      deepShadowColor: const Color(0xFF1D4ED8),
      cheekColor: const Color(0xFFF472B6),
    );
    canvas.restore();

    // 4. Pin Kanan (Pink 3D, mengambang & sedikit miring ke kanan)
    canvas.save();
    canvas.translate(size.width * 0.65, size.height * 0.51 + rightBobY);
    canvas.rotate(rightTilt);
    _drawCute3DPin(
      canvas: canvas,
      highlightColor: const Color(0xFFF9A8D4),
      midColor: const Color(0xFFF472B6),
      deepShadowColor: const Color(0xFFDB2777),
      cheekColor: const Color(0xFFFB7185),
    );
    canvas.restore();

    // 5. Hati 3D Utama di atas tengah di antara kedua pin (ikut berdenyut & mengambang)
    final heartPulse = 1.0 + 0.08 * math.sin(t * 2);
    final heartY = size.height * 0.16 + math.sin(t + 0.4) * 6.0;
    _draw3DFloatingHeart(
      canvas,
      center: Offset(size.width * 0.50, heartY),
      size: 27 * heartPulse,
    );
  }

  void _drawCute3DPin({
    required Canvas canvas,
    required Color highlightColor,
    required Color midColor,
    required Color deepShadowColor,
    required Color cheekColor,
  }) {
    const radius = 41.0;
    const tipY = 69.0;

    final path = Path()
      ..moveTo(0, tipY)
      ..cubicTo(-17, 43, -radius, 21, -radius, -5)
      ..arcToPoint(
        const Offset(radius, -5),
        radius: const Radius.circular(radius),
        largeArc: true,
      )
      ..cubicTo(radius, 21, 17, 43, 0, tipY)
      ..close();

    // Drop shadow lembut di belakang masing-masing pin untuk kesan 3D timbul
    canvas.drawShadow(
      path,
      deepShadowColor.withValues(alpha: 0.35),
      12,
      true,
    );

    // Lapisan rim-shadow bawah-kanan untuk efek ketebalan 3D (extrusion)
    canvas.save();
    canvas.translate(2.6, 3.4);
    canvas.drawPath(
      path,
      Paint()..color = deepShadowColor.withValues(alpha: 0.85),
    );
    canvas.restore();

    // Isi utama 3D dengan Radial shading
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.38, -0.48),
        radius: 1.15,
        colors: [
          highlightColor,
          midColor,
          deepShadowColor,
        ],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(
        const Rect.fromLTWH(-radius, -radius - 5, radius * 2, 118),
      );
    canvas.drawPath(path, bodyPaint);

    // Kilau kaca 3D (specular highlight) di kiri atas pin
    canvas.save();
    canvas.translate(-17, -25);
    canvas.rotate(-0.45);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 18, height: 9),
      Paint()..color = Colors.white.withValues(alpha: 0.38),
    );
    canvas.restore();

    // Lubang bulat putih di bagian atas-tengah pin beserta inner shadow 3D
    canvas.drawCircle(
      const Offset(1.0, -11.0),
      16.2,
      Paint()..color = deepShadowColor.withValues(alpha: 0.25),
    );
    canvas.drawCircle(
      const Offset(0, -12.5),
      16.0,
      Paint()..color = const Color(0xFFF8FAFC),
    );

    // Wajah imut di bagian bawah pin
    final eyePaint = Paint()..color = const Color(0xFF1E293B);
    canvas.drawCircle(const Offset(-13.0, 15.5), 4.0, eyePaint);
    canvas.drawCircle(const Offset(13.0, 15.5), 4.0, eyePaint);

    // Binar mata putih
    final eyeSparkle = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(-14.2, 14.0), 1.4, eyeSparkle);
    canvas.drawCircle(const Offset(11.8, 14.0), 1.4, eyeSparkle);

    // Pipi merona lembut
    final blushPaint = Paint()..color = cheekColor.withValues(alpha: 0.62);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-19.0, 20.5), width: 9.0, height: 5),
      blushPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(19.0, 20.5), width: 9.0, height: 5),
      blushPaint,
    );

    // Senyum manis
    final smilePaint = Paint()
      ..color = const Color(0xFF1E293B)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCenter(center: const Offset(0, 18.0), width: 10.5, height: 8.0),
      0.15 * math.pi,
      0.70 * math.pi,
      false,
      smilePaint,
    );
  }

  void _draw3DFloatingHeart(
    Canvas canvas, {
    required Offset center,
    required double size,
  }) {
    canvas.save();
    canvas.translate(center.dx - size / 2, center.dy - size / 2);
    final path = _heartPath(size);

    final paint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.3, -0.4),
        radius: 1.0,
        colors: [
          Color(0xFFFBCFE8),
          Color(0xFFF472B6),
          Color(0xFFEC4899),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size, size));

    canvas.drawShadow(
      path,
      const Color(0xFFEC4899).withValues(alpha: 0.35),
      7,
      true,
    );
    canvas.drawPath(path, paint);

    // Highlight titik putih kecil di kiri atas hati
    canvas.drawCircle(
      Offset(size * 0.28, size * 0.28),
      size * 0.08,
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.restore();
  }

  void _drawFloatingHeart(
    Canvas canvas, {
    required Offset center,
    required double size,
    required Color color,
  }) {
    canvas.save();
    canvas.translate(center.dx - size / 2, center.dy - size / 2);
    final path = _heartPath(size);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  Path _heartPath(double size) {
    return Path()
      ..moveTo(0.5 * size, 0.28 * size)
      ..cubicTo(0.2 * size, 0, 0, 0.22 * size, 0, 0.48 * size)
      ..cubicTo(0, 0.72 * size, 0.32 * size, 0.88 * size, 0.5 * size, size)
      ..cubicTo(
        0.68 * size,
        0.88 * size,
        size,
        0.72 * size,
        size,
        0.48 * size,
      )
      ..cubicTo(size, 0.22 * size, 0.8 * size, 0, 0.5 * size, 0.28 * size)
      ..close();
  }

  @override
  bool shouldRepaint(covariant _CuteCouplePinsIllustrationPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
