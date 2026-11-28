# Us — Aplikasi Pendamping Pribadi Berdua (Flutter + Firebase Spark Plan)

**Us** adalah aplikasi mobile lintas platform (Android & iOS) yang dirancang khusus untuk **tepat dua orang (pasangan)** dengan prinsip privasi utama (*consent-first*), kejujuran data lokasi, serta pengelolaan tabungan bersama yang aman dan dapat diaudit.

Seluruh komponen dalam proyek ini menggunakan layanan **100% Gratis (Rp 0) & Open Source** tanpa memerlukan akun penagihan (*billing account* / kartu kredit).

---

## Fitur Utama yang Telah Diimplementasikan

1. **Autentikasi & Ruang Pasangan (Maksimal 2 Akun):**
   - Pendaftaran dan masuk menggunakan Email & Password (`Firebase Auth`).
   - Pembuatan *Couple Space* dengan kode undangan 8 karakter sekali pakai (*single-use*) yang di-hash dengan **SHA-256** dan kedaluwarsa dalam 10 menit.
   - Penolakan otomatis untuk akun ke-3 baik di lapisan domain maupun di `firestore.rules`.
2. **Berbagi Lokasi Real-Time Adaptif & Jujur (`flutter_map` + OpenStreetMap):**
   - Peta interaktif gratis tanpa API key berbayar.
   - Menampilkan koordinat, **lingkaran radius akurasi horizontal (`± meter`)**, kecepatan (`km/jam`), arah mata angin, waktu perekaman perangkat (`recordedAt`), serta label kesegaran lokasi (*Baru Saja / Segar ≤30 dtk*, *Tertunda 31–120 dtk*, *Kedaluwarsa >120 dtk*).
   - Estimasi status aktivitas konservatif: *Di Rumah* (dengan *Home Geofence*), *Diam di Tempat*, *Kemungkinan Berjalan*, atau *Kemungkinan di Kendaraan*.
   - **Adaptive Quota Guard**: Menulis hanya ke satu dokumen `users/{uid}/location/current` (ditimpa/*overwrite*) saat ada perpindahan bermakna agar hemat baterai dan kuota gratis Firestore (20.000 *writes*/hari).
3. **Pengingat Tanggal Penting (Moments) & Notifikasi Lokal:**
   - Penghitung jumlah hari kebersamaan (*Days Together*) dan hitung mundur menuju *Anniversary* berikutnya (mendukung tahun kabisat 29 Februari & zona waktu `Asia/Jakarta`).
   - Kalender ulang tahun dan tanggal penting kustom dengan pengingat lokal otomatis (`flutter_local_notifications`) pada H-7, H-3, H-1, dan Hari-H pukul 08:30 WIB.
4. **Tabungan Bersama (Shared Savings Ledger Atomik):**
   - **Satu saldo gabungan** dalam bilangan bulat Rupiah (`int` IDR).
   - Pencatatan Pemasukan (*Deposit*) dan Pengeluaran (*Withdrawal*) dengan `idempotencyKey` (anti-duplikasi saat koneksi lambat).
   - Buku besar bersifat **Append-Only** (tidak dapat diedit/dihapus diam-diam). Koreksi dilakukan melalui entri pembalik (*Reversal / Adjustment*) yang terhubung ke ID transaksi asli.
   - Divalidasi secara atomik menggunakan `getAfter()` pada [firestore.rules](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/firestore.rules) tanpa memerlukan Cloud Functions berbayar.
5. **Profil, Privasi, & Siklus Hidup Data:**
   - Kontrol jeda/matikan berbagi lokasi kapan saja, tombol hapus lokasi terakhir, ekspor data & buku besar ke format JSON, serta pemutusan ruang pasangan (*Disconnect*).

---

## Cara Menjalankan Aplikasi di Komputer Lokal

Aplikasi ini dilengkapi dengan **Dual-Backend Mode**:
- Jika Anda langsung menjalankannya sekarang (sebelum menghubungkan proyek Firebase), aplikasi otomatis berjalan dalam **Mode Penyimpanan Lokal Terisolasi** sehingga Anda dapat langsung menguji seluruh layar, simulasi lokasi di peta, tanggal penting, dan buku besar tabungan di Emulator/Simulator atau perangkat fisik.
- Begitu Anda menghubungkan proyek **Firebase Spark Plan** gratis Anda, aplikasi otomatis beralih ke **Cloud Firestore & Firebase Auth Real-Time**.

### 1. Menjalankan Langsung untuk Pengujian Lokal

Buka terminal pada direktori proyek, lalu jalankan:

```bash
cd app
flutter pub get
flutter analyze
flutter test
flutter run
```

### 2. Menghubungkan ke Proyek Firebase Spark Plan (Rp 0 / Tanpa Billing)

Untuk menyinkronkan aplikasi secara *real-time* antara ponsel Anda dan ponsel pasangan Anda:

1. Buka [Firebase Console](https://console.firebase.google.com/) dan klik **Create a project** (tetap gunakan **Spark Plan / Gratis**, jangan tambahkan kartu kredit).
2. Di menu **Build > Authentication**, klik **Get started**, lalu aktifkan **Email/Password**.
3. Di menu **Build > Firestore Database**, klik **Create database**, pilih lokasi terdekat (mis. `asia-southeast2` Jakarta), dan mulai dalam **Production mode**.
4. Pasang FlutterFire CLI dan hubungkan proyek Anda:
   ```bash
   dart pub global activate flutterfire_cli
   cd app
   flutterfire configure
   ```
5. Terapkan aturan keamanan [firestore.rules](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/firestore.rules) dan indeks [firestore.indexes.json](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/firestore.indexes.json) melalui Firebase Console (tab **Firestore > Rules**) atau menggunakan perintah:
   ```bash
   npx firebase-tools deploy --only firestore:rules,firestore:indexes
   ```

---

## Struktur Direktori Proyek

- [PRD.md](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/PRD.md), [security.md](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/security.md), [implementation_plan.md](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/implementation_plan.md) — Dokumen spesifikasi utama.
- [firestore.rules](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/firestore.rules) — Aturan keamanan Cloud Firestore (deny by default, batas 2 anggota, consent lokasi, dan validasi atomik `getAfter()` untuk tabungan bersama).
- [docs/architecture.md](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/docs/architecture.md) — Dokumentasi arsitektur bebas biaya.
- [docs/database_schema.md](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/docs/database_schema.md) — Dokumentasi skema koleksi Firestore.
- [docs/location_strategy.md](file:///Users/mohammadaffan/Library/Mobile%20Documents/com~apple~CloudDocs/Documents/Pemrograman/Us/docs/location_strategy.md) — Dokumentasi kejujuran akurasi & *throttling* lokasi adaptif.
- `app/lib/` — Kode sumber aplikasi Flutter (terorganisasi rapi dalam `app/`, `core/`, dan `features/{auth,couple,home,location,moments,savings,profile}`).
