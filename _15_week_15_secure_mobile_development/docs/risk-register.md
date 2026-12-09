# Risk Register  Campus Notify

Daftar risiko yang **masih tersisa** setelah hardening Minggu 15, beserta
keputusan eksplisit untuk masing-masing. Risiko yang sudah ditutup tidak
diulang di sini; lihat `security-review.md` (SEC-001..SEC-008).

Skala: Likelihood (L) dan Impact (I) 1–5, skor = L × I.

## Ringkasan

| ID | Risiko | L | I | Skor | Keputusan | Pemilik rencana |
| --- | --- | --- | --- | --- | --- | --- |
| R-01 | Otorisasi & validasi hanya di klien | 4 | 5 | 20 | **Diterima sementara**  diblokir backend | Tim backend + mobile |
| R-02 | Tanpa certificate pinning | 3 | 4 | 12 | **Diterima** | Mobile, saat backend ada |
| R-03 | Rilis ditandatangani debug keystore | 2 | 5 | 10 | **Diterima**  untuk uji internal | Rilis |
| R-04 | Dependensi usang (Firebase mayor) | 3 | 3 | 9 | **Diterima**  dipantau | Mobile |
| R-05 | Cache payload FCM teks biasa | 3 | 2 | 6 | **Diterima** | Mobile |
| R-06 | Build rilis ter-obfuscate belum diuji manual menyeluruh | 2 | 3 | 6 | **Diterima**  dengan mitigasi | QA |
| R-07 | Satu perangkat uji saja | 2 | 2 | 4 | **Diterima** | QA |
| R-08 | Peta simbol tidak diarsipkan permanen | 2 | 4 | 8 | **Diterima**  dicatat sebagai syarat rilis | Rilis |

---

## R-01  Otorisasi dan validasi hanya di klien

**Skor:** 4 × 5 = 20 (tertinggi). **Keputusan: diterima sementara, dengan
alasan yang tegas dan tenggat.**

**Kondisi.** `AuthRepositoryImpl._signInRequest` masih mock; tidak ada server
yang memutuskan identitas maupun hak akses. Lihat SEC-008.

**Mengapa tidak diperbaiki sekarang.** Backend kampus belum ada, dan tidak
mungkin dibuat dalam satu minggu praktikum. Yang **tidak** dilakukan adalah
menambal di klien (menyembunyikan tombol, mengandalkan ID yang sulit
ditebak). Tambalan seperti itu menciptakan rasa aman palsu dan justru
memindahkan masalah ke tempat yang lebih sulit ditemukan.

**Justifikasi menerima.** Risiko ini tidak dapat dikurangi dari sisi klien
tanpa server. Selama aplikasi hanya dipakai dengan data contoh dan tanpa
backend, tidak ada objek milik pengguna lain yang dapat diakses.

**Syarat sebelum rilis (Definition of Done).**

1. Login lewat `POST /auth/login`; token diterbitkan dan dicabut server.
2. Setiap endpoint memeriksa identitas **dan** kepemilikan objek.
3. Rate limiting + audit log pada endpoint auth.
4. Uji negatif wajib lulus: 401 tanpa token, 403 untuk objek milik orang
   lain, 400 untuk input tidak valid.

**Pemilik:** tim backend + mobile. **Tenggat:** sebelum build pertama yang
menyentuh data pengguna nyata.

---

## R-02  Tanpa certificate pinning

**Skor:** 3 × 4 = 12. **Keputusan: diterima.**

**Kondisi.** Aplikasi memakai TLS dengan CA sistem, tanpa pinning. Lihat
`android/app/src/main/res/xml/network_security_config.xml`.

**Analisis trade-off.**

| Pilihan | Manfaat | Risiko |
| --- | --- | --- |
| Tanpa pinning (sekarang) | Rotasi sertifikat Google aman; aplikasi tidak pernah "mati" karena sertifikat berganti | MITM mungkin bila penyerang berhasil memasang CA di perangkat korban |
| Pinning ke `generativelanguage.googleapis.com` | MITM dengan CA palsu gagal | Google merotasi sertifikat tanpa memberi tahu kita; pin basi = aplikasi mati total untuk semua pengguna |
| Pinning ke backend sendiri (nanti) | MITM gagal, dan rotasi di bawah kendali kita | Butuh proses rilis terkoordinasi + backup pin |

**Justifikasi menerima.** Saat ini satu-satunya endpoint nyata adalah milik
Google. Mem-pin domain pihak ketiga yang rotasinya tidak kita kendalikan
menukar risiko "MITM dengan CA terpasang" (butuh akses fisik + instalasi CA)
dengan risiko "aplikasi mati untuk semua pengguna" (cukup satu rotasi
sertifikat). Untuk aplikasi yang belum punya backend sendiri, risiko kedua
lebih besar dan lebih pasti.

**Rencana.** Terapkan pinning **hanya untuk domain backend sendiri** begitu
backend ada: simpan CA di `assets/certs/`, sediakan backup pin, catat masa
berlaku dan pemiliknya, dan uji jalur gagal (sertifikat tak dikenal harus
ditolak, bukan diterima dengan peringatan).

**Pemilik:** mobile. **Tenggat:** sprint pertama setelah backend tersedia.

---

## R-03  Rilis ditandatangani debug keystore

**Skor:** 2 × 5 = 10. **Keputusan: diterima untuk uji internal.**

**Kondisi**  `android/app/build.gradle.kts`:

```kotlin
buildTypes {
    release {
        signingConfig = signingConfigs.getByName("debug")
    }
}
```

**Dampak.** Siapa pun yang memegang `~/.android/debug.keystore` standar dapat
membuat "pembaruan" yang diterima sebagai aplikasi yang sama (sideload).
Google Play menolak unggahan bertanda tangan debug.

**Justifikasi menerima.** Sudah dicatat sebagai risiko sejak Minggu 13 dan
diwarisi Minggu 14. Perbaikannya memerlukan keystore rilis + 4 secret CI, dan
membuat keystore rilis hanya untuk praktikum (tanpa distribusi nyata) justru
menambah kunci yang harus dijaga tanpa manfaat. Artefak Minggu 15 tetap
disebut "build uji internal", bukan "siap rilis".

**Rencana.** Keystore rilis → base64 di GitHub Actions Secrets
(`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`);
`key.properties` tidak di-commit; step dekode hanya pada workflow tag `v*`.

**Pemilik:** rilis. **Tenggat:** sebelum unggahan pertama ke Play Console.

---

## R-04  Dependensi usang

**Skor:** 3 × 3 = 9. **Keputusan: diterima, dipantau.**

**Kondisi.** `flutter pub outdated` melaporkan 8 dependensi langsung dengan
versi mayor lebih baru:

| Paket | Sekarang | Terbaru |
| --- | --- | --- |
| `firebase_core` | 4.15.2 | 5.2.0 |
| `firebase_crashlytics` | 5.4.1 | 6.1.0 |
| `firebase_analytics` | 12.6.1 | 13.1.0 |
| `firebase_messaging` | 16.7.0 | 17.1.0 |
| `flutter_local_notifications` | 22.3.1 | 23.0.4 |
| `flutter_riverpod` | 3.4.3 | 3.5.0 |
| `go_router` | 18.0.2 | 18.2.0 |
| `cupertino_icons` | 1.0.9 | 2.0.0 |

**Justifikasi menerima.** Tidak ada satu pun advisory keamanan yang
dilaporkan untuk versi yang dipakai. Sebaliknya, lompatan mayor Firebase
memerlukan pengujian menyeluruh dan berpotensi mengubah perilaku telemetri
yang sudah dibuktikan Minggu 14. Menaikkan versi di minggu hardening berarti
mencampur perubahan keamanan dengan perubahan perilaku  persis yang membuat
regresi sulit dilacak.

**Mitigasi yang sudah ada.** `pubspec.lock` di-commit sehingga versi terkunci
dan reproducible. `flutter pub outdated` dijalankan pada setiap review.

**Rencana.** Aktifkan Dependabot untuk `pub` dan `gradle`; naikkan versi
dalam commit terpisah yang hanya berisi pembaruan dependensi, dengan test
lengkap sebagai gerbang.

**Pemilik:** mobile. **Tenggat:** review bulanan.

---

## R-05  Cache payload FCM tersimpan sebagai teks biasa

**Skor:** 3 × 2 = 6. **Keputusan: diterima.**

**Kondisi.** `shared_prefs/io.flutter.plugins.firebase.messaging.xml` memuat
judul dan isi pengumuman yang pernah diterima, sebagai teks biasa. Ditulis
oleh plugin `firebase_messaging`, bukan kode aplikasi. Bukti:
`docs/evidence/device/shared-prefs.txt` (SEC-007).

**Justifikasi menerima.** Isinya adalah pengumuman kampus yang bersifat
publik (A6)  bukan token, bukan data pribadi. Tidak ada API publik untuk
menonaktifkan cache ini, dan menghapus berkas setelah setiap pesan akan
merusak penanganan notifikasi saat aplikasi tertutup. Dampak sudah dibatasi
oleh `allowBackup=false`.

**Rencana bila pengumuman kelak memuat data pribadi** (mis. nilai, tagihan):
ubah payload FCM agar hanya membawa ID, lalu ambil isi lewat API dengan
otorisasi  bukan mengirim isi di dalam notifikasi.

**Pemilik:** mobile + backend. **Tenggat:** sebelum notifikasi memuat data
non-publik.

---

## R-06  Build rilis ter-obfuscate belum diuji manual menyeluruh

**Skor:** 2 × 3 = 6. **Keputusan: diterima, dengan mitigasi.**

**Kondisi.** Build rilis ter-obfuscate sudah dipasang dan dijalankan pada
perangkat (bukti `screenshots/02-beranda-release.png`, layar beranda tampil
normal; `logcat-02-beranda-release.txt`). Namun alur **lengkap** (login →
pengumuman → detail → asisten → pengaturan AI) belum dijalankan pada build
ter-obfuscate.

**Mengapa berisiko.** Obfuscation dapat merusak kode yang mengandalkan nama
simbol, misalnya refleksi, `Type.toString()`, atau parsing JSON berbasis nama
kelas.

**Mitigasi yang sudah dilakukan.** Aplikasi tidak memakai refleksi; parsing
JSON ditulis manual per field (`AnnouncementModel.fromJson`,
`GeminiResponseModel.fromJson`), sehingga tidak bergantung pada nama kelas.
Seluruh 163 test lulus pada build yang sama.

**Rencana.** Jalankan integration test pada build rilis, atau uji manual
berurutan dengan screenshot sebagai bukti, sebelum artefak dibagikan ke
pengguna di luar tim.

**Pemilik:** QA. **Tenggat:** sebelum distribusi eksternal.

---

## R-07  Satu perangkat uji saja

**Skor:** 2 × 2 = 4. **Keputusan: diterima.**

**Kondisi.** Seluruh uji dinamis dilakukan pada Oppo CPH2363 / Android 14.
Perilaku OEM lain (penanganan izin, agresivitas pembunuh proses, dialog
biometrik) tidak diverifikasi.

**Justifikasi menerima.** Hanya satu perangkat tersedia. Selisih perilaku
yang relevan untuk keamanan (penyimpanan KeyStore, network security config)
ditentukan oleh Android, bukan OEM, sehingga hasil inti tetap berlaku.

**Rencana.** Uji pada minimal satu perangkat Android 10 (API 29)  batas
`minSdk` 24 hingga 36  sebelum rilis.

**Pemilik:** QA.

---

## R-08  Peta simbol tidak diarsipkan permanen

**Skor:** 2 × 4 = 8. **Keputusan: diterima, dicatat sebagai syarat rilis.**

**Kondisi.** `--split-debug-info=build/symbols` menghasilkan 3 berkas
(7,73 MB) di folder `build/`. Folder `build/` tidak di-commit dan akan hilang
pada `flutter clean`./

**Dampak.** Tanpa simbol, stack trace dari Crashlytics pada build rilis
menjadi tidak terbaca (`#0 a.b.c (unknown)`), sehingga deteksi crash yang
dibangun Minggu 14 kehilangan sebagian besar nilainya.

**Justifikasi menerima.** Untuk praktikum, simbol dibangkitkan ulang kapan
saja dari commit yang sama (`build-secure-evidence.json` mencatat commit dan
SHA-256 artefak, sehingga artefak dapat diidentifikasi).

**Rencana.** Unggah folder simbol ke artefak CI beretensi panjang atau ke
penyimpanan rilis pada setiap build produksi. Ini **syarat**, bukan
opsional, untuk rilis nyata.

**Pemilik:** rilis. **Tenggat:** bersamaan dengan pipeline rilis bertanda
tangan (R-03).

---

## Risiko yang sudah ditutup

| ID | Risiko | Bukti penutupan |
| --- | --- | --- |
| SEC-001 | API key di URL | 3 test + header terverifikasi |
| SEC-002 | Manifest tanpa hardening | `manifest-release.xmltree.txt` (4/4 OK) |
| SEC-003 | Log di rilis | `release-log-check.json` (0 baris) |
| SEC-004 | `deleteAll()` | 3 test |
| SEC-005 | Base URL hardcoded | 3 test |
| SEC-006 | Tanpa obfuscation | `build-secure-evidence.json` |
