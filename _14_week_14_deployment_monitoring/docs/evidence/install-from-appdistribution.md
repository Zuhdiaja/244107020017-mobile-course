# Bukti Instalasi dari Firebase App Distribution

Dokumen ini mencatat bukti instalasi beta **lewat jalur distribusi**, bukan lewat
`adb`. Bedanya penting: `adb install` membuktikan APK bisa dipasang, sedangkan
jalur App Distribution membuktikan undangan tester, unduhan, dan pemasangan
benar-benar berjalan.

Diambil 3 Desember 2026, perangkat OPPO CPH2363 (Android 14).

---

## 1. Halaman rilis di App Distribution

Screenshot dari perangkat tester (`yudazuhdi21@gmail.com`) — disimpan manual
sebagai:

```text
docs/evidence/screenshots/15-halaman-rilis-appdistribution.png
docs/evidence/screenshots/16-unduhan-apk-berhasil.png
```

Isi yang terbaca dari kedua screenshot:

| Yang terlihat | Nilai |
| --- | --- |
| Halaman | `Firebase App Distribution` (`...distribution.firebase.google.com`) |
| Aplikasi | `_06_week_6_authentication_security_fcm` |
| Package | `com.example.u_06_week_6_authentication_security_fcm` |
| Kontak | `yudazuhdi21@gmail.com` |
| Rilis | **`1.0.0 (3)`** berlabel **Terbaru** |
| Waktu rilis | 3 Des 2026 00.24.44 |
| Catatan rilis | "Beta 1.0.0+3 - Crashlytics + Analytics, belum ada perubahan perilaku." |
| Tombol | **Download** + tawaran **Download App Tester** |
| Unduhan | `app.apk`, **54,26 MB**, tersimpan di folder Download |

Angka 54,26 MB adalah 54.260.105 byte dibaca sebagai MB desimal
(54.260.105 / 1.000.000), sama dengan 51,75 MiB pada laporan rilis. Bukan
perbedaan berkas.

---

## 2. Verifikasi perangkat: dipasang oleh Chrome, bukan adb

```text
$ adb shell dumpsys package com.example.u_06_week_6_authentication_security_fcm
    versionCode=3 minSdk=24 targetSdk=36
    versionName=1.0.0
    lastUpdateTime=2026-12-03 00:29:09
    installerPackageName=com.android.chrome
    firstInstallTime=2026-10-06 20:20:12
```

`installerPackageName=com.android.chrome` adalah bukti kuncinya:

- pemasangan lewat `adb install` menghasilkan `installerPackageName=null`;
- pemasangan lewat browser menghasilkan `com.android.chrome`.

Jadi APK ini benar-benar diunduh dan dipasang dari tautan App Distribution,
bukan disuntik dari laptop.

`lastUpdateTime` 00:29:09 cocok dengan urutan: rilis 00:24:44 → unduh 00:27 →
pasang 00:29.

`firstInstallTime` tetap 6 Oktober 2026 karena signature-nya sama (debug
keystore), sehingga Android memperlakukannya sebagai pembaruan dan **data lama
(sesi login) tidak hilang**.

---

## 3. Hash berkas yang diunduh = hash artefak yang diuji

```text
$ adb shell ls -l /sdcard/Download/app.apk
-rw-rw---- 1 root everybody 54260105 2026-12-03 00:27 /sdcard/Download/app.apk

$ adb shell sha256sum /sdcard/Download/app.apk
032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838
```

Dibandingkan dengan:

| Sumber | SHA-256 |
| --- | --- |
| APK hasil build lokal | `032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838` |
| `app-distribution.json` (`apkSha256`) | `032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838` |
| URL unduhan Firebase (segmen `/binaries/`) | `032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838` |
| **APK yang benar-benar terunduh di HP** | `032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838` |

Empat-empatnya identik. Ini menutup celah "yang diuji build A, yang dibagikan
build B" — tidak mungkin terjadi di sini.

---

## 4. Aplikasi berjalan setelah instalasi

Screenshot `docs/evidence/screenshots/13-install-dari-appdistribution.png`:

- aplikasi terbuka di Beranda, status "Login berhasil";
- sesi lama tetap ada (bukti signature sama);
- tidak ada crash saat start.

Pemeriksaan long-press juga dilakukan pada build ini: menekan lama judul
"Beranda" **tidak** membuka menu alat uji. Screenshot-nya sengaja tidak
disertakan karena secara visual identik dengan layar Beranda biasa (tidak ada
perubahan apa pun yang bisa difoto), sehingga tidak menambah bukti.

Yang menopang klaim tersebut bukan screenshot, melainkan struktur kode:
`kTelemetryTestTools` adalah `const bool.fromEnvironment(...)`, sehingga cabang
menu uji dibuang compiler pada build tanpa
`--dart-define=TELEMETRY_TEST_TOOLS=true`. Bukti pendukung yang masih ada di
repository: `test/telemetry_test.dart` memastikan provider default adalah
`NoopTelemetry`, dan `lib/pages/home_page.dart` hanya memasang `GestureDetector`
di dalam cabang `kTelemetryTestTools`.

---

## 5. Yang masih terbuka

| Item | Status |
| --- | --- |
| Undangan diterima & APK terpasang | ✅ terbukti |
| Hash APK terverifikasi | ✅ terbukti |
| Aplikasi berjalan | ✅ terbukti |
| Alat uji tidak ada di build tester | ✅ terbukti |
| Dashboard Analytics/Crashlytics | ⬜ belum dicek |
| Ikon aplikasi di HP | ⚠️ masih bernama `_06_week_6_authentication_security_fcm` (lihat laporan rilis §3.0) |
