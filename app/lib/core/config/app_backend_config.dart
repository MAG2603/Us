import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../firebase_options.dart';
import '../logging/safe_logger.dart';

/// Status kesiapan koneksi Firebase pada perangkat saat ini.
class AppBackendConfig {
  final bool isFirebaseAvailable;
  final String statusMessage;

  const AppBackendConfig({
    required this.isFirebaseAvailable,
    required this.statusMessage,
  });

  static Future<AppBackendConfig> initialize() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      SafeLogger.info('BackendConfig', 'Firebase berhasil diinisialisasi ke project us---database.');
      return const AppBackendConfig(
        isFirebaseAvailable: true,
        statusMessage: 'Terhubung ke Cloud Firestore (Firebase Spark - us---database)',
      );
    } catch (e) {
      SafeLogger.warn(
        'BackendConfig',
        'Inisialisasi Firebase gagal: $e. Beralih ke Local Persistence Mode.',
      );
      return const AppBackendConfig(
        isFirebaseAvailable: false,
        statusMessage:
            'Mode Lokal (Konfigurasi Firebase Spark belum aktif atau offline)',
      );
    }
  }
}

final appBackendConfigProvider = Provider<AppBackendConfig>((ref) {
  return const AppBackendConfig(
    isFirebaseAvailable: false,
    statusMessage: 'Belum diinisialisasi',
  );
});
