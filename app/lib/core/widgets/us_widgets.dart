import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../app/theme/us_colors.dart';

/// CustomPainter untuk ornamen siluet hati lembut di latar belakang Login
class UsCoupleBackdropPainter extends CustomPainter {
  const UsCoupleBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final whiteFill = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;

    final pinkFill = Paint()
      ..color = UsColors.pinkSurface.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;

    final strokePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final hearts = [
      (0.08 * size.width, 0.14 * size.height, 34.0, -math.pi / 10, true),
      (0.86 * size.width, 0.16 * size.height, 40.0, math.pi / 8, false),
      (0.14 * size.width, 0.78 * size.height, 30.0, math.pi / 12, false),
      (0.84 * size.width, 0.80 * size.height, 36.0, -math.pi / 7, true),
    ];

    for (final (x, y, heartSize, rotation, isPink) in hearts) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rotation);

      final path = _createHeartPath(heartSize);
      canvas.drawPath(path, isPink ? pinkFill : whiteFill);
      canvas.drawPath(path, strokePaint);

      canvas.restore();
    }
  }

  Path _createHeartPath(double size) {
    final path = Path();
    final width = size;
    final height = size;

    path.moveTo(0.5 * width, 0.28 * height);
    path.cubicTo(0.2 * width, 0, 0, 0.22 * height, 0, 0.48 * height);
    path.cubicTo(
      0,
      0.72 * height,
      0.32 * width,
      0.88 * height,
      0.5 * width,
      height,
    );
    path.cubicTo(
      0.68 * width,
      0.88 * height,
      width,
      0.72 * height,
      width,
      0.48 * height,
    );
    path.cubicTo(
      width,
      0.22 * height,
      0.8 * width,
      0,
      0.5 * width,
      0.28 * height,
    );
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Kartu bersih membulat sesuai desain Lovable UI v1:
/// - Permukaan putih murni (`#FFFFFF`) atau gradien pastel lembut
/// - Sudut membulat `22px`–`24px`
/// - Bayangan lembut berdifusi (tanpa garis hitam tebal)
/// - Mendukung pita aksen gradien Biru-ke-Pink di bagian atas (`showTopGradientBar`).
class UsCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Gradient? gradient;
  final Color? borderColor;
  final Color? topAccentColor;
  final bool showTopGradientBar;
  final VoidCallback? onTap;
  final double borderRadius;
  final Offset shadowOffset;

  const UsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.backgroundColor,
    this.gradient,
    this.borderColor,
    this.topAccentColor,
    this.showTopGradientBar = false,
    this.onTap,
    this.borderRadius = 22,
    this.shadowOffset = const Offset(0, 6),
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      decoration: BoxDecoration(
        color: gradient == null
            ? (backgroundColor ?? UsColors.whiteSurface)
            : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? const Color(0xFFF1F5F9),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.045),
            blurRadius: 18,
            offset: shadowOffset,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showTopGradientBar)
              Container(
                height: 4,
                decoration: const BoxDecoration(
                  gradient: UsColors.primaryActionGradient,
                ),
              )
            else if (topAccentColor != null)
              Container(
                height: 4,
                color: topAccentColor,
              ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );

    if (onTap == null) return card;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(borderRadius),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// Tombol ikon bulat/membulat halus seperti tombol `+` gradien atau tombol `<` kembali di Lovable.
class UsIconBoxButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color iconColor;
  final Gradient? gradient;
  final double size;
  final String? tooltip;

  const UsIconBoxButton({
    super.key,
    required this.icon,
    this.onTap,
    this.backgroundColor = UsColors.whiteSurface,
    this.iconColor = UsColors.textPrimary,
    this.gradient,
    this.size = 40,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: gradient == null ? backgroundColor : null,
          gradient: gradient,
          shape: BoxShape.circle,
          border: gradient == null
              ? Border.all(color: const Color(0xFFE2E8F0), width: 1.0)
              : null,
          boxShadow: [
            BoxShadow(
              color: gradient != null
                  ? UsColors.primaryPink.withValues(alpha: 0.25)
                  : const Color(0xFF0F172A).withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Icon(
          icon,
          color: gradient != null ? Colors.white : iconColor,
          size: size * 0.48,
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Tombol kapsul gradien Biru-ke-Pink persis seperti tombol "+ Tambah Transaksi" & "Simpan Transaksi"
/// pada desain Lovable UI v1.
class UsGradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool isLoading;
  final Gradient gradient;

  const UsGradientButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.isLoading = false,
    this.gradient = UsColors.primaryActionGradient,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: onPressed == null ? UsColors.softSurface : null,
        gradient: onPressed == null ? null : UsColors.primaryActionGradient,
        borderRadius: BorderRadius.circular(999),
        boxShadow: onPressed == null
            ? null
            : [
                BoxShadow(
                  color: UsColors.primaryPink.withValues(alpha: 0.25),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Center(
              child: isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, color: Colors.white, size: 18),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.1,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget Logo & Maskot Resmi "Us" (Dua Pin Pasangan Biru & Pink dengan Senyum Manis & Hati 3D).
class UsAppLogo extends StatelessWidget {
  final double size;
  final BoxFit fit;

  const UsAppLogo({
    super.key,
    this.size = 56,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/us_logo.png',
      width: size,
      height: size,
      fit: fit,
      errorBuilder: (context, error, stackTrace) {
        // Fallback anggun: Maskot Hati Us utuh dengan belahan Biru & Pink yang bersentuhan
        return SizedBox(
          width: size,
          height: size,
          child: Center(
            child: CustomPaint(
              size: Size(size, size * 0.82),
              painter: const _UsHeartMascotPainter(showFaces: true),
            ),
          ),
        );
      },
    );
  }
}

/// Avatar lingkaran tunggal dengan dukungan foto custom dari perangkat (Galeri / Kamera base64),
/// URL web, preset emoji estetik, atau inisial huruf dengan latar pastel solid & ring putih.
class UsAvatarCircle extends StatelessWidget {
  final String letter;
  final Color bgColor;
  final double size;
  final String? avatarUrl;
  final double borderWidth;
  final bool showShadow;

  const UsAvatarCircle({
    super.key,
    required this.letter,
    required this.bgColor,
    required this.size,
    this.avatarUrl,
    this.borderWidth = 2.5,
    this.showShadow = true,
  });

  /// Cache memori statis untuk base64 bytes agar tidak di-decode ulang setiap frame gesture/rebuild
  static final Map<String, Uint8List> _base64Cache = {};

  Widget _buildFallbackLetter() {
    return Center(
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    final url = avatarUrl?.trim();
    if (url != null && url.isNotEmpty) {
      if (url.startsWith('emoji:')) {
        content = Center(
          child: Text(
            url.replaceFirst('emoji:', ''),
            style: TextStyle(fontSize: size * 0.52),
          ),
        );
      } else if (url.startsWith('data:image/')) {
        try {
          Uint8List? bytes = _base64Cache[url];
          if (bytes == null) {
            final comma = url.indexOf(',');
            final rawB64 = comma != -1 ? url.substring(comma + 1) : url;
            bytes = base64Decode(rawB64);
            if (_base64Cache.length > 30) {
              _base64Cache.remove(_base64Cache.keys.first);
            }
            _base64Cache[url] = bytes;
          }
          content = ClipOval(
            child: SizedBox.expand(
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => _buildFallbackLetter(),
              ),
            ),
          );
        } catch (_) {
          content = _buildFallbackLetter();
        }
      } else if (url.startsWith('assets/')) {
        content = ClipOval(
          child: SizedBox.expand(
            child: Image.asset(
              url,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => _buildFallbackLetter(),
            ),
          ),
        );
      } else if (url.startsWith('http://') || url.startsWith('https://')) {
        content = ClipOval(
          child: SizedBox.expand(
            child: Image.network(
              url,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) {
                  return child;
                }
                return _buildFallbackLetter();
              },
              errorBuilder: (_, __, ___) => _buildFallbackLetter(),
            ),
          ),
        );
      } else {
        content = _buildFallbackLetter();
      }
    } else {
      content = _buildFallbackLetter();
    }

    final innerDiameter = math.max(0.0, size - (borderWidth * 2));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
        border: borderWidth > 0
            ? Border.all(color: Colors.white, width: borderWidth)
            : null,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: bgColor.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: SizedBox.square(
        dimension: innerDiameter,
        child: content,
      ),
    );
  }
}

/// Avatar berbentuk Pin Lokasi Imut 3D (meniru maskot resmi Us: Pin Biru & Pink dengan mata manik hitam berkilau, pipi merona, & senyum manis).
class UsPinAvatar extends StatelessWidget {
  final String letter;
  final String? avatarUrl;
  final bool isBlue;
  final double width;
  final bool showFace;
  final double tiltAngle;
  final VoidCallback? onTap;

  const UsPinAvatar({
    super.key,
    required this.letter,
    this.avatarUrl,
    this.isBlue = true,
    this.width = 46,
    this.showFace = true,
    this.tiltAngle = 0.0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final h = width * 1.34;
    final r = width / 2;
    final cutoutSize = width * 0.44;

    final pinWidget = SizedBox(
      width: width,
      height: h,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          // 1. Badan Pin 3D dengan Shading & Wajah Imut Maskot
          CustomPaint(
            size: Size(width, h),
            painter: _CutePinPainter(
              isBlue: isBlue,
              showFace: showFace,
              cutoutSize: cutoutSize,
            ),
          ),
          // 2. Foto / Inisial di Jendela Bulat Atas Pin (Aperture Donut)
          Positioned(
            top: (r * 0.88) - (cutoutSize / 2),
            child: Container(
              width: cutoutSize,
              height: cutoutSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: UsAvatarCircle(
                letter: letter,
                bgColor: isBlue ? UsColors.primaryBlue : UsColors.primaryPink,
                size: cutoutSize,
                avatarUrl: avatarUrl,
                borderWidth: 1.5,
              ),
            ),
          ),
        ],
      ),
    );

    Widget result = pinWidget;
    if (tiltAngle != 0.0) {
      result = Transform.rotate(
        angle: tiltAngle,
        child: result,
      );
    }
    if (onTap != null) {
      result = GestureDetector(onTap: onTap, child: result);
    }
    return result;
  }
}

class _CutePinPainter extends CustomPainter {
  final bool isBlue;
  final bool showFace;
  final double cutoutSize;

  const _CutePinPainter({
    required this.isBlue,
    required this.showFace,
    required this.cutoutSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = w / 2;

    // Path Pin Tetesan Air / Pin Lokasi Membulat (Teardrop 3D Pin)
    final path = Path()
      ..moveTo(w / 2, h)
      ..cubicTo(w * 0.12, h * 0.64, 0, h * 0.44, 0, r)
      ..arcToPoint(
        Offset(w, r),
        radius: Radius.circular(r),
        clockwise: true,
      )
      ..cubicTo(w, h * 0.44, w * 0.88, h * 0.64, w / 2, h)
      ..close();

    // 0. Bayangan Drop Shadow lembut
    final shadowColor = isBlue
        ? const Color(0xFF1D4ED8).withValues(alpha: 0.32)
        : const Color(0xFFDB2777).withValues(alpha: 0.32);
    canvas.drawShadow(path, shadowColor, 6, true);

    // 1. Warna Gradien Badan Pin 3D (Cerah & Glossy sesuai maskot)
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isBlue
            ? const [
                Color(0xFF60A5FA),
                Color(0xFF3B82F6),
                Color(0xFF1D4ED8),
              ]
            : const [
                Color(0xFFF9A8D4),
                Color(0xFFEC4899),
                Color(0xFFBE185D),
              ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, bodyPaint);

    // 2. Kilau Specular Kaca 3D di Kiri Atas Kepala
    canvas.save();
    canvas.translate(w * 0.24, r * 0.38);
    canvas.rotate(-0.42);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w * 0.22, height: w * 0.08),
        Radius.circular(w * 0.04),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.48),
    );
    canvas.restore();

    // 3. Wajah Imut Maskot (Mata Manik Hitam dengan Catchlight, Pipi Merona, & Senyum Manis persis seperti di Logo)
    if (showFace && h > 28) {
      final faceY = h * 0.68;
      final eyeR = math.max(2.2, w * 0.072);

      // A. Mata Manik Hitam Mengkilap dengan Pantulan Cahaya (Catchlight)
      final eyePaint = Paint()..color = const Color(0xFF0F172A);
      final catchlightPaint = Paint()..color = Colors.white;

      final leftEye = Offset(w * 0.31, faceY - h * 0.025);
      final rightEye = Offset(w * 0.69, faceY - h * 0.025);

      // Mata Kiri
      canvas.drawCircle(leftEye, eyeR, eyePaint);
      canvas.drawCircle(
        Offset(leftEye.dx - eyeR * 0.32, leftEye.dy - eyeR * 0.32),
        eyeR * 0.40,
        catchlightPaint,
      );

      // Mata Kanan
      canvas.drawCircle(rightEye, eyeR, eyePaint);
      canvas.drawCircle(
        Offset(rightEye.dx - eyeR * 0.32, rightEye.dy - eyeR * 0.32),
        eyeR * 0.40,
        catchlightPaint,
      );

      // B. Pipi Merona Kiri & Kanan (Blush lembut imut)
      final blushColor = isBlue
          ? const Color(0xFFF472B6).withValues(alpha: 0.75)
          : const Color(0xFFFB7185).withValues(alpha: 0.80);
      final blushR = math.max(2.4, w * 0.075);
      canvas.drawCircle(Offset(w * 0.18, faceY + h * 0.028), blushR, Paint()..color = blushColor);
      canvas.drawCircle(Offset(w * 0.82, faceY + h * 0.028), blushR, Paint()..color = blushColor);

      // C. Senyum Manis Melengkung
      final smilePaint = Paint()
        ..color = const Color(0xFF0F172A)
        ..strokeWidth = math.max(1.8, w * 0.052)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(w / 2, faceY + h * 0.018),
          width: w * 0.22,
          height: w * 0.14,
        ),
        0.12 * math.pi,
        0.76 * math.pi,
        false,
        smilePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CutePinPainter oldDelegate) =>
      oldDelegate.isBlue != isBlue ||
      oldDelegate.showFace != showFace ||
      oldDelegate.cutoutSize != cutoutSize;
}

/// Avatar pasangan ganda berbentuk Pin Lokasi Imut 3D (Pin Biru di kiri, Pin Pink di kanan, & Hati Pink di atas)
/// berdiri berdampingan secara rapi meniru maskot resmi Us tanpa saling menabrak.
class UsDualPartnerAvatar extends StatelessWidget {
  final String myName;
  final String partnerName;
  final String? myAvatarUrl;
  final String? partnerAvatarUrl;
  final bool isConnected;
  final double size;
  final VoidCallback? onTap;
  final bool isMyColorBlue;

  const UsDualPartnerAvatar({
    super.key,
    required this.myName,
    required this.partnerName,
    this.myAvatarUrl,
    this.partnerAvatarUrl,
    this.isConnected = true,
    this.size = 48,
    this.onTap,
    this.isMyColorBlue = true,
  });

  @override
  Widget build(BuildContext context) {
    // Maskot resmi Us: Dua pin lokasi (Biru di kiri & Pink di kanan) saling bersentuhan rapat di sampingnya
    // menyatu membentuk siluet Hati (Love) utuh, lengkap dengan ekspresi wajah imut asli maskot
    // (mata manik hitam berkilau, pipi merona merah muda, & senyum melengkung manis) persis seperti pada logo resmi Us.
    final mascotWidget = Image.asset(
      'assets/images/us_heart_mascot.png',
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) {
        final width = size * 1.34;
        return SizedBox(
          width: width,
          height: size,
          child: CustomPaint(
            size: Size(width, size),
            painter: _UsHeartMascotPainter(
              showFaces: true,
              isMyColorBlue: isMyColorBlue,
            ),
          ),
        );
      },
    );

    if (onTap != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: mascotWidget,
      );
    }
    return mascotWidget;
  }
}

/// CustomPainter untuk menggambar Maskot Hati Us di mana belahan Pin Biru (Pria) dan Pin Pink (Wanita)
/// saling bersentuhan rapat di sampingnya membentuk siluet Love/Hati yang utuh sempurna.
class _UsHeartMascotPainter extends CustomPainter {
  final bool showFaces;
  final bool isMyColorBlue;

  const _UsHeartMascotPainter({
    this.showFaces = false,
    this.isMyColorBlue = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final midX = w / 2;
    final cleftY = h * 0.16;
    final tipY = h * 0.98;

    // Gradient warna Biru (Pria) dan Pink (Wanita)
    const blueGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFF60A5FA),
        Color(0xFF3B82F6),
        Color(0xFF1D4ED8),
      ],
    );

    const pinkGradient = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [
        Color(0xFFF472B6),
        Color(0xFFEC4899),
        Color(0xFFBE185D),
      ],
    );

    final leftPaint = Paint()
      ..shader = blueGradient.createShader(Rect.fromLTWH(0, 0, midX, h))
      ..style = PaintingStyle.fill;

    final rightPaint = Paint()
      ..shader = pinkGradient.createShader(Rect.fromLTWH(midX, 0, midX, h))
      ..style = PaintingStyle.fill;

    // Bayangan halus di bawah hati (3D Drop Shadow)
    final shadowPath = Path()
      ..moveTo(midX, cleftY)
      ..cubicTo(midX - w * 0.24, -h * 0.08, 0, h * 0.06, 0, h * 0.38)
      ..cubicTo(0, h * 0.68, midX - w * 0.18, h * 0.86, midX, tipY)
      ..cubicTo(midX + w * 0.18, h * 0.86, w, h * 0.68, w, h * 0.38)
      ..cubicTo(w, h * 0.06, midX + w * 0.24, -h * 0.08, midX, cleftY)
      ..close();

    canvas.drawShadow(shadowPath, Colors.black.withValues(alpha: 0.8), 3.0, true);

    // Belahan Kiri: Pin Biru (Pria)
    final leftPath = Path()
      ..moveTo(midX, cleftY)
      ..cubicTo(midX - w * 0.24, -h * 0.08, 0, h * 0.06, 0, h * 0.38)
      ..cubicTo(0, h * 0.68, midX - w * 0.18, h * 0.86, midX, tipY)
      ..lineTo(midX, cleftY)
      ..close();

    canvas.drawPath(leftPath, leftPaint);

    // Belahan Kanan: Pin Pink (Wanita)
    final rightPath = Path()
      ..moveTo(midX, cleftY)
      ..cubicTo(midX + w * 0.24, -h * 0.08, w, h * 0.06, w, h * 0.38)
      ..cubicTo(w, h * 0.68, midX + w * 0.18, h * 0.86, midX, tipY)
      ..lineTo(midX, cleftY)
      ..close();

    canvas.drawPath(rightPath, rightPaint);

    // Garis sentuh tengah (center seam): mempertegas pertemuan dua pin yang saling bersentuhan rapat
    final seamPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.38)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    canvas.drawLine(Offset(midX, cleftY), Offset(midX, tipY), seamPaint);

    // Highlight kilau halus di puncak kubah kiri (Pin Biru)
    final blueSheen = Paint()
      ..color = Colors.white.withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final blueSheenPath = Path()
      ..moveTo(midX - w * 0.10, h * 0.04)
      ..cubicTo(midX - w * 0.20, 0, w * 0.08, h * 0.06, w * 0.05, h * 0.24);
    canvas.drawPath(blueSheenPath, blueSheen);

    // Highlight kilau halus di puncak kubah kanan (Pin Pink)
    final pinkSheen = Paint()
      ..color = Colors.white.withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final pinkSheenPath = Path()
      ..moveTo(midX + w * 0.10, h * 0.04)
      ..cubicTo(midX + w * 0.20, 0, w * 0.92, h * 0.06, w * 0.95, h * 0.24);
    canvas.drawPath(pinkSheenPath, pinkSheen);

    // Jika tanpa foto kustom, gambar wajah imut (mata manik berkilau, pipi merona, senyum manis)
    if (showFaces) {
      final faceScale = w / 100.0;
      _drawCuteFace(canvas, center: Offset(midX * 0.48, h * 0.40), scale: faceScale, isPink: false);
      _drawCuteFace(canvas, center: Offset(midX * 1.52, h * 0.40), scale: faceScale, isPink: true);
    }
  }

  void _drawCuteFace(Canvas canvas, {required Offset center, required double scale, required bool isPink}) {
    final eyePaint = Paint()..color = const Color(0xFF1E1B4B);
    final glintPaint = Paint()..color = Colors.white;

    final eyeRadius = 3.2 * scale;
    final eyeSpacing = 6.8 * scale;

    final leftEye = Offset(center.dx - eyeSpacing, center.dy - (1.0 * scale));
    final rightEye = Offset(center.dx + eyeSpacing, center.dy - (1.0 * scale));

    // Mata manik hitam
    canvas.drawCircle(leftEye, eyeRadius, eyePaint);
    canvas.drawCircle(rightEye, eyeRadius, eyePaint);

    // Kilau putih (glint)
    canvas.drawCircle(
      Offset(leftEye.dx - (1.0 * scale), leftEye.dy - (1.0 * scale)),
      eyeRadius * 0.38,
      glintPaint,
    );
    canvas.drawCircle(
      Offset(rightEye.dx - (1.0 * scale), rightEye.dy - (1.0 * scale)),
      eyeRadius * 0.38,
      glintPaint,
    );

    // Pipi merona (blush)
    final blushColor = isPink ? const Color(0xFFE11D48) : const Color(0xFFF43F5E);
    final blushPaint = Paint()..color = blushColor.withValues(alpha: 0.45);
    canvas.drawCircle(Offset(center.dx - (eyeSpacing + 4.0 * scale), center.dy + (2.2 * scale)), 3.6 * scale, blushPaint);
    canvas.drawCircle(Offset(center.dx + (eyeSpacing + 4.0 * scale), center.dy + (2.2 * scale)), 3.6 * scale, blushPaint);

    // Senyum melengkung manis
    final mouthPaint = Paint()
      ..color = const Color(0xFF1E1B4B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * scale
      ..strokeCap = StrokeCap.round;

    final mouthRect = Rect.fromCenter(
      center: Offset(center.dx, center.dy + (1.6 * scale)),
      width: 7.2 * scale,
      height: 4.6 * scale,
    );
    canvas.drawArc(mouthRect, 0.1, 2.94, false, mouthPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Pill/Chip status lembut sesuai desain Lovable (`Terdekat`, `H-26`, `H-50`, dll.)
class UsStatusChip extends StatelessWidget {
  final String label;
  final Color textColor;
  final Color backgroundColor;
  final IconData? icon;

  const UsStatusChip({
    super.key,
    required this.label,
    required this.textColor,
    required this.backgroundColor,
    this.icon,
  });

  factory UsStatusChip.fresh(String label) => UsStatusChip(
    label: label,
    textColor: UsColors.success,
    backgroundColor: UsColors.successBg,
    icon: Icons.circle,
  );

  factory UsStatusChip.delayed(String label) => UsStatusChip(
    label: label,
    textColor: UsColors.warning,
    backgroundColor: UsColors.warningBg,
    icon: Icons.schedule_rounded,
  );

  factory UsStatusChip.stale(String label) => UsStatusChip(
    label: label,
    textColor: UsColors.danger,
    backgroundColor: UsColors.dangerBg,
    icon: Icons.history_toggle_off_rounded,
  );

  factory UsStatusChip.blue(String label, {IconData? icon}) => UsStatusChip(
    label: label,
    textColor: UsColors.primaryBlue,
    backgroundColor: UsColors.blueSurface,
    icon: icon,
  );

  factory UsStatusChip.pink(String label, {IconData? icon}) => UsStatusChip(
    label: label,
    textColor: UsColors.primaryPinkDark,
    backgroundColor: UsColors.pinkSurface,
    icon: icon,
  );

  factory UsStatusChip.neutral(String label, {IconData? icon}) => UsStatusChip(
    label: label,
    textColor: UsColors.textSecondary,
    backgroundColor: UsColors.softSurface,
    icon: icon,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: icon == Icons.circle ? 7 : 13,
              color: icon == Icons.circle ? UsColors.success : textColor,
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: textColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Kotak Statistik Lembut
class UsStatPillBox extends StatelessWidget {
  final String value;
  final String label;
  final Color? backgroundColor;
  final Color? valueColor;
  final VoidCallback? onTap;

  const UsStatPillBox({
    super.key,
    required this.value,
    required this.label,
    this.backgroundColor,
    this.valueColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: backgroundColor ?? UsColors.whiteSurface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: valueColor ?? UsColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: UsColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tampilan state kosong / error lembut
class UsStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? iconColor;

  const UsStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return UsCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: UsColors.blueSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              icon,
              color: iconColor ?? UsColors.primaryBlue,
              size: 24,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 18),
            UsGradientButton(
              label: actionLabel!,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

class UsBackendModeBanner extends StatelessWidget {
  final bool isFirebaseConnected;
  final VoidCallback? onInfoTap;

  const UsBackendModeBanner({
    super.key,
    required this.isFirebaseConnected,
    this.onInfoTap,
  });

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

/// Indikator halaman onboarding sesuai desain Lovable UI v1 (`media_1794097314019_a3a264ce.png`):
/// Kapsul memanjang biru aktif (`#2563EB`) dan titik-titik lingkaran biru muda (`#BFDBFE`).
class UsPageIndicator extends StatelessWidget {
  final int currentStep; // 1-based index: 1, 2, 3
  final int totalSteps;

  const UsPageIndicator({
    super.key,
    required this.currentStep,
    this.totalSteps = 3,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: List.generate(totalSteps, (idx) {
        final isActive = idx == (currentStep - 1);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 3.5),
          width: isActive ? 34.0 : 7.5,
          height: 7.5,
          decoration: BoxDecoration(
            color: isActive
                ? const Color(0xFF2563EB)
                : const Color(0xFFBFDBFE),
            borderRadius: BorderRadius.circular(999),
          ),
        );
      }),
    );
  }
}
