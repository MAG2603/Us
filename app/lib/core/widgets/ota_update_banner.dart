import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/us_colors.dart';
import '../services/ota_update_service.dart';

/// Menampilkan dialog unduhan & instalasi APK in-place langsung dari GitHub Releases.
/// Dapat dipanggil dari layar mana saja (Login, Pairing, maupun Pengaturan Akun).
Future<void> showInAppOtaDownloadDialog(
  BuildContext context,
  WidgetRef ref, {
  required String apkUrl,
  required String versionLabel,
}) async {
  double progress = 0.0;
  String statusText = 'Menyiapkan pengunduhan...';
  bool waitingPermission = false;
  bool dialogOpen = true;
  StateSetter? dialogSetState;

  void safeSetDialogState(VoidCallback fn) {
    if (!dialogOpen || dialogSetState == null) return;
    dialogSetState!(fn);
  }

  final dialogFuture = showDialog<void>(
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
                if (waitingPermission) ...[
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () async {
                      try {
                        final svc = ref.read(otaUpdateServiceProvider);
                        final res = await svc.triggerNativeInstall('');
                        if (res == 'STARTED' && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      } catch (e) {
                        safeSetDialogState(() {
                          statusText = 'Gagal membuka pemasang: $e';
                        });
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Lanjutkan Pasang Update'),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Tutup'),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
  dialogFuture.whenComplete(() {
    dialogOpen = false;
    dialogSetState = null;
  });

  try {
    final svc = ref.read(otaUpdateServiceProvider);
    final result = await svc.downloadAndInstallApk(
      apkUrl: apkUrl,
      onProgress: (p, text) {
        safeSetDialogState(() {
          progress = p;
          statusText = text;
        });
      },
    );
    if (result == 'NEED_PERMISSION') {
      safeSetDialogState(() {
        waitingPermission = true;
        progress = 1.0;
        statusText =
            'Aktifkan izin "Instal aplikasi tidak dikenal", lalu ketuk tombol hijau di bawah untuk memasang update.';
      });
    } else {
      safeSetDialogState(() {
        waitingPermission = true;
        progress = 1.0;
        statusText =
            'Unduhan selesai (100%). Jika jendela instalasi belum muncul otomatis, ketuk tombol hijau di bawah.';
      });
    }
  } catch (e) {
    if (dialogOpen && context.mounted) {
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

/// Banner pembaruan otomatis yang muncul TANPA perlu login atau pairing
/// setiap kali ada rilis baru di GitHub Releases (`MAG2603/Us`).
class OtaUpdateBanner extends ConsumerWidget {
  final EdgeInsetsGeometry margin;

  const OtaUpdateBanner({
    super.key,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final otaRelease = ref.watch(latestOtaReleaseStreamProvider).value;
    if (otaRelease == null ||
        !otaRelease.isNewerThan(
          OtaUpdateService.currentBuildNumber,
          OtaUpdateService.currentVersionName,
        )) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: margin,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDF4),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF86EFAC),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF16A34A).withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.system_update_rounded,
                color: Color(0xFF15803D),
                size: 20,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Update v${otaRelease.versionText} tersedia',
                    style: const TextStyle(
                      color: Color(0xFF14532D),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 1),
                  const Text(
                    'Perbarui langsung tanpa login atau install ulang.',
                    style: TextStyle(
                      color: Color(0xFF166534),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () => showInAppOtaDownloadDialog(
                context,
                ref,
                apkUrl: otaRelease.apkDownloadUrl,
                versionLabel: otaRelease.versionText,
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: const Text(
                'Update',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
