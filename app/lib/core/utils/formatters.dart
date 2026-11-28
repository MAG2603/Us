import 'package:intl/intl.dart';

/// Utilitas pemformatan mata uang Rupiah (IDR) dan perhitungan tanggal kalender.
/// Sesuai PRD Section 5.3 & 5.4:
/// - Nominal IDR selalu berupa bilangan bulat (`int`), tidak pernah `double` / floating-point.
/// - Perhitungan hari hubungan & anniversary menangani tahun kabisat (29 Februari) dan batas hari kalender.
class Formatters {
  Formatters._();

  static final NumberFormat _idrFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  /// Memformat integer Rupiah menjadi teks seperti "Rp 1.250.000".
  static String formatIdr(int amountIdr, {bool showSign = false}) {
    final formatted = _idrFormat.format(amountIdr.abs());
    if (showSign && amountIdr > 0) {
      return '+$formatted';
    }
    if (amountIdr < 0) {
      return '-$formatted';
    }
    return formatted;
  }

  /// Mengubah string tanggal `YYYY-MM-DD` menjadi objek `DateTime` tanggal kalender lokal (jam 00:00:00).
  static DateTime parseCalendarDate(String isoDateString) {
    final parts = isoDateString.split('-');
    if (parts.length != 3) {
      throw FormatException('Format tanggal harus YYYY-MM-DD: $isoDateString');
    }
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    return DateTime(year, month, day);
  }

  /// Mem-parsing tanggal kalender ISO secara aman (mengembalikan null jika string kosong atau tidak valid).
  static DateTime? tryParseCalendarDate(String? isoDateString) {
    if (isoDateString == null || isoDateString.isEmpty) return null;
    try {
      return parseCalendarDate(isoDateString);
    } catch (_) {
      return null;
    }
  }

  /// Mengubah `DateTime` menjadi format `YYYY-MM-DD`.
  static String toIsoDateString(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Memformat tanggal menjadi tampilan ramah Bahasa Indonesia (contoh: "7 Nov 2026").
  static String formatReadableDate(DateTime date) {
    const months = [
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
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  /// Memformat tanggal dan waktu lengkap (contoh: "7 Nov 2026, 19:35").
  static String formatDateTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final datePart = formatReadableDate(local);
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$datePart, $hour:$minute';
  }

  /// Memformat selisih waktu relatif secara jujur (contoh: "12 detik lalu", "4 menit lalu").
  static String formatRelativeAge(DateTime sampleTime, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final diff = current.difference(sampleTime);
    if (diff.isNegative || diff.inSeconds <= 3) {
      return 'Baru saja (${diff.inSeconds.clamp(0, 3)} dtk lalu)';
    }
    if (diff.inSeconds < 60) {
      return '${diff.inSeconds} detik lalu';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} menit lalu';
    }
    if (diff.inHours < 24) {
      return '${diff.inHours} jam lalu';
    }
    return '${diff.inDays} hari lalu';
  }

  /// Menghitung rincian durasi hubungan: tahun, bulan, hari, serta total bulan dan hari.
  static ({
    int totalDays,
    int totalMonths,
    int years,
    int months,
    int remainingDays,
  }) calculateRelationshipDuration(
    DateTime startDate, {
    DateTime? currentDate,
  }) {
    final now = currentDate ?? DateTime.now();
    final totalDays = calculateDaysTogether(startDate, currentDate: now);

    int y = now.year - startDate.year;
    int m = now.month - startDate.month;
    int d = now.day - startDate.day;

    if (d < 0) {
      m -= 1;
      final prevMonthDays = DateTime(now.year, now.month, 0).day;
      d += prevMonthDays;
    }
    if (m < 0) {
      y -= 1;
      m += 12;
    }

    final safeYears = y < 0 ? 0 : y;
    final safeMonths = m < 0 ? 0 : m;
    final safeDays = d < 0 ? 0 : d;
    final totalMonths = safeYears * 12 + safeMonths;

    return (
      totalDays: totalDays,
      totalMonths: totalMonths,
      years: safeYears,
      months: safeMonths,
      remainingDays: safeDays,
    );
  }

  /// Memformat tanggal dengan nama hari Bahasa Indonesia (contoh: "Kamis, 19 Nov 2026").
  static String formatFullIndonesianDate(DateTime dateTime) {
    const days = [
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];
    final local = dateTime.toLocal();
    final dayName = days[local.weekday - 1];
    return '$dayName, ${formatReadableDate(local)}';
  }

  /// Menghitung jumlah hari kebersamaan berdasarkan kalender (termasuk tahun kabisat).
  /// Hari pertama jadian dihitung sebagai Hari ke-1 jika `inclusiveFirstDay = true`,
  /// atau selisih hari murni jika `false`. Kita tampilkan selisih hari kalender murni + informasi inklusif.
  static int calculateDaysTogether(
    DateTime startDate, {
    DateTime? currentDate,
  }) {
    final now = currentDate ?? DateTime.now();
    final startUtc = DateTime.utc(startDate.year, startDate.month, startDate.day);
    final todayUtc = DateTime.utc(now.year, now.month, now.day);
    final diff = todayUtc.difference(startUtc).inDays;
    return diff < 0 ? 0 : diff;
  }

  /// Menghitung tanggal terjadinya momen tahunan berikutnya (menangani tanggal 29 Februari pada tahun non-kabisat).
  static DateTime nextAnnualOccurrence(
    DateTime originalDate, {
    DateTime? referenceDate,
  }) {
    final ref = referenceDate ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);

    DateTime candidate = _safeDateInYear(
      ref.year,
      originalDate.month,
      originalDate.day,
    );
    if (candidate.isBefore(today)) {
      candidate = _safeDateInYear(
        ref.year + 1,
        originalDate.month,
        originalDate.day,
      );
    }
    return candidate;
  }

  /// Menghitung sisa hari menuju kemunculan tanggal tahunan berikutnya.
  static int daysUntilNextOccurrence(
    DateTime originalDate, {
    bool isRecurringYearly = true,
    DateTime? referenceDate,
  }) {
    final ref = referenceDate ?? DateTime.now();
    final todayUtc = DateTime.utc(ref.year, ref.month, ref.day);

    final target = isRecurringYearly
        ? nextAnnualOccurrence(originalDate, referenceDate: ref)
        : DateTime(originalDate.year, originalDate.month, originalDate.day);

    final targetUtc = DateTime.utc(target.year, target.month, target.day);
    return targetUtc.difference(todayUtc).inDays;
  }

  static bool isLeapYear(int year) {
    return (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
  }

  static DateTime _safeDateInYear(int year, int month, int day) {
    if (month == 2 && day == 29 && !isLeapYear(year)) {
      return DateTime(year, 2, 28);
    }
    return DateTime(year, month, day);
  }
}
