import 'package:flutter/material.dart';

/// Palet warna resmi sesuai desain Lovable "Couple App • UI Design v1":
/// Mengacu pada 5 swatch warna utama di pojok kiri bawah desain:
/// 1. Primary Blue: `#2563EB`
/// 2. Soft Blue Surface: `#DBEAFE` / `#EBF2FF`
/// 3. Primary Pink: `#EC4899`
/// 4. Soft Pink Surface: `#FCE7F3` / `#FDE8F1`
/// 5. Dark Slate Ink: `#0F172A`
/// Serta latar belakang kanvas sejuk `#F7F9FC` dan gradien utama Biru-ke-Pink.
class UsColors {
  const UsColors._();

  // Canvas & Card Surfaces (Clean Modern Soft UI tanpa border hitam tebal)
  static const Color warmBackground = Color(0xFFF7F9FC);
  static const Color whiteSurface = Color(0xFFFFFFFF);
  static const Color softSurface = Color(0xFFF1F5F9);

  // Subtle Borders & Typography Ink
  static const Color inkBorder = Color(0xFF0F172A);
  static const Color borderSubtle = Color(0xFFE2E8F0);

  // 5 Swatch Utama Pasangan (Biru & Pink)
  static const Color primaryBlue = Color(0xFF2563EB);
  static const Color primaryBlueDark = Color(0xFF1D4ED8);
  static const Color primaryBlueLight = Color(0xFFDBEAFE);
  static const Color blueSurface = Color(0xFFEBF2FF);

  static const Color primaryPink = Color(0xFFEC4899);
  static const Color primaryPinkDark = Color(0xFFDB2777);
  static const Color primaryPinkLight = Color(0xFFFCE7F3);
  static const Color pinkSurface = Color(0xFFFDE8F1);

  // Aksen Pendukung
  static const Color skyBlue = Color(0xFF3B82F6);
  static const Color softViolet = Color(0xFF7C3AED);
  static const Color periwinkleBanner = Color(0xFFE0E7FF);
  static const Color lavenderSurface = Color(0xFFEDE9FE);

  // Gradien Khas Desain Lovable (Biru -> Ungu Lembut -> Pink)
  static const LinearGradient primaryActionGradient = LinearGradient(
    colors: [Color(0xFF3B82F6), Color(0xFF8B5CF6), Color(0xFFEC4899)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient coupleHeroGradient = LinearGradient(
    colors: [Color(0xFFEEF4FF), Color(0xFFFCE7F3)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient blueCardGradient = LinearGradient(
    colors: [Color(0xFF3B82F6), Color(0xFF2563EB)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient pinkCardGradient = LinearGradient(
    colors: [Color(0xFFEC4899), Color(0xFFDB2777)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient softAmbientGradient = LinearGradient(
    colors: [Color(0xFFF7F9FC), Color(0xFFFDF2F8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Tipografi
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textMuted = Color(0xFF94A3B8);

  // Semantik Status
  static const Color success = Color(0xFF10B981);
  static const Color successBg = Color(0xFFD1FAE5);

  static const Color warning = Color(0xFFF59E0B);
  static const Color warningBg = Color(0xFFFEF3C7);

  static const Color danger = Color(0xFFE11D48);
  static const Color dangerBg = Color(0xFFFFE4E6);

  // Legacy aliases
  static const Color terracotta = primaryBlue;
  static const Color terracottaDark = primaryBlueDark;
  static const Color terracottaLight = primaryBlueLight;
  static const Color roseAccent = primaryPink;
  static const Color sageGreen = skyBlue;
  static const Color creamCard = whiteSurface;
}
