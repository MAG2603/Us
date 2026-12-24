import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/auth_and_couple_repository.dart';
import '../config/app_backend_config.dart';
import '../logging/safe_logger.dart';

/// Model informasi rilis pembaruan aplikasi OTA (Over-The-Air) yang disinkronkan
/// antar perangkat pasangan melalui Firestore (`couples/{coupleId}/importantDates/__ota_release__`).
class OtaReleaseInfo {
  final String versionText;
  final int buildNumber;
  final String apkDownloadUrl;
  final DateTime publishedAt;

  const OtaReleaseInfo({
    required this.versionText,
    required this.buildNumber,
    required this.apkDownloadUrl,
    required this.publishedAt,
  });

  bool isNewerThan(int currentBuildNumber, String currentVersionText) {
    if (apkDownloadUrl.trim().isEmpty) return false;
    if (buildNumber > currentBuildNumber) return true;
    return versionText.trim() != currentVersionText.trim() &&
        buildNumber >= currentBuildNumber;
  }
}

/// Layanan Pembaruan Aplikasi Langsung di Dalam Aplikasi (In-App OTA Updater):
/// - Mendeteksi versi baru secara real-time di kedua perangkat pasangan.
/// - Mengonversi tautan Google Drive / GitHub / Dropbox / Direct URL menjadi stream unduhan APK langsung.
/// - Mengunduh file APK dengan indikator progres (%) di dalam aplikasi.
/// - Memicu Native Android Package Installer (`FileProvider`) untuk melakukan **In-Place Update (Timpa Langsung)**
///   tanpa menghapus aplikasi lama, tanpa kehilangan sesi login, dan tanpa mereset izin lokasi.
class OtaUpdateService {
  static const String currentVersionName = '1.0.21';
  static const int currentBuildNumber = 22;
  static const String currentFullVersion = '$currentVersionName+$currentBuildNumber';
  static const String githubOwner = 'MAG2603';
  static const String githubRepo = 'Us';
  static const String githubLatestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static const String githubLatestApkDownloadUrl =
      'https://github.com/$githubOwner/$githubRepo/releases/latest/download/Us-App-Release.apk';
  static const String _kOtaDocId = '__ota_release__';

  static const MethodChannel _nativeChannel =
      MethodChannel('com.uscompanion.us_app/custom_notification');

  final bool isFirebaseAvailable;

  const OtaUpdateService({required this.isFirebaseAvailable});

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Mengecek rilis terbaru secara otomatis dari GitHub Releases (`MAG2603/Us`).
  /// Format tag yang didukung: `v1.0.8+9`, `1.0.8+9`, atau `v1.0.8`.
  static OtaReleaseInfo? parseGitHubReleaseJson(Map<String, dynamic> json) {
    final rawTag = (json['tag_name'] as String? ?? '').trim();
    if (rawTag.isEmpty) return null;
    final cleanTag = rawTag.startsWith('v') || rawTag.startsWith('V')
        ? rawTag.substring(1).trim()
        : rawTag;

    String verName = cleanTag;
    int buildNum = currentBuildNumber;
    final plusIdx = cleanTag.indexOf('+');
    if (plusIdx != -1) {
      verName = cleanTag.substring(0, plusIdx).trim();
      buildNum =
          int.tryParse(cleanTag.substring(plusIdx + 1).trim()) ??
          currentBuildNumber;
    } else {
      // Jika tag seperti v1.0.8 tanpa +build, hitung apakah semver lebih tinggi
      final parts = verName.split('.');
      final curParts = currentVersionName.split('.');
      if (parts.length >= 3 && curParts.length >= 3) {
        final maj = int.tryParse(parts[0]) ?? 1;
        final min = int.tryParse(parts[1]) ?? 0;
        final pat = int.tryParse(parts[2]) ?? 0;
        final cMaj = int.tryParse(curParts[0]) ?? 1;
        final cMin = int.tryParse(curParts[1]) ?? 0;
        final cPat = int.tryParse(curParts[2]) ?? 0;
        if (maj > cMaj ||
            (maj == cMaj && min > cMin) ||
            (maj == cMaj && min == cMin && pat > cPat)) {
          buildNum = currentBuildNumber + 1;
        }
      }
    }

    String? downloadUrl;
    final assets = json['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is Map) {
          final browserUrl = (item['browser_download_url'] as String? ?? '').trim();
          final assetName = (item['name'] as String? ?? '').toLowerCase();
          final state = (item['state'] as String? ?? 'uploaded').toLowerCase();
          if (browserUrl.isNotEmpty &&
              assetName.endsWith('.apk') &&
              state == 'uploaded') {
            downloadUrl = browserUrl;
            break;
          }
        }
      }
    }
    // Jangan pernah menawarkan rilis yang aset APK-nya belum selesai terunggah
    if (downloadUrl == null || downloadUrl.isEmpty) {
      return null;
    }

    final publishedStr = json['published_at'] as String?;
    final publishedAt =
        (publishedStr != null ? DateTime.tryParse(publishedStr) : null) ??
        DateTime.now();

    return OtaReleaseInfo(
      versionText: verName,
      buildNumber: buildNum,
      apkDownloadUrl: downloadUrl,
      publishedAt: publishedAt,
    );
  }

  Future<OtaReleaseInfo?> fetchGitHubLatestRelease() async {
    if (kIsWeb) return null;
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(githubLatestReleaseApiUrl));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('Cache-Control', 'no-cache');
      req.headers.set('User-Agent', 'UsApp-OTA-Updater/1.0 ($githubOwner/$githubRepo)');
      final res = await req.close();
      if (res.statusCode != HttpStatus.ok) return null;
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      return parseGitHubReleaseJson(data);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Memantau informasi rilis OTA terbaru secara otomatis dari GitHub Releases (`MAG2603/Us`)
  /// dan menyinkronkannya juga dengan kanal Firestore ruang pasangan.
  Stream<OtaReleaseInfo?> watchLatestRelease(String? coupleId) async* {
    // 1. Cek langsung dari GitHub Releases API (MAG2603/Us) secara otomatis
    final ghRelease = await fetchGitHubLatestRelease();
    if (ghRelease != null) {
      yield ghRelease;
    }

    if (!isFirebaseAvailable || coupleId == null || coupleId.isEmpty) {
      return;
    }

    yield* _firestore
        .collection('couples')
        .doc(coupleId)
        .collection('importantDates')
        .doc(_kOtaDocId)
        .snapshots()
        .asyncMap((snap) async {
          final latestGh = await fetchGitHubLatestRelease() ?? ghRelease;
          if (!snap.exists || snap.data() == null) {
            return latestGh;
          }
          final data = snap.data()!;
          final rawTitle = (data['title'] as String? ?? '').trim();
          final rawUrl = (data['note'] as String? ?? '').trim();
          if (!rawTitle.startsWith('OTA:') || rawUrl.isEmpty) {
            return latestGh;
          }

          final verPart = rawTitle.substring(4).trim();
          final plusIdx = verPart.indexOf('+');
          String verName = verPart;
          int buildNum = currentBuildNumber;
          if (plusIdx != -1) {
            verName = verPart.substring(0, plusIdx).trim();
            buildNum =
                int.tryParse(verPart.substring(plusIdx + 1).trim()) ??
                currentBuildNumber;
          }

          DateTime pubAt = DateTime.now();
          final rawUpdated = data['updatedAt'] ?? data['createdAt'];
          if (rawUpdated is Timestamp) {
            pubAt = rawUpdated.toDate();
          }

          final firestoreRelease = OtaReleaseInfo(
            versionText: verName,
            buildNumber: buildNum,
            apkDownloadUrl: rawUrl,
            publishedAt: pubAt,
          );
          if (latestGh != null &&
              latestGh.buildNumber > firestoreRelease.buildNumber) {
            return latestGh;
          }
          return firestoreRelease;
        })
        .handleError((_) {});
  }

  /// Mempublikasikan tautan update APK baru ke ruang pasangan agar kedua HP (Anda & pasangan)
  /// langsung menerima tombol "Perbarui Sekarang" tanpa perlu kirim file manual.
  Future<void> publishOtaRelease({
    required String coupleId,
    required String creatorUid,
    required String versionName,
    required int buildNumber,
    required String apkUrl,
  }) async {
    if (!isFirebaseAvailable || coupleId.isEmpty) return;
    final cleanUrl = normalizeDirectDownloadUrl(apkUrl.trim());
    if (cleanUrl.isEmpty || cleanUrl.length > 250) {
      throw ArgumentError(
        'URL unduhan APK tidak valid atau terlalu panjang (maks 250 karakter).',
      );
    }
    final cleanVer = versionName.trim().isEmpty
        ? currentVersionName
        : versionName.trim();
    final title = 'OTA:$cleanVer+$buildNumber';
    final now = DateTime.now();
    final dateIso =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    await _firestore
        .collection('couples')
        .doc(coupleId)
        .collection('importantDates')
        .doc(_kOtaDocId)
        .set({
          'dateId': _kOtaDocId,
          'title': title.length > 80 ? title.substring(0, 80) : title,
          'date': dateIso,
          'category': 'custom',
          'note': cleanUrl,
          'createdByUid': creatorUid,
          'isRecurringYearly': false,
          'isArchived': true,
          'reminderDaysBefore': const <int>[],
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  /// Mengubah tautan berbagi (Google Drive / Dropbox) menjadi URL unduhan langsung (direct binary link).
  static String normalizeDirectDownloadUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';

    // Deteksi link Google Drive: https://drive.google.com/file/d/<FILE_ID>/view...
    final driveFileMatch = RegExp(
      r'drive\.google\.com\/file\/d\/([a-zA-Z0-9_-]+)',
    ).firstMatch(trimmed);
    if (driveFileMatch != null) {
      final fileId = driveFileMatch.group(1);
      return 'https://drive.usercontent.google.com/download?id=$fileId&export=download&confirm=t';
    }

    // Deteksi link Google Drive open?id=<FILE_ID>
    final driveIdMatch = RegExp(
      r'drive\.google\.com\/.*[?&]id=([a-zA-Z0-9_-]+)',
    ).firstMatch(trimmed);
    if (driveIdMatch != null && !trimmed.contains('export=download')) {
      final fileId = driveIdMatch.group(1);
      return 'https://drive.usercontent.google.com/download?id=$fileId&export=download&confirm=t';
    }

    // Deteksi link Dropbox: ubah dl=0 menjadi dl=1
    if (trimmed.contains('dropbox.com') && trimmed.contains('dl=0')) {
      return trimmed.replaceAll('dl=0', 'dl=1');
    }

    return trimmed;
  }

  /// Mengunduh file APK langsung di dalam aplikasi dan memicu pemasang sistem Android (In-Place Update).
  Future<String> downloadAndInstallApk({
    required String apkUrl,
    required void Function(double progress, String statusText) onProgress,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError(
        'Pembaruan APK langsung hanya didukung pada perangkat Android.',
      );
    }

    var effectiveUrl = apkUrl;
    // Selalu cek ulang rilis terbaru dari GitHub tepat sebelum mengunduh
    // agar perangkat tidak mengunduh URL versi lama yang sempat tersimpan di memori.
    if (effectiveUrl.contains('github.com/$githubOwner/$githubRepo/')) {
      final freshLatest = await fetchGitHubLatestRelease();
      if (freshLatest != null &&
          freshLatest.isNewerThan(currentBuildNumber, currentVersionName)) {
        effectiveUrl = freshLatest.apkDownloadUrl;
      }
    }

    final directUrl = normalizeDirectDownloadUrl(effectiveUrl);
    if (directUrl.isEmpty) {
      throw ArgumentError('URL pembaruan APK kosong.');
    }

    onProgress(0.02, 'Menghubungi server pembaruan...');

    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 20);
    try {
      Uri currentUri = Uri.parse(directUrl);
      HttpClientResponse? response;

      // Ikuti hingga 5 redirect (misal dari GitHub Release / Google Drive CDN)
      for (int redirectCount = 0; redirectCount < 5; redirectCount++) {
        final request = await client.getUrl(currentUri);
        request.followRedirects = false;
        request.headers.set('User-Agent', 'UsApp-OTA-Updater/1.0');
        final res = await request.close();
        if (res.isRedirect ||
            res.statusCode == HttpStatus.movedPermanently ||
            res.statusCode == HttpStatus.found ||
            res.statusCode == HttpStatus.seeOther ||
            res.statusCode == HttpStatus.temporaryRedirect ||
            res.statusCode == HttpStatus.permanentRedirect) {
          final location = res.headers.value(HttpHeaders.locationHeader);
          if (location == null) break;
          currentUri = currentUri.resolve(location);
          continue;
        }
        response = res;
        break;
      }

      if (response == null || response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Gagal mengunduh APK (HTTP ${response?.statusCode ?? 'Timeout'}).',
        );
      }

      final totalBytes = response.contentLength;
      String? savePath;
      try {
        savePath = await _nativeChannel.invokeMethod<String>(
          'getOtaApkSavePath',
        );
      } catch (_) {}
      final outFile = File(
        (savePath != null && savePath.isNotEmpty)
            ? savePath
            : '${Directory.systemTemp.path}/Us-App-Update.apk',
      );
      if (await outFile.exists()) {
        await outFile.delete();
      }

      final sink = outFile.openWrite();
      int receivedBytes = 0;
      List<int> firstBytes = [];

      await for (final chunk in response) {
        if (firstBytes.length < 4) {
          for (final b in chunk) {
            if (firstBytes.length < 4) firstBytes.add(b);
          }
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          final ratio = (receivedBytes / totalBytes).clamp(0.05, 0.98);
          final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
          onProgress(ratio, 'Mengunduh pembaruan... $mbDone / $mbTotal MB');
        } else {
          final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          onProgress(0.5, 'Mengunduh pembaruan... $mbDone MB');
        }
      }
      await sink.flush();
      await sink.close();

      // Verifikasi magic header ZIP/APK ('P', 'K' = 0x50, 0x4B)
      if (firstBytes.length < 2 ||
          firstBytes[0] != 0x50 ||
          firstBytes[1] != 0x4B) {
        await outFile.delete();
        throw const FormatException(
          'Tautan tersebut tidak mengarah ke file APK langsung (mungkin halaman web). Pastikan menggunakan Direct Download Link.',
        );
      }

      onProgress(1.0, 'Memulai pemasangan pembaruan...');
      return await triggerNativeInstall(outFile.path);
    } finally {
      client.close();
    }
  }

  Future<String> triggerNativeInstall(String filePath) async {
    try {
      final res = await _nativeChannel.invokeMethod<String>(
        'installApkFile',
        {'filePath': filePath},
      );
      return res ?? 'STARTED';
    } catch (e) {
      SafeLogger.warn('OTA', 'Gagal memanggil native installApkFile: $e');
      rethrow;
    }
  }
}

final otaUpdateServiceProvider = Provider<OtaUpdateService>((ref) {
  final config = ref.watch(appBackendConfigProvider);
  return OtaUpdateService(isFirebaseAvailable: config.isFirebaseAvailable);
});

final latestOtaReleaseStreamProvider = StreamProvider<OtaReleaseInfo?>((ref) {
  final coupleId = ref.watch(
    activeCoupleStreamProvider.select((async) => async.value?.coupleId),
  );
  final service = ref.watch(otaUpdateServiceProvider);
  return service.watchLatestRelease(coupleId);
});
