# Strategi Lokasi Real-Time Adaptif & Hemat Kuota — Aplikasi "Us"

## 1. Kejujuran Data Lokasi (Truthful Location Reporting)
Aplikasi **Us** tidak pernah mengklaim bahwa lokasi selalu diperbarui setiap detik atau selalu akurat hingga meter tertentu. Setiap titik lokasi selalu menampilkan:
1. **Radius Akurasi Horizontal (`horizontalAccuracyMeters`)**: Ditampilkan sebagai lingkaran ketidakpastian (*uncertainty circle*) di atas peta OpenStreetMap dan dilabeli secara jujur:
   - **Sangat Akurat (Excellent)**: `<= 5 m`
   - **Baik (Good)**: `> 5 m` s/d `15 m`
   - **Perkiraan (Approximate)**: `> 15 m` s/d `50 m`
   - **Akurasi Rendah (Poor)**: `> 50 m`
2. **Waktu Rekam (`recordedAt`) vs Waktu Diterima (`receivedAt`)**:
   - Kesegaran lokasi (*freshness*) dihitung dari kapan sensor GPS mengambil sampel, bukan dari apakah koneksi internet menyala:
     - **Baru saja (Fresh)**: `<= 30 detik`
     - **Tertunda (Delayed)**: `31 - 120 detik`
     - **Kedaluwarsa (Stale)**: `> 120 detik`
     - **Tidak Tersedia (Unavailable)**: Belum ada data atau berbagi lokasi dimatikan.

## 2. Kebijakan Sampling & Throttling Adaptif (Hemat Baterai & Firestore Spark)
Untuk menjaga agar pemakaian kuota tulis Firestore jauh di bawah batas gratis 20.000 *writes*/hari serta menjaga kesehatan baterai:
- **Saat Layar Peta Dibuka & Bergerak (Foreground Active)**:
  - Meminta akurasi tinggi (`LocationAccuracy.bestForNavigation` / `high`).
  - Mengunggah pembaruan ke dokumen `users/{uid}/location/current` hanya jika jarak berpindah `>= 10 meter` atau waktu berlalu `>= 10 detik` dengan perubahan bermakna.
- **Saat Bergerak di Latar Belakang (Background Moving)**:
  - Menggunakan `distanceFilter: 25` meter dan interval minimum pengiriman `30 detik`.
- **Saat Diam / Stasioner (Stationary)**:
  - Jika kecepatan mendekati `0 m/s` dan perpindahan di bawah ambang akurasi, pengiriman ke Firestore ditahan hingga terjadi perpindahan bermakna atau *heartbeat* setiap `3 - 5 menit`.
- **Saat Berbagi Lokasi Dimatikan (`sharingEnabled == false`)**:
  - Stream lokasi langsung dihentikan (`cancel()`) dan tidak ada koordinat yang diambil maupun dikirim.

## 3. Klasifikasi Aktivitas Konservatif
Aplikasi mengestimasi status aktivitas menggunakan kombinasi geofence rumah, kecepatan GPS (`speedMetersPerSecond`), perpindahan jarak antar sampel, dan akurasi horizontal:
- **Di Rumah (`at_home`)**: Jarak ke titik *Home Geofence* lebih kecil dari radius rumah DAN akurasi GPS memadai (`<= 50 m`).
- **Diam di Tempat (`stationary`)**: Kecepatan `< 0.5 m/s` (~1.8 km/jam) secara konsisten.
- **Kemungkinan Berjalan (`walking_likely`)**: Kecepatan antara `0.5 m/s` hingga `2.2 m/s` (~1.8 – 8 km/jam) dengan akurasi baik (`<= 25 m`).
- **Kemungkinan di Kendaraan (`vehicle_likely`)**: Kecepatan `>= 3.5 m/s` (>= 12.6 km/jam) dengan perpindahan konsisten. Tidak menebak motor atau mobil secara spesifik.
- **Status Tidak Diketahui (`unknown`)**: Jika akurasi buruk (`> 50 m`) atau sinyal tidak cukup.
