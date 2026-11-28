# Skema Database Cloud Firestore — Aplikasi "Us"

Dokumen ini mendefinisikan struktur koleksi dan dokumen pada Cloud Firestore untuk paket **Firebase Spark (Gratis)** beserta aturan integritasnya.

## 1. `users/{uid}`
Menyimpan profil dasar setiap pengguna.
- `uid` (`string`): ID pengguna dari Firebase Auth.
- `email` (`string`): Alamat email pengguna.
- `displayName` (`string`, 1..50 karakter): Nama tampilan.
- `birthday` (`string?`, format `YYYY-MM-DD`): Tanggal ulang tahun pengguna.
- `activeCoupleId` (`string?`): ID ruang pasangan aktif (maksimal 1 ruang aktif).
- `partnerUid` (`string?`): UID pasangan aktif (diisi saat ruang pasangan berstatus `active`, digunakan untuk mempermudah pemeriksaan izin baca lokasi di Security Rules tanpa kueri berulang).
- `createdAt` (`timestamp`): Waktu pembuatan profil.
- `updatedAt` (`timestamp`): Waktu pembaruan terakhir.

## 2. `couples/{coupleId}`
Menyimpan metadata ruang bersama untuk tepat dua orang.
- `coupleId` (`string`): ID unik ruang pasangan.
- `memberUids` (`list<string>`, ukuran 1..2): Daftar UID anggota aktif.
- `memberNames` (`map<string, string>`): Ringkasan nama anggota per UID.
- `status` (`string`): `'pending'` (menunggu pasangan bergabung), `'active'` (2 anggota terhubung), atau `'disconnected'`.
- `relationshipStartDate` (`string`, format `YYYY-MM-DD`): Tanggal mulai hubungan / jadian.
- `timezone` (`string`): Zona waktu perhitungan tanggal (bawaan `'Asia/Jakarta'`).
- `savingsBalanceIdr` (`int`, `>= 0`): Proyeksi saldo tabungan bersama dalam Rupiah penuh.
- `savingsGoalTitle` (`string?`): Nama target tabungan bersama.
- `savingsGoalTargetIdr` (`int?`): Target nominal tabungan dalam Rupiah.
- `lastTransactionId` (`string?`): ID transaksi terakhir untuk validasi atomik `getAfter()` pada Security Rules.
- `createdAt` (`timestamp`): Waktu pembuatan ruang.
- `updatedAt` (`timestamp`): Waktu pembaruan terakhir.

## 3. `couples/{coupleId}/members/{uid}`
Subkoleksi keanggotaan pasangan.
- `uid` (`string`): UID anggota.
- `displayName` (`string`): Nama tampilan saat bergabung.
- `joinedAt` (`timestamp`): Waktu bergabung.
- `status` (`string`): `'active'` atau `'disconnected'`.

## 4. `invites/{inviteCodeHash}`
Koleksi undangan sekali pakai. ID dokumen adalah **SHA-256 hash** dari kode undangan.
- `inviteCodeHash` (`string`): Hash SHA-256 (64 karakter hex).
- `coupleId` (`string`): ID ruang pasangan yang mengundang.
- `creatorUid` (`string`): UID pembuat undangan.
- `creatorName` (`string`): Nama pembuat undangan.
- `status` (`string`): `'pending'`, `'accepted'`, atau `'revoked'`.
- `expiresAt` (`timestamp`): Waktu kedaluwarsa undangan (10 menit sejak dibuat).
- `createdAt` (`timestamp`): Waktu pembuatan.
- `acceptedByUid` (`string?`): UID pasangan yang menerima undangan.

## 5. `couples/{coupleId}/importantDates/{dateId}`
Subkoleksi tanggal penting bersama (Anniversary, Ulang Tahun, Tanggal Kustom).
- `dateId` (`string`): ID unik dokumen.
- `title` (`string`, 1..80 karakter): Nama momen / tanggal penting.
- `date` (`string`, format `YYYY-MM-DD`): Tanggal kalender.
- `category` (`string`): `'anniversary'`, `'birthday'`, atau `'custom'`.
- `isRecurringYearly` (`bool`): Apakah berulang setiap tahun.
- `reminderDaysBefore` (`list<int>`): Daftar hari pengingat sebelum hari-H (mis. `[7, 3, 1, 0]`).
- `note` (`string?`, maks 250 karakter): Catatan opsional.
- `isArchived` (`bool`): Status arsip.
- `createdByUid` (`string`): UID pembuat.
- `createdAt` (`timestamp`): Waktu dibuat.
- `updatedAt` (`timestamp`): Waktu diperbarui.

## 6. `couples/{coupleId}/transactions/{transactionId}`
Subkoleksi buku besar tabungan bersama (*append-only* / tidak dapat diedit atau dihapus).
- `transactionId` (`string`): Wajib sama dengan `idempotencyKey` untuk mencegah duplikasi.
- `idempotencyKey` (`string`): Kunci unik permintaan transaksi.
- `type` (`string`): `'deposit'`, `'withdrawal'`, `'reversal'`, atau `'adjustment'`.
- `amountIdr` (`int`, `> 0`): Nominal transaksi dalam bilangan bulat Rupiah.
- `balanceBeforeIdr` (`int`, `>= 0`): Saldo sebelum transaksi.
- `balanceAfterIdr` (`int`, `>= 0`): Saldo sesudah transaksi.
- `actorUid` (`string`): UID pencatat (wajib sama dengan `request.auth.uid`).
- `actorNameSnapshot` (`string`): Nama pencatat saat transaksi dibuat.
- `note` (`string`, maks 200 karakter): Keterangan transaksi.
- `status` (`string`): `'posted'`.
- `reversesTransactionId` (`string?`): ID transaksi asli apabila transaksi ini merupakan koreksi/pembalik (`reversal` atau `adjustment`).
- `createdAt` (`timestamp`): Server timestamp (`request.time`).

## 7. `users/{uid}/location/current`
Dokumen tunggal lokasi terkini pengguna (selalu di-*overwrite* untuk menghemat kuota tulis Firestore).
- `uid` (`string`): UID pemilik lokasi.
- `coupleId` (`string`): ID ruang pasangan aktif.
- `latitude` (`float`, `-90.0 .. 90.0`): Garis lintang.
- `longitude` (`float`, `-180.0 .. 180.0`): Garis bujur.
- `horizontalAccuracyMeters` (`float`, `>= 0`): Radius ketidakpastian akurasi dalam meter.
- `speedMetersPerSecond` (`float?`, `>= 0`): Kecepatan dalam m/detik.
- `headingDegrees` (`float?`, `0 .. 360`): Arah pergerakan dalam derajat.
- `altitudeMeters` (`float?`): Ketinggian dalam meter.
- `activityEstimate` (`string`): `'at_home'`, `'stationary'`, `'walking_likely'`, `'vehicle_likely'`, atau `'unknown'`.
- `isPrecisionReduced` (`bool`): `true` jika izin lokasi hanya *approximate* (perkiraan).
- `isMocked` (`bool`): Sinyal risiko lokasi palsu dari OS.
- `batteryLevel` (`int?`, `0 .. 100`): Persentase baterai opsional.
- `recordedAt` (`timestamp`): Waktu sampel diambil oleh sensor perangkat.
- `receivedAt` (`timestamp`): Waktu sampel diterima oleh server (`request.time`).

## 8. `users/{uid}/location/settings`
Pengaturan privasi berbagi lokasi milik pengguna.
- `uid` (`string`): UID pemilik.
- `coupleId` (`string?`): ID ruang pasangan aktif.
- `sharingEnabled` (`bool`): Apakah pengguna mengaktifkan berbagi lokasi (`false` secara bawaan).
- `homeLabel` (`string?`): Nama lokasi rumah (opsional).
- `homeLatitude` (`float?`): Lintang rumah untuk deteksi status *Di Rumah*.
- `homeLongitude` (`float?`): Bujur rumah.
- `homeRadiusMeters` (`float?`, `50 .. 500`): Radius geofence rumah dalam meter.
- `updatedAt` (`timestamp`): Waktu perubahan terakhir.
