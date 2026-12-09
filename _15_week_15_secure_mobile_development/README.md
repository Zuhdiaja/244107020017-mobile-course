# Week 15: Secure Mobile Development

Hardening keamanan aplikasi `campus_notify` (project
`_12_week_12_testing_quality_assurance`): secure storage, manajemen secrets,
redaksi log, dan konfigurasi build/jaringan  beserta bukti sebelum/sesudah
yang diambil dari perangkat nyata dan dari APK rilis yang benar-benar
dibangun.

## Identitas

| | |
| --- | --- |
| Nama | Muhammad Zuhdi Yudadharma |
| NIM | 244107020017 |
| Kelas | TI-3H |
| Repository | `Zuhdiaja/244107020017-mobile-course` |
| Project yang diperiksa | `_12_week_12_testing_quality_assurance` |
| Versi | `1.0.0+3` → **`1.0.0+4`** |
| Perangkat uji | Oppo CPH2363, Android 14 (SDK 34), `ro.debuggable=0` |

## Ringkasan hasil

| Aspek | Sebelum (Minggu 14) | Sesudah (Minggu 15) |
| --- | --- | --- |
| API key Gemini | query param `?key=...` di URL | header `x-goog-api-key` |
| Log debug | `print` / `debugPrint` aktif di rilis | `AppLog` bergerbang `kDebugMode` + redaksi |
| `TokenStore.clear()` | `deleteAll()`  menghapus API key AI juga | hanya 2 kunci token |
| Base URL API | hardcoded di `api_client.dart` | `--dart-define=API_BASE_URL` |
| Manifest Android | tanpa atribut keamanan | `allowBackup=false`, `usesCleartextTraffic=false`, `networkSecurityConfig`, label produk |
| Network security config | tidak ada | hanya CA sistem, cleartext ditolak |
| Obfuscation rilis | tidak dipakai | `--obfuscate --split-debug-info` |
| Test | 139 lulus | **163 lulus** (24 test keamanan baru) |
| Temuan terbuka | 8 | 0 kritis, 3 risiko diterima (terdokumentasi) |

#

## Kode yang diubah (di project Minggu 12)

| Berkas | Perubahan |
| --- | --- |
| `lib/core/app_log.dart` | **baru**  `AppLog` bergerbang `kDebugMode` + `redactSecrets()` |
| `lib/core/config.dart` | **baru**  `apiBaseUrl` dari `--dart-define`, `resolveApiBaseUrl()`, `isSecureBaseUrl()` |
| `lib/features/assistant/data/datasources/gemini_api_client.dart` | kunci API pindah dari query param ke header |
| `lib/features/auth/data/datasources/token_store.dart` | `clear()` hanya menghapus kunci token; opsi Android/iOS eksplisit |
| `lib/features/auth/data/datasources/api_client.dart` | base URL dari `config.dart` + timeout |
| `lib/main.dart` | `print` → `AppLog` |
| `lib/features/notifications/data/push_service.dart` | `debugPrint` → `AppLog` (4 titik) |
| `lib/core/telemetry_test_tools.dart` | `debugPrint` → `AppLog` |
| `android/app/src/main/AndroidManifest.xml` | `allowBackup`, `usesCleartextTraffic`, `networkSecurityConfig`, label |
| `android/app/src/main/res/xml/network_security_config.xml` | **baru** |
| `test/security_hardening_test.dart` | **baru**  24 test |
| `pubspec.yaml` | versi `1.0.0+4` |

## Cara menjalankan

Semua perintah dari root repository.

### 1. Pemeriksaan statis + test

```powershell
powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\security_scan.ps1
```

Menjalankan `dart format`, `flutter analyze --fatal-infos`, `flutter test`,
lalu memindai `lib/` dan `android/` untuk kunci API, blok private key, dan
`print`/`debugPrint`. Hasil: `docs/evidence/security-scan.{json,log}`.
Keluar dengan kode 1 bila ada temuan keras.

### 2. Build rilis ter-obfuscate + periksa manifest APK

```powershell
powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\release_build_secure.ps1
```

Menghasilkan APK + AAB dengan `--obfuscate --split-debug-info=build/symbols`,
lalu membaca manifest **dari dalam APK** dengan `aapt2 dump xmltree` dan
memastikan `allowBackup=false`, `usesCleartextTraffic=false`,
`networkSecurityConfig` terpasang, label benar, dan `debuggable` tidak ada.

### 3. Bukti dari perangkat (build debug)

```powershell
powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\device_evidence.ps1 `
    -Label "01-beranda-debug" -Logcat
```

Memasang build debug, menginventaris `shared_prefs` lewat `run-as`, mengambil
screenshot, dan memeriksa logcat. Gagal bila token/API key ditemukan dalam
bentuk teks biasa.

### 4. Bukti negatif (build rilis)

```powershell
powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\release_log_check.ps1
```

Memasang APK rilis, menjalankannya, lalu memastikan kanal `campus_notify`
kosong dan `run-as` ditolak.

## Hasil yang benar-benar diperoleh

| Bukti | Hasil |
| --- | --- |
| `security_scan.ps1` | `PASS`  format/analyze/test hijau, 0 temuan pindai, 4/4 atribut manifest |
| `flutter test` | **163 test lulus** |
| `release_build_secure.ps1` | `PASS`  4/4 atribut manifest APK, `debuggable` tidak ada, 3 berkas simbol (7,73 MB) |
| `device_evidence.ps1` | `shared_prefs` hanya berisi ciphertext base64; 0 penanda teks biasa |
| `release_log_check.ps1` | `PASS`  0 baris `campus_notify`, 0 nilai utuh, `run-as` ditolak |

## Batasan yang diakui

Lihat bagian 7 [`docs/security-review.md`](docs/security-review.md) dan
[`docs/risk-register.md`](docs/risk-register.md). Ringkasnya:

- **Backend belum ada.** Otorisasi dan validasi input di server belum dapat
  diuji; aplikasi masih memakai mock login. Ini risiko arsitektural yang
  dicatat, bukan diperbaiki.
- **Certificate pinning belum dipasang.** Tanpa backend milik sendiri,
  pinning ke domain Google justru menambah risiko kegagalan total saat rotasi
  sertifikat. Rencananya ada di risk register.
- **Build rilis masih ditandatangani debug keystore** (warisan Minggu 13/14).
- **Perangkat tidak di-root**, jadi uji ekstraksi data pada perangkat
  ter-root tidak dilakukan.
- **MobSF tidak dijalankan.** Diganti `aapt2` + pemindaian teks manual yang
  dapat diulang siapa pun tanpa instalasi tambahan.
