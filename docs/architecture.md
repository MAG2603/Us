# Dokumentasi Arsitektur Aplikasi "Us"

## 1. Prinsip Biaya Rp 0 (Zero-Cost / Free & Open Source)

Seluruh komponen dalam aplikasi **Us** dipilih agar tidak memerlukan biaya berlangganan, tidak membutuhkan kartu kredit (*billing account*), dan menghormati privasi kedua pengguna:

| Komponen | Teknologi yang Digunakan | Lisensi / Biaya |
|---|---|---|
| Framework Mobile | Flutter & Dart (Android & iOS) | Open Source (BSD-3) / Rp 0 |
| State Management | `flutter_riverpod` | Open Source (MIT) / Rp 0 |
| Navigasi | `go_router` | Open Source (BSD-3) / Rp 0 |
| Autentikasi | Firebase Authentication (Email & Password) | Gratis di Firebase Spark Plan |
| Database & Realtime | Cloud Firestore + Security Rules | Gratis di Firebase Spark Plan (1 GiB storage, 50rb reads/hari, 20rb writes/hari) |
| Peta & Geospasial | `flutter_map` + `latlong2` (OpenStreetMap / Carto tiles) | Open Source / Rp 0 (Tanpa API Key berbayar) |
| Lokasi Perangkat | `geolocator` (Android Fused Location & iOS Core Location) | Open Source (MIT) / Rp 0 |
| Pengingat & Notifikasi | `flutter_local_notifications` + `timezone` | Open Source (BSD-3) / Rp 0 |
| Penyimpanan Lokal | `shared_preferences` | Open Source (BSD-3) / Rp 0 |

## 2. Pemisahan Layer (Layered Feature-First Architecture)

Setiap fitur di dalam `app/lib/features/` dibagi ke dalam tiga lapisan yang jelas:
1. **`domain/`**: Model data murni (immutable classes), enum, dan logika bisnis (misalnya perhitungan hari bersama, klasifikasi status gerak, evaluasi kesegaran lokasi, dan validasi transaksi).
2. **`data/`**: Repository yang berkomunikasi dengan Cloud Firestore, Firebase Auth, penyimpanan lokal, atau layanan sistem operasi.
3. **`presentation/`**: Layar (Screens), komponen visual (Widgets), dan Riverpod Providers/Controllers yang mengelola state UI (`AsyncValue`).

## 3. Mode Berjalan (Firebase Live & Local Demo/Fallback)

Agar aplikasi dapat langsung diuji pada perangkat Android/iOS bahkan sebelum pengguna memasukkan file `google-services.json` / `GoogleService-Info.plist` dari akun Firebase pribadi mereka, arsitektur repository mendukung:
- **Mode Cloud Firestore (Utama)**: Aktif secara otomatis ketika konfigurasi Firebase tersedia.
- **Mode Lokal Terisolasi (Preview/Testing Mode)**: Memungkinkan pengujian alur UI, validasi form, kalkulasi tanggal, simulasi lokasi, dan buku besar tabungan secara lokal di perangkat sebelum disambungkan ke proyek Firebase Spark milik pengguna.
