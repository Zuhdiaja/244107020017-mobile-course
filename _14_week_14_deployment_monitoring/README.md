# Week 14: Deployment & Monitoring

Kandidat beta aplikasi `campus_notify` (project `_12_week_12_testing_quality_assurance`)
yang membawa Crashlytics + Analytics, dibangun dari pipeline Minggu 13, dan
didistribusikan lewat Firebase App Distribution.

Folder ini berisi **dokumentasi, skrip rilis, dan bukti** — bukan salinan kode
aplikasi. Perubahan kode berada di project Minggu 12 karena itulah aplikasi
terbaru dan satu-satunya yang diuji CI.

## Identitas

| | |
| --- | --- |
| Nama | Muhammad Zuhdi Yudadharma |
| NIM | 244107020017 |
| Kelas | TI-3H |
| Repository | `Zuhdiaja/244107020017-mobile-course` |
| Project yang dirilis | `_12_week_12_testing_quality_assurance` |
| Firebase project | `campus-notify-zuhdi` |

## Ringkasan hasil

| Aspek | Sebelum (Minggu 13) | Sesudah (Minggu 14) |
| --- | --- | --- |
| Versi | `1.0.0+2` | `1.0.0+3` |
| Telemetri | tidak ada | Crashlytics + Analytics, dibungkus `Telemetry` |
| Handler error global | tidak ada | `FlutterError.onError` + `PlatformDispatcher.instance.onError` |
| Event Analytics | tidak ada | 1 event non-sensitif (`assistant_question_sent`) |
| Test | 130 lulus | **139 lulus** (9 test telemetri baru) |
| Distribusi | artefak CI saja | Firebase App Distribution |
| Laporan rilis | – | [`docs/release-report.md`](docs/release-report.md) |

## Struktur

```text
_14_week_14_deployment_monitoring/
├── README.md
├── docs/
│   ├── release-report.md        # bukti distribusi, hasil uji, temuan, keputusan
│   ├── monitoring-plan.md       # kamus event, data terlarang, ambang triage
│   ├── ai-log-review.md         # pemakaian AI saat membaca log (tugas 5)
│   └── evidence/                # bukti mentah: JSON build, screenshot, logcat
└── tool/
    ├── release_build.ps1        # format+analyze+test+build, catat commit & SHA-256
    ├── distribute.ps1           # unggah ke Firebase App Distribution
    └── device_check.ps1         # screenshot + versi terpasang + logcat
```

## Kode yang ditambahkan

| Berkas | Isi |
| --- | --- |
| `lib/core/telemetry.dart` | Kontrak `Telemetry`, `NoopTelemetry`, `FirebaseTelemetry`, `AppEvents`, `sanitizeParameters` |
| `lib/core/telemetry_test_tools.dart` | Alat uji ber-flag `TELEMETRY_TEST_TOOLS` (event, non-fatal, crash fatal) |
| `lib/main.dart` | Handler error global + override provider telemetri |
| `lib/pages/home_page.dart` | Long-press judul → menu alat uji (hanya build ber-flag) |
| `lib/features/assistant/presentation/providers/assistant_providers.dart` | Pencatatan `assistant_question_sent` |
| `test/telemetry_test.dart` | 9 test: penyaringan parameter, event terkirim, tidak ada kebocoran |

## Cara menjalankan

### 1. Build kandidat beta

```powershell
# dari root repository
powershell -ExecutionPolicy Bypass -File _14_week_14_deployment_monitoring\tool\release_build.ps1
```

Menjalankan format, analyze, test, lalu build APK + AAB. Hasilnya ditulis ke
`docs/evidence/build-evidence.json` (commit, versi, ukuran, SHA-256).

### 2. Build dengan alat uji telemetri (untuk verifikasi dashboard)

```bash
flutter build apk --release --dart-define=TELEMETRY_TEST_TOOLS=true
```

Build ini **tidak** dibagikan ke tester. Alat uji hanya ada di build ber-flag.

### 3. Distribusi ke tester

```powershell
npm install -g firebase-tools   # sekali saja
firebase login                  # sekali saja
powershell -ExecutionPolicy Bypass -File _14_week_14_deployment_monitoring\tool\distribute.ps1 `
    -Testers "email-tester@gmail.com"
```

### 4. Ambil bukti dari perangkat

```powershell
powershell -ExecutionPolicy Bypass -File _14_week_14_deployment_monitoring\tool\device_check.ps1 `
    -Label "03-detail-pengumuman" -Logcat
```

## Batasan yang diakui

Lihat bagian 6 di [`docs/release-report.md`](docs/release-report.md). Ringkasnya:
distribusi lewat App Distribution (bukan Play Console), build ditandatangani
debug keystore, dan verifikasi dashboard memerlukan login Firebase Console.
