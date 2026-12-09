# Security Review  Campus Notify (Minggu 15)

Review keamanan aplikasi `campus_notify` pada project
`_12_week_12_testing_quality_assurance`, versi `1.0.0+3` → `1.0.0+4`.

## 1. Metode

| Tahap | Yang dilakukan | Alat |
| --- | --- | --- |
| Inventaris | daftar aset, endpoint, data tersimpan, permission | baca kode + `docs/threat-model.md` |
| Review statis | kode Dart, manifest, gradle, network config, dependensi | `flutter analyze --fatal-infos`, `aapt2`, pemindaian teks, `flutter pub outdated` |
| Uji dinamis | build sendiri di perangkat sendiri | `adb` (`run-as`, `logcat`, `screencap`, `dumpsys`) |
| Hardening | perbaikan kode/konfigurasi |  |
| Uji ulang | regresi + bukti sebelum/sesudah | `security_scan.ps1`, `release_log_check.ps1` |

Seluruh pengujian dilakukan pada aplikasi milik sendiri, pada perangkat
sendiri (Oppo CPH2363, Android 14). Tidak ada data pribadi asli yang dipakai;
akun uji memakai email fiktif `budi@polinema.ac.id`.

## 2. Ringkasan temuan

| ID | Temuan | OWASP | Severity | Status |
| --- | --- | --- | --- | --- |
| SEC-001 | API key Gemini dikirim sebagai query param | M1 | Sedang | **Diperbaiki** |
| SEC-002 | Manifest Android tanpa atribut hardening | M8, M5 | Tinggi | **Diperbaiki** |
| SEC-003 | Log diagnostik aktif pada build rilis | M6, M9 | Tinggi | **Diperbaiki** |
| SEC-004 | `TokenStore.clear()` memakai `deleteAll()` | M9 | Sedang | **Diperbaiki** |
| SEC-005 | Base URL API hardcoded | M1 | Rendah | **Diperbaiki** |
| SEC-006 | Build rilis tanpa obfuscation | M7 | Sedang | **Diperbaiki** |
| SEC-007 | Cache payload FCM tersimpan sebagai teks biasa | M9 | Rendah | **Diterima** (R-05) |
| SEC-008 | Otorisasi & validasi input hanya di klien | M3, M4 | Tinggi | **Terbuka** (R-01) |

---

## SEC-001  API key Gemini dikirim sebagai query param

**Kategori OWASP:** M1 Improper Credential Usage (berkaitan M9).

**Bukti sebelum**  `lib/features/assistant/data/datasources/gemini_api_client.dart`:

```dart
final response = await _dio.post<Map<String, dynamic>>(
  '/models/$model:generateContent',
  queryParameters: {'key': apiKey},   // <-- kunci di URL
  data: { ... },
);
```

**Dampak.** URL adalah bagian yang paling sering tercatat: ia muncul pada
`DioException.toString()`, pada log proxy/perantara, dan pada laporan
Crashlytics bila exception ikut dilaporkan. Siapa pun yang membaca salah satu
dari itu memperoleh kunci milik pengguna, dan kunci itu memberi akses ke kuota
Gemini atas biaya pengguna.

**Kemungkinan:** sedang (butuh akses ke log/exception, bukan tebakan).
**Severity:** sedang.

**Mitigasi.** Kunci dipindahkan ke header `x-goog-api-key` (didukung resmi
oleh Google Generative Language API). URL kini bersih dari kredensial.

**Bukti sesudah**  `test/security_hardening_test.dart`:

```
GeminiApiClientDio  kunci API di header, bukan URL
  ✓ kunci dikirim lewat header x-goog-api-key
  ✓ URL permintaan tidak memuat kunci atau parameter key
  ✓ exception Dio tidak membawa kunci pada URI-nya
```

Test ketiga memeriksa `e.requestOptions.uri` pada `DioException`  jalur
kebocoran yang justru menjadi alasan temuan ini.

**Verifikasi manual:** `flutter test test/security_hardening_test.dart`
(kelompok pertama). Tidak perlu perangkat.

---

## SEC-002  Manifest Android tanpa atribut hardening

**Kategori OWASP:** M8 Security Misconfiguration, M5 Insecure Communication.

**Bukti sebelum**  `android/app/src/main/AndroidManifest.xml`:

```xml
<application
    android:label="_06_week_6_authentication_security_fcm"
    android:name="${applicationName}"
    android:icon="@mipmap/ic_launcher">
```

Tidak ada `allowBackup`, `usesCleartextTraffic`, maupun
`networkSecurityConfig`.

**Dampak.**

1. `allowBackup` default `true` → `adb backup` dan auto-backup Google menyalin
   isi folder aplikasi, termasuk `shared_prefs` (berisi nilai yang dibungkus
   KeyStore) ke perangkat/akun lain.
2. Tanpa `usesCleartextTraffic=false`, permintaan HTTP biasa masih diizinkan
   pada API < 28 dan bergantung pada default platform pada API ≥ 28.
3. Tanpa network security config tidak ada satu titik untuk meninjau CA mana
   yang dipercaya.
4. Label masih menyebut nama project Minggu 6  nama yang dilihat pengguna
   pada dialog izin dan notifikasi, sehingga tidak cocok dengan aplikasi yang
   benar-benar berjalan.

**Kemungkinan:** tinggi untuk butir 1 (default aktif). **Severity:** tinggi.

**Mitigasi.**

```xml
<application
    android:label="Campus Notify"
    android:allowBackup="false"
    android:usesCleartextTraffic="false"
    android:networkSecurityConfig="@xml/network_security_config">
```

plus berkas baru `android/app/src/main/res/xml/network_security_config.xml`
yang menolak cleartext dan hanya mempercayai CA sistem (tanpa
`debug-overrides`, tanpa `src="user"`).

**Bukti sesudah.** Dua lapis bukti, karena manifest di repo bukan manifest
final (manifest library Firebase ikut digabung):

1. Test membaca berkas konfigurasi dan memastikan atribut ada
   (`test/security_hardening_test.dart`, kelompok "konfigurasi Android").
2. `release_build_secure.ps1` membaca manifest **dari dalam APK** dengan
   `aapt2 dump xmltree`:

```
OK   android:allowBackup = false
OK   android:usesCleartextTraffic = false
OK   android:networkSecurityConfig = resource
OK   android:label = Campus Notify
OK   android:debuggable tidak ada
```

Bukti mentah: `docs/evidence/manifest-release.xmltree.txt`.

**Verifikasi manual:**

```powershell
powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\release_build_secure.ps1
```

---

## SEC-003  Log diagnostik aktif pada build rilis

**Kategori OWASP:** M6 Inadequate Privacy Controls, M9 Insecure Data Storage.

**Bukti sebelum.**

| Berkas | Baris | Isi |
| --- | --- | --- |
| `lib/main.dart` | 74, 82, 90, 93 | `print('Mendaftarkan device, token FCM: ...')`, `print('... $e')` |
| `lib/features/notifications/data/push_service.dart` | 43, 80, 98, 117 | `debugPrint` payload notifikasi + isi `message.data` |

`print` dan `debugPrint` **tidak hilang pada build rilis**; keduanya hanya
berhenti tampil bila tidak ada yang membaca stdout  dan `adb logcat` selalu
membaca.

**Dampak.** Pada perangkat yang terpasang aplikasi rilis, siapa pun dengan
akses adb (atau aplikasi pembaca log) dapat melihat token FCM, isi payload
notifikasi (judul + isi pengumuman), dan pesan error yang mungkin memuat URL
bertanda tangan. Ini persis kebocoran yang disebut M6.

**Kemungkinan:** tinggi (tidak butuh keahlian). **Severity:** tinggi.

**Mitigasi.** Satu pintu keluar log, `lib/core/app_log.dart`:

- `AppLog.enabled` bernilai `kDebugMode` → **`false` pada build rilis**,
  sehingga tidak satu baris pun ditulis.
- `redactSecrets()` menyamarkan `Bearer <token>`, pasangan
  `key/token/password/secret=...`, dan kunci Google mentah (`AIza...`).
  Gerbang saja tidak cukup: satu `print` baru di masa depan akan langsung
  bocor, sedangkan redaksi membuat kesalahan itu tidak fatal.
- Semua `print`/`debugPrint` di `lib/` diganti `AppLog`.
- Test regresi menolak `print`/`debugPrint` kembali ke `lib/` (satu
  pengecualian: penerima bawaan di `app_log.dart`).

**Bukti sesudah  dibandingkan pada perangkat yang sama.**

Build **debug** (`docs/evidence/device/logcat-01-beranda-debug.txt`):

```
I flutter : campus_notify [debug] Mendaftarkan device, token FCM: f7ucvfOkReiJ...
I flutter : campus_notify [warn] Gagal kirim token ke backend
I flutter : campus_notify [warn] penyebab: Tidak dapat terhubung ke server. ...
```

Token terpotong `maskSecret` (`f7ucvfOkReiJ...`), bukan nilai utuh.

Build **rilis** (`docs/evidence/device/logcat-02-beranda-release.txt`,
`release-log-check.json`):

```json
{ "appLinesCampusNotify": 0, "leakLines": 0, "runAsRejected": true, "result": "PASS" }
```

Nol baris kanal `campus_notify`. Ini bukti negatif yang penting: yang
dibuktikan bukan "tidak terlihat", melainkan "tidak ditulis".

**Catatan jujur.** Baris `[warn] penyebab: Tidak dapat terhubung ke server`
tetap muncul di build debug karena `AppLog` sengaja bergerbang `kDebugMode`,
bukan dihapus. Itu perilaku yang diinginkan: pengembang butuh diagnostik,
pengguna tidak.

---

## SEC-004  `TokenStore.clear()` memakai `deleteAll()`

**Kategori OWASP:** M9 Insecure Data Storage (kebocoran efek samping).

**Bukti sebelum**  `lib/features/auth/data/datasources/token_store.dart`:

```dart
Future<void> clear() => _storage.deleteAll();
```

`flutter_secure_storage` dipakai **bersama** oleh fitur auth (`access_token`,
`refresh_token`) dan fitur asisten (`ai_api_key`, `ai_model`). `deleteAll()`
menghapus keduanya.

**Dampak.** Setiap logout menghapus API key Gemini milik pengguna. Pengguna
harus menempel ulang kunci setiap kali login. Lebih buruk: perilaku ini
mengajari pengguna menyimpan kunci di tempat yang tidak aman (catatan, chat),
karena menganggap aplikasi "lupa" terus.

**Kemungkinan:** pasti (terjadi setiap logout). **Severity:** sedang.

**Mitigasi.** Hanya kunci milik kelas ini yang dihapus, eksplisit:

```dart
static const ownedKeys = [_accessKey, _refreshKey];

Future<void> clear() async {
  for (final key in ownedKeys) {
    await _storage.delete(key: key);
  }
}
```

**Bukti sesudah** (`test/security_hardening_test.dart`):

```
TokenStore.clear  hanya menghapus sesi
  ✓ menghapus dua kunci token dan menyisakan kunci AI
  ✓ tidak memanggil deleteAll()
  ✓ clear() pada storage kosong tidak melempar
```

Test pertama menyiapkan storage berisi 4 kunci (2 token + 2 kunci AI), lalu
memastikan `ai_api_key` dan `ai_model` masih ada. Test kedua memakai fake
yang menghitung pemanggilan `deleteAll()`  bila implementasi kembali ke
`deleteAll()`, test gagal.

**Perubahan sampingan yang dicatat.** Opsi Android/iOS kini ditulis eksplisit
di konstruktor `TokenStore`. Alasannya bukan menyalakan fitur, melainkan
membuat review tidak perlu menebak: banyak contoh di internet memakai
`AndroidOptions(encryptedSharedPreferences: true)`, dan parameter itu **sudah
tidak ada** di `flutter_secure_storage` 11.x (lihat bagian 6).

---

## SEC-005  Base URL API hardcoded

**Kategori OWASP:** M1 Improper Credential Usage (konfigurasi, bukan rahasia).

**Bukti sebelum**  `api_client.dart:7`:

```dart
final dio = Dio(BaseOptions(baseUrl: 'https://example-campus-api.test'));
```

**Dampak.** Build staging dan produksi tidak bisa dibedakan tanpa mengubah
kode; tidak ada satu tempat untuk meninjau alamat mana yang dipakai sebuah
artefak. Bukan kebocoran, tetapi menyulitkan audit dan memudahkan kesalahan
konfigurasi saat rilis.

**Severity:** rendah.

**Mitigasi.** `lib/core/config.dart`:

```dart
const String kDefaultApiBaseUrl = 'https://example-campus-api.test';
const String _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');
String get apiBaseUrl => resolveApiBaseUrl(_envApiBaseUrl);
```

`resolveApiBaseUrl()` membuang spasi dan garis miring di akhir (mencegah
`//` saat penggabungan path), dan jatuh ke default bila kosong. Timeout
koneksi 15 detik / terima 30 detik ditambahkan sekalian  permintaan yang
menggantung lebih baik gagal cepat.

**Penting:** `--dart-define` **bukan** tempat rahasia (nilainya ikut
terkompilasi dan dapat diekstrak). Karena itu hanya alamat server yang lewat
sini; kunci Gemini tetap milik pengguna di secure storage.

**Bukti sesudah:** 3 test di `security_hardening_test.dart` (nilai kosong →
default, normalisasi spasi/garis miring, default HTTPS).

---

## SEC-006  Build rilis tanpa obfuscation

**Kategori OWASP:** M7 Insufficient Binary Protections.

**Bukti sebelum.** `tool/release_build.ps1` (Minggu 14) dan pipeline CI
memanggil `flutter build apk --release` tanpa `--obfuscate`. Artefak rilis
memuat nama kelas/fungsi Dart apa adanya.

**Dampak.** Membaca alur aplikasi menjadi lebih mudah, termasuk menemukan
titik yang dapat dipatch. Obfuscation **bukan** enkripsi dan tidak
menyembunyikan string literal  nilainya adalah menaikkan biaya analisis.

**Severity:** sedang.

**Mitigasi.** `tool/release_build_secure.ps1` membangun dengan:

```bash
flutter build appbundle --release --obfuscate --split-debug-info=build/symbols
flutter build apk       --release --obfuscate --split-debug-info=build/symbols
```

**Bukti sesudah** (`docs/evidence/build-secure-evidence.json`):

| Artefak | Ukuran | SHA-256 |
| --- | --- | --- |
| `app-release.apk` | 48,73 MB | `14876a6e98c175c7b18debfe9ebc49b9b4e86e0876ff849a36993cb154e95371` |
| `app-release.aab` | 48,66 MB | `9c1a1cee1be4e38a291a1dec62060f88e667e9e51670011548762a9fbca47ad5` |

Simbol: 3 berkas, 7,73 MB, di `build/symbols`.

**Batas yang diakui.** Peta simbol **wajib** diarsipkan sebelum folder build
dibersihkan; tanpa itu stack trace rilis tidak terbaca dan Crashlytics
kehilangan gunanya. Skrip mencatat keberadaannya, tetapi tidak mengunggahnya
ke tempat permanen  itu pekerjaan pipeline rilis yang sesungguhnya.

**Verifikasi manual:**

```powershell
powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\release_build_secure.ps1 -SkipChecks
```

---

## SEC-007  Cache payload FCM tersimpan sebagai teks biasa

**Kategori OWASP:** M9 Inadequate Privacy Controls / Insecure Data Storage.

**Bukti.** Dari `docs/evidence/device/shared-prefs.txt`:

```xml
<!-- shared_prefs/io.flutter.plugins.firebase.messaging.xml -->
<string name="0:1791400683697757%...">
  {"notification":{"title":"Jadwal kuliah berubah",
   "body":"Kelas Mobile pindah ke Ruang A2 jam 13.00"},
   "data":{"route":"/pengumuman/3","id":"3"}, ...}
</string>
```

**Dampak.** Judul dan isi pengumuman yang pernah diterima tersimpan sebagai
teks biasa di `shared_prefs`. Pada perangkat yang di-root atau lewat backup,
isi itu terbaca. Namun isinya **publik** (A6)  bukan token, bukan data
pribadi  dan berkas ini ditulis oleh plugin Firebase, bukan oleh kode
aplikasi.

**Severity:** rendah. **Keputusan: diterima** (lihat R-05 di risk register).

**Alasan menerima.** Tidak ada API publik `firebase_messaging` untuk
menonaktifkan cache ini. Menghapus berkas secara manual setelah setiap pesan
akan merusak penanganan notifikasi (pesan dapat hilang saat aplikasi
tertutup). Dampak dibatasi oleh `allowBackup=false` (SEC-002) dan oleh
klasifikasi data yang publik.

**Catatan tambahan dari bukti yang sama.** `com.google.android.gms.appid.xml`
memuat token FCM dalam bentuk teks biasa. Ini juga ditulis library Google,
bukan aplikasi, dan tidak dapat dikendalikan dari kode Flutter. Yang dapat
dilakukan  dan sudah dilakukan  adalah memastikan token itu tidak ikut
tercetak ke log (SEC-003) dan tidak ikut tercadangkan (SEC-002).

---

## SEC-008  Otorisasi dan validasi input hanya di klien

**Kategori OWASP:** M3 Insecure Authentication/Authorization, M4 Insufficient
Input/Output Validation.

**Bukti**  `lib/features/auth/data/repositories/auth_repository_impl.dart`:

```dart
/// GANTI dengan `FirebaseAuth.instance.signInWithEmailAndPassword` atau
/// `POST /auth/login` lewat Dio saat backend siap.
Future<Map<String, dynamic>> _signInRequest({...}) async {
  await Future.delayed(const Duration(milliseconds: 500));
  return {
    'access_token': 'mock-access-for-$email',
    'refresh_token': 'mock-refresh-for-$email',
  };
}
```

**Dampak.** Tidak ada server yang memutuskan apa pun. Seluruh "sesi" adalah
kesepakatan lokal. Bila aplikasi ini dipakai dengan backend sungguhan tanpa
memindahkan keputusan otorisasi ke server, siapa pun dapat memanggil endpoint
dengan ID milik orang lain (IDOR) dan klien tidak akan menghalanginya.

**Severity:** tinggi. **Status: terbuka**  bukan karena diabaikan, tetapi
karena tidak dapat diperbaiki dari sisi klien.

**Yang sudah dilakukan.** Otorisasi tidak diperkuat di klien secara palsu
(mis. menyembunyikan tombol atau mengandalkan ID yang sulit ditebak) karena
itu justru berbahaya: memberi rasa aman tanpa perlindungan. Yang ada hanyalah
pencegahan kesalahan pengguna (validasi email/password di form).

**Rencana.** Lihat R-01 di `risk-register.md`: begitu backend tersedia,
pindahkan login ke `POST /auth/login`, tambahkan pemeriksaan kepemilikan
objek di server, rate limiting, dan audit log  lalu uji negatif
(401/403/IDOR) sebagai bagian dari Definition of Done.

---

## 3. Hasil pemeriksaan pendukung

### 3.1 Analisis dan test

```
dart format                  exit 0
flutter analyze --fatal-infos exit 0   (No issues found)
flutter test                  exit 0   163 test lulus
```

Sebelum Minggu 15: 139 test. Sesudah: 163 test (+24 test keamanan).

### 3.2 Pemindaian nilai sensitif

`security_scan.ps1` memindai `lib/` dan `android/app/src/main` untuk:

| Pola | Temuan |
| --- | --- |
| `AIza[0-9A-Za-z\-_]{20,}` | 0 |
| `BEGIN ... PRIVATE KEY` | 0 |
| `password = "..."` / `secret = "..."` | 0 |
| `print()` / `debugPrint()` | 0 (di luar `app_log.dart`) |

### 3.3 Dependensi

`flutter pub outdated` melaporkan 8 dependensi langsung dengan versi lebih
baru tersedia (mayor), antara lain `firebase_core` 4.15.2 → 5.2.0 dan
`firebase_crashlytics` 5.4.1 → 6.1.0. **Tidak diperbarui** dalam praktikum
ini karena lompatan mayor Firebase memerlukan pengujian menyeluruh dan
mengubah perilaku yang sudah dibuktikan Minggu 14. Dicatat sebagai R-04.

### 3.4 Izin aplikasi

Dari manifest APK: `POST_NOTIFICATIONS` (izin yang diminta aplikasi),
`INTERNET`, `ACCESS_NETWORK_STATE`, `WAKE_LOCK`, `VIBRATE`,
`com.google.android.c2dm.permission.RECEIVE`, `AD_ID` (dari library
Firebase). Tidak ada izin kamera, kontak, lokasi, atau storage  sesuai
kebutuhan fitur.

## 4. Pemetaan OWASP Mobile Top 10 (2024)

| Kode | Risiko | Kondisi aplikasi |
| --- | --- | --- |
| M1 | Improper Credential Usage | **Diperbaiki** (SEC-001, SEC-005): kunci di header, konfigurasi eksplisit |
| M2 | Inadequate Supply Chain | Sebagian: `pubspec.lock` dikunci, review manual; audit otomatis belum (R-04) |
| M3 | Insecure Auth/Authorization | **Terbuka** (SEC-008): backend belum ada |
| M4 | Insufficient Input/Output Validation | Sebagian: validasi klien ada untuk UX; validasi server belum ada (SEC-008) |
| M5 | Insecure Communication | **Diperbaiki sebagian**: cleartext ditolak, CA sistem saja; pinning belum (R-02) |
| M6 | Inadequate Privacy Controls | **Diperbaiki** (SEC-003): log bergerbang + redaksi; analytics dibatasi `AppEvents` |
| M7 | Insufficient Binary Protections | **Diperbaiki** (SEC-006): obfuscate + split debug info |
| M8 | Security Misconfiguration | **Diperbaiki** (SEC-002): backup, cleartext, network config, label |
| M9 | Insecure Data Storage | **Diperbaiki** (SEC-003, SEC-004); cache FCM diterima (SEC-007) |
| M10 | Insufficient Cryptography | Tidak ada kriptografi buatan sendiri; seluruhnya dari OS/paket |

## 5. Uji negatif yang dijalankan

| Skenario | Harapan | Hasil |
| --- | --- | --- |
| `run-as` pada build rilis | ditolak | `run-as: package not debuggable` (lolos) |
| Log rilis | tidak ada baris `campus_notify` | 0 baris (lolos) |
| Log debug | token terpotong, bukan utuh | `f7ucvfOkReiJ...` (lolos) |
| `shared_prefs` | tanpa token/API key teks biasa | 0 penanda (lolos) |
| `AppLog.enabled = false` | tidak menulis apa pun | 0 baris (lolos) |
| `redactSecrets` | `Bearer`, `key=`, `AIza` disamarkan | lolos |
| Kunci di URL | tidak ada `AIza` / `key=` di `uri` | lolos |
| `DioException` | `requestOptions.uri` tanpa kunci | lolos |
| Manifest APK | 4 atribut ada, `debuggable` tidak ada | lolos |
| Network config | tanpa `debug-overrides`, tanpa `src="user"` | lolos |
| `print` di `lib/` | tidak ada | lolos |
| `clear()` | tidak memanggil `deleteAll()` | lolos |

## 6. Rekomendasi AI yang diverifikasi dan **ditolak**

Saat meminta AI me-review bagian penyimpanan token, salah satu rekomendasi
yang muncul adalah menambahkan:

```dart
const storage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);
```

Persis seperti contoh di . **Rekomendasi ini tidak diterapkan** karena
parameter `encryptedSharedPreferences` sudah **tidak ada** pada
`flutter_secure_storage` 11.2.0 yang dipakai project ini. Verifikasi:

```
$ grep -n "encryptedSharedPreferences" \
    %LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\flutter_secure_storage-11.2.0\lib\options\android_options.dart
(tidak ada hasil)
```

Konstruktor `AndroidOptions` di versi ini hanya menerima `resetOnError`,
`migrateOnAlgorithmChange`, `migrateWithBackup`, `enforceBiometrics`,
`requireBiometricsPerOperation`, `keyCipherAlgorithm`,
`storageCipherAlgorithm`, `biometricType`, `requireBiometricConfirmation`,
`preferencesKeyPrefix`, `storageNamespace`, dan opsi prompt biometrik.

Menuliskan kode dari  apa adanya akan **gagal dikompilasi**. Yang
dilakukan sebagai gantinya: menulis `AndroidOptions()` polos dengan komentar
mengapa (default v11 sudah AES-GCM + RSA key wrapping), lalu
membuktikannya lewat bukti perangkat yang menunjukkan algoritma yang benar-
benar aktif:

```xml
<!-- shared_prefs/FlutterSecureStorageConfiguration:FlutterSecureStorage.xml -->
<string name="FlutterSecureSAlgorithmStorage">AES_GCM_NoPadding</string>
<string name="FlutterSecureSAlgorithmKey">RSA_ECB_OAEPwithSHA_256andMGF1Padding</string>
```

Ini contoh konkret mengapa checklist verifikasi AI diperlukan: rekomendasi
yang tampak benar dan berasal dari materi kuliah pun bisa sudah usang.

Detail lengkap pemakaian AI: [`ai-security-review.md`](ai-security-review.md).

## 7. Batasan review ini

| Batasan | Alasan | Dampak pada kesimpulan |
| --- | --- | --- |
| Backend belum ada | di luar cakupan project | M3/M4 tidak dapat diuji; aplikasi tidak siap produksi |
| Perangkat tidak di-root | perangkat pribadi, tidak di-root | ekstraksi data ter-root tidak dibuktikan; hanya ciphertext di `shared_prefs` |
| Certificate pinning tidak dipasang | domain pihak ketiga tanpa kendali rotasi | MITM dengan CA pengguna tetap mungkin bila CA dipasang (lihat R-02) |
| MobSF tidak dijalankan | menghindari instalasi tambahan | analisis statis diganti `aapt2` + pindai teks + review manual |
| Signing rilis masih debug | keystore rilis belum dibuat | artefak layak uji internal, bukan Play Store (R-03) |
| Uji dinamis pada satu perangkat | satu perangkat tersedia | perilaku OEM lain tidak diverifikasi |
