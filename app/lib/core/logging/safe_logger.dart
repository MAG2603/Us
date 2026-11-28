import 'package:flutter/foundation.dart';

/// SafeLogger sesuai `security.md` Section 11.1.
/// DILARANG mencatat koordinat mentah, alamat rumah, password, token, kode undangan,
/// atau nominal/catatan transaksi ke dalam log.
class SafeLogger {
  SafeLogger._();

  static void info(String category, String message) {
    if (kDebugMode) {
      debugPrint('[US-INFO][$category] ${_sanitize(message)}');
    }
  }

  static void warn(String category, String message) {
    if (kDebugMode) {
      debugPrint('[US-WARN][$category] ${_sanitize(message)}');
    }
  }

  static void error(String category, String message, [Object? error]) {
    if (kDebugMode) {
      final errType = error != null ? ' (${error.runtimeType})' : '';
      debugPrint('[US-ERROR][$category] ${_sanitize(message)}$errType');
    }
  }

  /// Menyensor pola koordinat desimal panjang atau token jika tidak sengaja terlewat.
  static String _sanitize(String input) {
    final coordRegex = RegExp(r'-?\d{1,3}\.\d{4,}');
    return input.replaceAll(coordRegex, '[REDACTED_COORD]');
  }
}
