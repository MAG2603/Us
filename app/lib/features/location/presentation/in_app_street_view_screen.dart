import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../../app/theme/us_colors.dart';

/// Halaman Street View 360° interaktif di dalam aplikasi (In-App)
/// persis sesuai gaya tampilan Love8:
/// - Fullscreen WebGL Street View 360° panorama tanpa keluar aplikasi
/// - Top bar melayang: tombol kembali `<` lingkaran gelap transparan, nama & jam di tengah, tombol kompas di kanan
/// - Kartu putih melengkung di bawah dengan alamat lengkap hasil reverse geocoding
class InAppStreetViewScreen extends StatefulWidget {
  final double latitude;
  final double longitude;
  final String title;
  final String? placeName;

  const InAppStreetViewScreen({
    super.key,
    required this.latitude,
    required this.longitude,
    this.title = 'Lokasi Pasangan',
    this.placeName,
  });

  /// Mendaftarkan platform implementation secara eksplisit bila belum terdaftar
  static void ensurePlatformRegistered() {
    if (kIsWeb) return;
    if (WebViewPlatform.instance == null) {
      try {
        if (Platform.isAndroid) {
          AndroidWebViewPlatform.registerWith();
        } else if (Platform.isIOS || Platform.isMacOS) {
          WebKitWebViewPlatform.registerWith();
        }
      } catch (e) {
        debugPrint('[US-WARN] Registrasi WebViewPlatform otomatis dilewati: $e');
      }
    }
  }

  /// Helper untuk membuka Street View langsung di dalam aplikasi
  static Future<void> open(
    BuildContext context, {
    required double latitude,
    required double longitude,
    String title = 'Lokasi Pasangan',
    String? placeName,
  }) {
    ensurePlatformRegistered();
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => InAppStreetViewScreen(
          latitude: latitude,
          longitude: longitude,
          title: title,
          placeName: placeName,
        ),
      ),
    );
  }

  @override
  State<InAppStreetViewScreen> createState() => _InAppStreetViewScreenState();
}

class _InAppStreetViewScreenState extends State<InAppStreetViewScreen> {
  WebViewController? _controller;
  int _loadingProgress = 0;
  String? _address;
  bool _isLoadingAddress = true;

  static const String _cleanStreetViewScript = '''
    (function() {
      var hideCss = `
        /* 0. Banner / Dialog 'Buka Aplikasi' & Header Google pada Tampilan Mobile */
        .ml-persistent-promo-banner, .ruuNWe, div.zc8u2b, [role="dialog"], .pr3JU, div.FovMle,
        div[class*="promo"], div[class*="banner"], div[class*="dialog"],
        div.xFlaGc, div.cgzc7b, [aria-label*="Google" i], .sT82ee, .nwn5d,
        .ml-app-container:before,

        /* Sembunyikan kanvas overlay / fallback hitam tambahan dari Google Maps */
        canvas.JRr1M, canvas.Kh1Hec, canvas.OAEK9e,

        /* 1. Header, kotak pencarian, dan panel samping */
        [role="search"], #header, #omnibox-container, #searchbox, .searchbox,
        .tactile-searchbox-input, #runway-expand-button, .vasquette, #vasquette,
        .omnibox-container, .searchbox-shadow, [data-card-id="searchbox"],
        div.Owrmqf, div[jsaction*="titlecard"], div[role="navigation"],
        #titlecard, .widget-titlecard, .app-viewcard-strip, [data-card-id="titlecard"],
        div.widget-titlecard-title, .widget-titlecard-subtitle, .widget-titlecard-content,
        .section-hero-header-title-description, button.widget-titlecard-back-button,

        /* 2. Minimap (peta 2D kecil di pojok bawah) */
        #minimap, .widget-minimap, .widget-minimap-container,
        div[aria-label*="minimap" i], div[aria-label*="Peta interaktif" i], div[aria-label*="Interactive map" i],
        button[aria-label*="minimap" i], button[aria-label*="Luaskan" i], button[aria-label*="Expand" i],
        div.widget-minimap-shim, div[jsaction*="minimap"], div.F63Kk, div.bqcX3e, div[class*="minimap"],

        /* 3. Kontrol Kompas dan Zoom (+ / -) Google Maps */
        .compass, .widget-compass, .widget-zoom, #widget-zoom,
        div.TorxFf, div.GyRqef, div.B5aTzc, button.rM8v5b,
        div[aria-label*="Kompas" i], div[aria-label*="Compass" i],
        div[aria-label*="Perbesar" i], div[aria-label*="Perkecil" i], div[aria-label*="Zoom" i],
        div[jsaction*="compass"], div[jsaction*="zoom"],
        .app-vertical-widget-holder, .app-horizontal-widget-holder, div[class*="widget-holder"],

        /* 4. Carousel / runway / strip foto di bawah */
        div.wzj68e, div.PlF8V, [jsaction*="runway"], button[jsaction*="runway"],
        div[aria-label*="Laporkan" i], div[aria-label*="Report" i], .widget-expand-button,

        /* 5. Tombol share dan close bawaan Google Maps */
        [jsaction*="imageheader"], button[aria-label*="Tutup" i], button[aria-label*="Close" i],
        button[aria-label*="Bagikan" i], button[aria-label*="Share" i],
        button[aria-label*="Collapse" i], button[aria-label*="Menu" i],

        /* 6. Footer, watermark Google Maps, dan copyright */
        .scene-footer, #watermark, .widget-watermark,
        div.EtdG7d, div.H4v9Kb {
          display: none !important;
          visibility: hidden !important;
          opacity: 0 !important;
          pointer-events: none !important;
          width: 0 !important;
          height: 0 !important;
          position: absolute !important;
          left: -9999px !important;
          top: -9999px !important;
        }

        /* 7. Canvas & Scene Protection: Street View 360° Panorama HARUS 100% Tetap Terlihat Penuh */
        body, html, #content-container, #app-container, .ml-app-container {
          overflow: hidden !important;
          background: #000000 !important;
          width: 100% !important;
          height: 100% !important;
          margin: 0 !important;
          padding: 0 !important;
        }

        #scene, .widget-scene, div[jsaction*="scene.viewport"],
        canvas.widget-scene-canvas:not(.JRr1M):not(.Kh1Hec),
        div.D21QYe, div.UL7Qtf, div.Qyw4Zb, div[class*="scene"] {
          display: block !important;
          visibility: visible !important;
          opacity: 1 !important;
        }
      `;

      function applyClean() {
        var existing = document.getElementById('us-clean-streetview');
        if (!existing) {
          var style = document.createElement('style');
          style.id = 'us-clean-streetview';
          style.type = 'text/css';
          style.appendChild(document.createTextNode(hideCss));
          (document.head || document.documentElement).appendChild(style);
        }

        // Otomatis klik tombol 'Tetap gunakan web' jika dialog promo Google Maps muncul
        try {
          var dismissBtn = document.querySelector('button[jsaction*="dismiss_action"]');
          if (dismissBtn) {
            dismissBtn.click();
          } else {
            var allBtns = document.querySelectorAll('button, a, div[role="button"]');
            for (var b = 0; b < allBtns.length; b++) {
              var txt = (allBtns[b].innerText || allBtns[b].textContent || '').toLowerCase();
              if (txt.indexOf('tetap') !== -1 || txt.indexOf('stay') !== -1) {
                allBtns[b].click();
                break;
              }
            }
          }
        } catch(e) {}

        var selectors = [
          '.ml-persistent-promo-banner', '.ruuNWe', 'div.zc8u2b', '[role="dialog"]', '.pr3JU', 'div.FovMle',
          'div.xFlaGc', 'div.cgzc7b', '.sT82ee', '.nwn5d',
          'canvas.JRr1M', 'canvas.Kh1Hec', 'canvas.OAEK9e',
          '[role="search"]', '#header', '#omnibox-container', '#searchbox', '.searchbox',
          'div.Owrmqf', '[jsaction*="titlecard"]', 'div[role="navigation"]',
          '#titlecard', '.widget-titlecard', '.app-viewcard-strip',
          '#minimap', '.widget-minimap', '.widget-minimap-container',
          '[jsaction*="minimap"]', 'div.F63Kk', 'div.bqcX3e',
          'button[aria-label*="Luaskan" i]', 'button[aria-label*="Expand" i]',
          '.scene-footer', '#watermark', '.widget-watermark',
          'div.TorxFf', 'div.GyRqef', 'div.B5aTzc', 'button.rM8v5b',
          '.widget-zoom', '#widget-zoom', '.compass', '.widget-compass',
          '.app-vertical-widget-holder', '.app-horizontal-widget-holder',
          'div.wzj68e', 'div.PlF8V', '[jsaction*="runway"]',
          '[jsaction*="imageheader"]',
          'div.EtdG7d', 'div.H4v9Kb',
          'button[aria-label*="Tutup" i]', 'button[aria-label*="Close" i]',
          'button[aria-label*="Bagikan" i]', 'button[aria-label*="Share" i]',
          'div[aria-label*="Kompas" i]', 'div[aria-label*="Compass" i]',
          'div[aria-label*="Perbesar" i]', 'div[aria-label*="Zoom" i]',
          'div[aria-label*="minimap" i]'
        ];

        for (var s = 0; s < selectors.length; s++) {
          try {
            var els = document.querySelectorAll(selectors[s]);
            for (var i = 0; i < els.length; i++) {
              var el = els[i];
              // Sembunyikan kanvas overlay hitam
              if (el.classList && (el.classList.contains('JRr1M') || el.classList.contains('Kh1Hec') || el.classList.contains('OAEK9e'))) {
                el.style.setProperty('display', 'none', 'important');
                el.style.setProperty('visibility', 'hidden', 'important');
                continue;
              }
              // JANGAN sembunyikan canvas scene panorama utama!
              if (el.tagName === 'CANVAS' || (el.querySelector && el.querySelector('canvas:not(.JRr1M)'))) continue;
              el.style.setProperty('display', 'none', 'important');
              el.style.setProperty('visibility', 'hidden', 'important');
              el.style.setProperty('opacity', '0', 'important');
              el.style.setProperty('pointer-events', 'none', 'important');
            }
          } catch(e) {}
        }
      }

      applyClean();

      try {
        var observer = new MutationObserver(function() {
          applyClean();
        });
        if (document.body) {
          observer.observe(document.body, { childList: true, subtree: true });
        } else {
          document.addEventListener('DOMContentLoaded', function() {
            observer.observe(document.body, { childList: true, subtree: true });
          });
        }
      } catch(e) {}

      var count = 0;
      var interval = setInterval(function() {
        applyClean();
        count++;
        if (count > 50) clearInterval(interval);
      }, 200);
    })();
  ''';

  String get _streetViewUrl =>
      'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=${widget.latitude},${widget.longitude}';

  @override
  void initState() {
    super.initState();
    _initController();
    _fetchAddress();
  }

  void _initController() {
    if (kIsWeb) return;
    InAppStreetViewScreen.ensurePlatformRegistered();
    if (WebViewPlatform.instance == null) return;

    try {
      late final WebViewController controller;
      controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..setUserAgent(
          // User-agent Chrome Mobile agar Google Maps merender kanvas WebGL 360° secara penuh (edge-to-edge),
          // tanpa menyisakan ruang kotak hitam di pojok kiri atas yang sebelumnya terjadi akibat desktop scissor optimization.
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (progress) {
              if (mounted) {
                setState(() => _loadingProgress = progress);
              }
              if (progress >= 30) {
                try {
                  controller.runJavaScript(_cleanStreetViewScript);
                } catch (_) {}
              }
            },
            onPageStarted: (_) {
              if (mounted) {
                setState(() => _loadingProgress = 15);
              }
              try {
                controller.runJavaScript(_cleanStreetViewScript);
              } catch (_) {}
            },
            onPageFinished: (_) {
              if (mounted) {
                setState(() => _loadingProgress = 100);
              }
              // Sembunyikan seluruh elemen luar Google Maps agar menjadi Street View murni fullscreen seperti Love8
              try {
                controller.runJavaScript(_cleanStreetViewScript);
              } catch (_) {}
            },
            onNavigationRequest: (NavigationRequest request) {
              final url = request.url;
              // Blokir scheme dan tautan yang melempar keluar aplikasi ke Google Maps App / Play Store
              if (url.startsWith('intent://') ||
                  url.startsWith('market://') ||
                  url.startsWith('geo:') ||
                  url.startsWith('maps:') ||
                  url.contains('maps.app.goo.gl')) {
                return NavigationDecision.prevent;
              }
              if (url.startsWith('http://') || url.startsWith('https://')) {
                return NavigationDecision.navigate;
              }
              return NavigationDecision.prevent;
            },
            onWebResourceError: (error) {
              debugPrint('[StreetView] Resource info: ${error.description}');
            },
          ),
        )
        ..loadRequest(Uri.parse(_streetViewUrl));

      if (!kIsWeb && Platform.isAndroid) {
        if (controller.platform is AndroidWebViewController) {
          final androidController =
              controller.platform as AndroidWebViewController;
          androidController.setMediaPlaybackRequiresUserGesture(false);
          androidController.setGeolocationEnabled(true);
        }
      }

      if (mounted) {
        setState(() {
          _controller = controller;
        });
      }
    } catch (e) {
      debugPrint('[US-WARN] Inisialisasi WebViewController StreetView: $e');
    }
  }

  Future<void> _fetchAddress() async {
    if (kIsWeb) {
      if (mounted) {
        setState(() {
          _address = widget.placeName ??
              '${widget.latitude.toStringAsFixed(5)}, ${widget.longitude.toStringAsFixed(5)}';
          _isLoadingAddress = false;
        });
      }
      return;
    }

    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final request = await client.getUrl(
        Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=${widget.latitude}&lon=${widget.longitude}&zoom=18&addressdetails=1',
        ),
      );
      request.headers.set('User-Agent', 'UsApp/1.0 (com.uscompanion.us_app)');
      final response = await request.close();
      if (response.statusCode == 200) {
        final body = await response.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final displayName = data['display_name'] as String?;
        if (mounted && displayName != null && displayName.isNotEmpty) {
          setState(() {
            _address = displayName;
            _isLoadingAddress = false;
          });
          return;
        }
      }
    } catch (e) {
      debugPrint('[StreetView] Gagal mengambil detail alamat: $e');
    }
    if (mounted) {
      setState(() {
        _address = widget.placeName ??
            '${widget.latitude.toStringAsFixed(5)}, ${widget.longitude.toStringAsFixed(5)}';
        _isLoadingAddress = false;
      });
    }
  }

  Future<void> _openExternalBackup() async {
    final uri = Uri.parse(_streetViewUrl);
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 1. Penampil Fullscreen WebGL Street View 360° Panorama
          if (_controller != null)
            Positioned.fill(
              child: WebViewWidget(controller: _controller!),
            )
          else if (kIsWeb)
            Positioned.fill(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.streetview_rounded,
                        color: UsColors.primaryPink,
                        size: 56,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Street View 360° Interaktif',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Di ponsel (Android/iOS), penampil 360° berjalan langsung di dalam aplikasi Us.\nPada web browser, gunakan tombol di bawah.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: _openExternalBackup,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: UsColors.primaryBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Buka Street View di Tab Baru'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            const Center(
              child: CircularProgressIndicator(color: UsColors.primaryPink),
            ),

          // 2. Garis Loading Bar Halus di Puncak Layar
          if (_loadingProgress < 100)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: LinearProgressIndicator(
                  value: _loadingProgress / 100.0,
                  backgroundColor: Colors.transparent,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    UsColors.primaryPink,
                  ),
                  minHeight: 2.5,
                ),
              ),
            ),

          // 3. Bilah Atas Melayang Persis Sesuai Desain Love8
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    // Tombol Kembali Melingkar Gelap Transparan
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.38),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                    ),

                    // Judul di Tengah: "Us" & Jam Terkini
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              shadows: [
                                Shadow(
                                  color: Colors.black54,
                                  blurRadius: 6,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 1),
                          Text(
                            timeStr,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              shadows: const [
                                Shadow(
                                  color: Colors.black54,
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Tombol Kompas / Refresh Melingkar Gelap Transparan
                    GestureDetector(
                      onTap: () => _controller?.reload(),
                      onLongPress: _openExternalBackup,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.38),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.explore_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 4. Kartu Putih Melengkung di Bawah Persis Sesuai Love8 (Alamat Lengkap Bersih & Rapi)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(22),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                18 + MediaQuery.paddingOf(context).bottom,
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Handle Bar Abu-abu Lembut di Tengah
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Teks Alamat Lengkap Sesuai Tampilan Love8
                    InkWell(
                      onLongPress: _openExternalBackup,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      child: Text(
                        _address ??
                            (_isLoadingAddress
                                ? 'Mencari alamat lokasi...'
                                : widget.title),
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
