# Laporan Rilis Beta — Minggu 14

Dokumen ini memisahkan **apa yang sudah dibuktikan** dari **apa yang masih
terbuka**. Setiap angka berasal dari eksekusi nyata pada 2 Desember 2026
(perangkat OPPO CPH2363 dan mesin lokal), bukan perkiraan.

Berkas pendamping: [`monitoring-plan.md`](monitoring-plan.md) (kamus event &
aturan data), [`ai-log-review.md`](ai-log-review.md) (pemakaian AI).

---

## 1. Ringkasan

| Aspek | Status | Bukti |
| --- | --- | --- |
| Versi kandidat | ✅ `1.0.0+3` | `pubspec.yaml`, `aapt2 dump badging` |
| Format / analyze / test | ✅ 0 changed, no issues, **139 lulus** | bagian 2 |
| Build AAB release | ✅ 51,61 MB | bagian 3 |
| Crashlytics + Analytics aktif | ✅ inisialisasi terverifikasi di logcat | bagian 4 |
| Event Analytics terkirim | ✅ 2 event, parameter bersih | bagian 5 |
| Error non-fatal | ✅ tercatat | bagian 5 |
| Crash fatal | ✅ tercatat | bagian 5 |
| Distribusi ke tester | ✅ release `1.0.0 (3)` terkirim | bagian 6 |
| Instalasi dari App Distribution | ✅ dipasang oleh Chrome, hash cocok | `docs/evidence/install-from-appdistribution.md` |
| Verifikasi dashboard | ⛔ **belum** — butuh login Firebase Console | bagian 7 |
| CI pada PR | ⏳ belum — branch sudah di-push, PR belum dibuat | bagian 6.1 |

---

## 2. Pemeriksaan sebelum build

Dijalankan di `_12_week_12_testing_quality_assurance`, identik dengan pipeline
Minggu 13:

| Langkah | Hasil |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test test_driver` | 59 berkas, **0 changed** |
| `flutter analyze --fatal-infos` | **No issues found!** (8,1 s) |
| `flutter test` | **139 lulus, 0 gagal** (130 lama + 9 baru) |
| `flutter build appbundle --release` | **berhasil**, 668,9 s (build pertama dengan plugin Crashlytics) |
| `flutter build apk --release --dart-define=TELEMETRY_TEST_TOOLS=true` | **berhasil**, 229,5 s |

Sembilan test baru di `test/telemetry_test.dart` menguji hal yang tidak terlihat
dari dashboard:

1. parameter tak terdaftar (`question`, `email`, `access_token`) dibuang;
2. event tak dikenal tidak membawa parameter apa pun;
3. nilai non-`String`/`int`/`double` dibuang;
4. parameter kosong tetap map kosong;
5. pertanyaan berhasil → `result=ok`, tanpa teks pertanyaan;
6. kegagalan → `result=failure`, tanpa teks pertanyaan;
7. pertanyaan kosong tidak mengirim event;
8. `NoopTelemetry` tidak melakukan apa pun;
9. provider default adalah `NoopTelemetry`.

---

## 3. Artefak

| Berkas | Ukuran | SHA-256 | Versi terbaca dari APK |
| --- | --- | --- | --- |
| `app-release.aab` | 51,61 MB (54.117.369 byte) | `4241ba29456acf3e53ef3046bc3d11ca5a6e7a1383d1bc24156d3cdb3d54330d` | – |
| `app-release.apk` (beta, tanpa alat uji) | 51,75 MB (54.260.105 byte) | `032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838` | `versionCode=3`, `versionName=1.0.0` |
| `app-release.apk` (build uji, ber-flag) | 51,92 MB (54.440.821 byte) | `58f043e575dfe7ede8d899d40afcc648a552f939bb70a7b2e36431f9cbe89e13` | `versionCode=3` |

`applicationId`: `com.example.u_06_week_6_authentication_security_fcm`

Verifikasi versi memakai `aapt2 dump badging` pada APK — sumber yang sama dengan
yang dibaca Play Store — bukan membaca `pubspec.yaml`. Alasannya: build bisa
memakai `--build-number` yang menimpa `pubspec.yaml`, dan AGP 9 tidak lagi
menulis `output-metadata.json` di folder output.

Catatan kejujuran soal `build-evidence.json`: berkas itu merekam
`commit=b01b6ca`, `workingTreeDirty=true`, karena build dijalankan **sebelum**
perubahan ini di-commit. Hash commit tidak ditulis di dokumen ini karena
menulisnya akan mengubah commit itu sendiri. Yang membuktikan kode yang
dibangun sama dengan yang di-commit adalah `git diff` antara commit fitur
Minggu 14 dan `b01b6ca` yang hanya menyentuh berkas dokumentasi/alat, bukan
`lib/`, `android/`, atau `pubspec.yaml`.

Build ditandatangani **debug keystore** (warisan Minggu 13): layak uji internal,
bukan Play Store.

### 3.0 Nama aplikasi masih warisan Minggu 6

Bukti yang bisa diperiksa ulang:

```text
$ aapt2 dump badging app-release.apk
package: name='com.example.u_06_week_6_authentication_security_fcm' versionCode='3' versionName='1.0.0'
application-label:'_06_week_6_authentication_security_fcm'
```

Bandingkan dengan project asal Minggu 6:

| | Minggu 6 | Yang dideploy |
| --- | --- | --- |
| `pubspec.yaml` `name` | `_06_week_6_authentication_security_fcm` | `week12_testing_quality_assurance` |
| `pubspec.yaml` `version` | `1.0.0+1` | `1.0.0+3` |
| `android:label` | `_06_week_6_authentication_security_fcm` | `_06_week_6_authentication_security_fcm` |

Artinya: **kode yang dideploy adalah Minggu 14** (`versionCode 3`, 139 test,
Crashlytics 20.1.1), tetapi **nama dan `applicationId`-nya warisan Minggu 6**,
karena project disalin maju setiap minggu tanpa mengganti identitas Android.

Konsekuensi praktis:

- Di HP tester, ikon tertulis `_06_week_6_authentication_security_fcm`. Ini
  membuat beta terlihat seperti rilis Minggu 6 — laporan tester bisa salah
  merujuk versi.
- `applicationId` tidak bisa diganti sembarangan: Firebase mengenali aplikasi
  dari package name, jadi menggantinya berarti mendaftarkan app Android baru
  dan mengunduh `google-services.json` baru, lalu distribusi ulang.
- Mengganti `android:label` saja **aman** dan tidak menyentuh Firebase. Itu
  perbaikan kosmetik yang disarankan sebelum beta diperluas.

### 3.1 Bukti build beta berbeda dari build uji

Pemeriksaan dilakukan pada dua build: APK yang dipasang lewat `adb` dan APK
yang diunduh dari App Distribution. Pada keduanya, long-press judul "Beranda"
**tidak** membuka menu alat uji.

Screenshot pemeriksaan itu sengaja tidak disertakan karena hasilnya identik
dengan layar Beranda biasa — tidak ada perubahan visual yang bisa difoto,
sehingga gambar tersebut tidak menambah bukti apa pun.

Yang menopang klaim ini adalah struktur kode, bukan gambar:
`kTelemetryTestTools` dideklarasikan sebagai
`const bool.fromEnvironment('TELEMETRY_TEST_TOOLS')`, jadi cabang menu uji
dibuang compiler pada build tanpa `--dart-define=TELEMETRY_TEST_TOOLS=true`.
`test/telemetry_test.dart` juga mengunci bahwa provider default adalah
`NoopTelemetry`, sehingga build tanpa flag tidak punya jalan menuju Crashlytics
dari menu uji.

Verifikasi tambahan: `getprop debug.firebase.analytics.app` mengembalikan
kosong setelah properti debug di-reset, jadi perangkat tidak lagi dalam mode
DebugView.

---

## 4. Telemetri menyala (terverifikasi dari logcat)

```text
I FirebaseCrashlytics: Initializing Firebase Crashlytics 20.1.1 for
  com.example.u_06_week_6_authentication_security_fcm
D FirebaseCrashlytics: Mapping file ID is: 6f9059f749b546669417a2564723b40c
I FA      : App measurement initialized, version: 196014
I FA      : Faster debug mode event logging enabled
```

Tiga hal yang dibuktikan baris di atas:

1. `Firebase.initializeApp()` sukses sebelum Crashlytics dipanggil — kalau
   urutannya salah, baris `Initializing` tidak akan muncul.
2. Plugin Gradle Crashlytics 3.0.7 **berjalan** di AGP 9.1.0 / Gradle 9.3.1;
   mapping file ID terbentuk, artinya stack trace release nanti bisa
   diterjemahkan.
3. Analytics aktif walau `google-services.json` hanya memuat
   `appinvite_service` (tanpa entri `analytics_service`). Dugaan awal saya
   bahwa Analytics belum aktif **salah**; yang perlu dibuktikan hanyalah apakah
   datanya sampai ke dashboard (bagian 7).

Satu peringatan build yang dicatat apa adanya:

```text
WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin
(KGP): firebase_analytics, firebase_core, firebase_crashlytics
Future versions of Flutter will fail to build if your app uses plugins that
apply KGP.
```

Belum gagal hari ini, tetapi akan gagal pada Flutter berikutnya. Tercatat
sebagai utang teknis di bagian 9.

---

## 5. Bukti event dan crash di perangkat

Perangkat: OPPO CPH2363, Android 14 (API 34), 1080×2400.
Properti debug Analytics diaktifkan agar event tampil seketika:

```text
adb shell setprop debug.firebase.analytics.app com.example.u_06_week_6_authentication_security_fcm
```

### 5.1 Event `assistant_question_sent`

```text
V FA-SVC : Logging event: origin=app,name=assistant_question_sent,
params=Bundle[{result=failure, screen_name=assistant,
ga_event_origin(_o)=app, ga_screen_class(_sc)=MainActivity, ...}]
```

Pertanyaan yang diketik penguji adalah "Kapan UAS dimulai?". **Tidak ada** di
payload. Yang terkirim hanya `result=failure` dan `screen_name=assistant` —
persis yang diizinkan `AppEvents.allowedParameters`. `result=failure` benar
karena API key Gemini belum diatur, dan aplikasi menampilkan banner
"API key belum diatur" alih-alih crash. Ini juga bukti bahwa kegagalan fitur
tercatat sebagai sinyal, bukan sebagai crash.

### 5.2 Event `beta_feedback_sent`

```text
V FA-SVC : Logging event: origin=app,name=beta_feedback_sent,
params=Bundle[{rating=5, screen_name=home, ...}]
```

### 5.3 Error non-fatal

```text
V FirebaseCrashlytics: Persisting non-fatal event for session <SESSION>
D FirebaseCrashlytics: disk worker: log non-fatal event to persistence
```

Aplikasi tetap berjalan setelah error dikirim — itulah bedanya dengan crash.

### 5.4 Crash fatal

```text
E AndroidRuntime: FATAL EXCEPTION: main
E AndroidRuntime: io.flutter.plugins.firebase.crashlytics.FirebaseCrashlyticsTestCrash:
  This is a test crash caused by calling .crash() in Dart.
D FirebaseCrashlytics: Handling uncaught exception "..." from thread main
V FirebaseCrashlytics: Persisting fatal event for session <SESSION>
```

Setelah aplikasi dibuka ulang, proses baru menjalankan Crashlytics dan
mengambil sesi baru — prasyarat agar laporan terkirim.

Bukti mentah: `docs/evidence/logcat/step1..step6-*.txt` dan 12 screenshot di
`docs/evidence/screenshots/` (nomor 01–08, 11, 13, 15, 16). Screenshot 09, 10,
12, dan 14 dihapus karena gambarnya sama dengan layar lain — bukti untuk event
dan crash tetap tersedia dalam berkas logcat di atas.

---

## 6. Distribusi

### 6.1 Branch dan CI

| Yang dicatat | Nilai |
| --- | --- |
| Branch | `feat/week14-deployment` |
| Commit | `b01b6ca` (base) + commit fitur Minggu 14 di atasnya |
| Push | berhasil ke `origin/feat/week14-deployment` |
| PR | **belum dibuat** — tautan: `https://github.com/Zuhdiaja/244107020017-mobile-course/pull/new/feat/week14-deployment` |
| CI | belum berjalan: workflow hanya mendengarkan `push`/`pull_request` pada `main` dan `develop` |

CI akan berjalan otomatis begitu PR ke `main` dibuat. Yang akan diuji sama
persis dengan yang dijalankan lokal: format, `flutter analyze --fatal-infos`,
139 test, build APK + AAB.

### 6.2 Distribusi ke tester — **berhasil**

Dijalankan 3 Desember 2026 00:24 WIB setelah `firebase login` sebagai
`yudazuhdi21@gmail.com`.

| Yang dicatat | Nilai |
| --- | --- |
| Release | **`1.0.0 (3)`** |
| Release ID | `07k5dn71r7910` |
| APK terunggah | 51,75 MB, SHA-256 `032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838` |
| Tester | `yudazuhdi21@gmail.com` (terdaftar, `Last Activity Time` 00:24:49) |
| Status CLI | `uploaded new release`, `added release notes`, `distributed to testers/groups` |

Bukti bahwa berkas yang dibagikan **sama** dengan yang diuji di perangkat: URL
unduhan Firebase memuat hash APK itu sendiri —

```text
.../binaries/032669f7bff54433f59a025d62f06da2f6ad4871011f9e3ee575c78e13828838/app.apk
```

Hash tersebut identik dengan `apkSha256` di
`docs/evidence/app-distribution.json` dan dengan APK yang dipasang lewat `adb`
pada bagian 5. Jadi tidak ada kemungkinan "yang diuji build A, yang dibagikan
build B".

Tautan tester:

```text
https://appdistribution.firebase.google.com/testerapps/1:205882060870:android:dd61b395a60ec2f6445a47/releases/07k5dn71r7910
```

**Sudah dibuktikan:** instalasi dari tautan tersebut di perangkat tester.
Halaman rilis menampilkan `1.0.0 (3)` berlabel "Terbaru" dengan tombol
**Download**, berkas `app.apk` (54,26 MB) tersimpan di folder Download, dan
paket terpasang dengan `installerPackageName=com.android.chrome` — bukan
`null` seperti pada `adb install`. Hash APK yang terunduh juga identik dengan
artefak yang diuji. Rincian: `docs/evidence/install-from-appdistribution.md`.

### Mengapa bukan Play Console Internal testing

`applicationId` masih `com.example.u_06_week_6_authentication_security_fcm`.
Play Console menolak prefix `com.example` untuk aplikasi baru. Mengganti
`applicationId` berarti mendaftarkan ulang aplikasi Android di Firebase dan
membuat `google-services.json` baru — perubahan besar yang tidak sebanding
untuk satu siklus beta. Keterbatasan App Distribution dicatat di bagian 8.

---

## 7. Verifikasi dashboard

**Status: belum diverifikasi.** Yang bisa dibuktikan dari sisi perangkat
sudah dibuktikan (bagian 5): event masuk ke pipa Analytics, non-fatal dan fatal
masuk ke penyimpanan Crashlytics. Yang **belum** dibuktikan adalah apakah data
itu sampai ke server dan tampil di dashboard.

Bukti yang diperlukan untuk menutup celah ini:

| Yang dicek | Di mana | Kriteria lulus |
| --- | --- | --- |
| Event `assistant_question_sent` | Analytics → DebugView | muncul < 1 menit, parameter hanya `screen_name`, `result` |
| Event `beta_feedback_sent` | Analytics → DebugView | muncul dengan `rating=5` |
| Non-fatal | Crashlytics → Non-fatal issues | 1 issue, versi `1.0.0 (3)` |
| Fatal | Crashlytics → Crash-free statistics | 1 crash, perangkat CPH2363, Android 14 |
| Versi | setiap laporan | `1.0.0 (3)`, bukan versi lain |

Tidak ada angka crash-free yang dikutip di laporan ini, karena mengambilnya
tanpa melihat dashboard berarti mengarang.

---

## 8. Temuan dan keputusan

| # | Temuan | Dampak | Keputusan |
| --- | --- | --- | --- |
| 1 | Asisten AI gagal karena API key belum diatur | fitur AI tidak bisa dipakai tester | **Bukan blocker rilis**: pesan jelas, tidak crash, dan event mencatat `result=failure` |
| 2 | Crash fatal baru terkirim setelah app dibuka ulang | penguji bisa salah menyimpulkan Crashlytics mati | Ditulis di subtitle menu uji; dicatat di `ai-log-review.md` §2.2 |
| 3 | `google-services.json` tanpa entri `analytics_service` | dugaan awal: Analytics mati | **Terbantah**: `App measurement initialized` muncul; sisa pertanyaan ada di dashboard |
| 4 | Peringatan KGP pada plugin Firebase | build akan gagal di Flutter mendatang | Utang teknis, bukan blocker beta |
| 5 | AGP 9 tidak menulis `output-metadata.json` di folder output | skrip bukti sempat gagal | Skrip diubah memakai `aapt2 dump badging` |
| 6 | Nama aplikasi & `applicationId` masih warisan Minggu 6 (`_06_week_6_authentication_security_fcm`) | di HP tester ikon tertulis `_06_week_6_...`, membingungkan; terlihat seperti rilis Minggu 6 | **Kosmetik, bukan blocker**: kode tetap Minggu 14 (`1.0.0+3`). Label perlu diganti sebelum beta diperluas |

**Keputusan untuk perluasan distribusi: TAHAN** sampai dua syarat terpenuhi:

1. ~~distribusi App Distribution dijalankan dan tester menerima unduhan~~
   ✅ **terpenuhi** — release `1.0.0 (3)` dipasang lewat Chrome, hash cocok
   (`docs/evidence/install-from-appdistribution.md`);
2. dashboard menampilkan kedua event dan kedua jenis laporan (bagian 7);
3. tidak ada crash baru pada alur utama setelah build dibagikan.

Syarat 1 sudah gugur dari daftar. Yang menahan sekarang hanya syarat 2: **belum
ada bukti bahwa data sampai ke server**, karena dashboard belum dibuka. Tanpa
itu, menambah tester berarti mengumpulkan laporan yang tidak bisa dibaca.

Syarat 3 belum bisa dinilai karena build baru dipasang pada satu perangkat dan
belum ada pemakaian nyata di luar sesi uji.

---

## 9. Langkah berikutnya

1. ~~`firebase login`, lalu jalankan `tool/distribute.ps1`~~ ✅ **selesai**
   3 Des 2026 00:24, release `07k5dn71r7910`.
2. Buka dashboard, cocokkan dengan tabel di bagian 7, simpan screenshot ke
   `docs/evidence/screenshots/`.
3. ~~Pasang APK beta di perangkat~~ ✅ **selesai** lewat tautan App Distribution
   (`installerPackageName=com.android.chrome`), smoke test lulus, long-press
   judul tidak membuka menu uji.
4. ~~Simpan dua screenshot tester~~ ✅ **selesai**:
   `15-halaman-rilis-appdistribution.png` dan `16-unduhan-apk-berhasil.png`.
5. Ganti `android:label` menjadi "Campus Notify" (aman, tanpa menyentuh
   Firebase) dan pertimbangkan `applicationId` baru saat mendaftarkan app
   Firebase berikutnya.
6. Perbaiki utang KGP: naikkan `firebase_*` ke versi yang mendukung
   Built-in Kotlin sebelum Flutter berikutnya.
7. Ganti signing debug dengan keystore rilis lewat secret CI (risiko #1
   Minggu 13) sebelum menyentuh Play Console.

---

## 10. Refleksi

**Bukti apa yang diperlukan sebelum memperluas distribusi beta?**
Bukan angka dashboard, melainkan tiga hal yang bisa diperiksa ulang: artefak
yang hash-nya tercatat, event yang parameternya sesuai daftar-izin, dan
dashboard yang benar-benar menampilkan laporan dari versi yang diuji. Dua yang
pertama sudah ada; yang ketiga belum.

**Bagaimana memutuskan menahan atau melanjutkan?**
Dengan memisahkan "fitur gagal" dari "aplikasi rusak". Asisten AI gagal karena
API key kosong — itu fitur yang belum siap dipakai, bukan kerusakan, dan
aplikasi menanganinya dengan pesan yang jelas. Sebaliknya, tidak adanya bukti
data sampai ke server adalah alasan kuat untuk menahan: tanpa itu, rilis
berikutnya berjalan buta.

**Data apa yang tidak perlu dikirim ke layanan monitoring?**
Teks pertanyaan pengguna, email, token sesi, dan token FCM. Empat-empatnya
sudah dibuang oleh `sanitizeParameters` dan dikunci oleh test — bukan sekadar
disepakati di dokumen.
