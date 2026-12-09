# AI-Assisted Security Review — Catatan Verifikasi

Dokumen ini mencatat pemakaian AI selama review keamanan Minggu 15: prompt
yang dipakai, hipotesis yang dihasilkan, cara setiap hipotesis diverifikasi,
rekomendasi yang **ditolak**, dan temuan yang **awalnya terlewat** AI.

Tujuannya bukan mencatat "AI menemukan X", melainkan menunjukkan bahwa setiap
klaim diperiksa terhadap kode, versi paket, dan perilaku perangkat yang
sebenarnya. Nilai praktikum ini ada pada penalaran dan bukti, bukan pada
banyaknya temuan yang dihasilkan mesin.

## 1. Konteks dan batas aman

| Hal | Isi |
| --- | --- |
| Asisten | AI coding agent (OpenCode) dalam sesi yang sama dengan pengembangan |
| Kode yang dikirim | potongan berkas yang relevan (`token_store.dart`, `api_client.dart`, `gemini_api_client.dart`, `AndroidManifest.xml`, `main.dart`, `push_service.dart`) |
| Kode yang **tidak** dikirim | `google-services.json`, `service-account.json`, isi secure storage perangkat, logcat mentah berisi token |
| Data pribadi | tidak ada; akun uji memakai email fiktif |
| Kebijakan | AI hanya untuk hipotesis; keputusan dan verifikasi tetap manual |

Sebelum mengirim potongan kode ke AI, nilai yang bersifat rahasia disamarkan.
Satu-satunya nilai mirip kunci yang muncul di percakapan adalah
`AIza-rahasia-uji-123456` di dalam test — nilai buatan, bukan kunci nyata.

## 2. Prompt yang dipakai

```text
Peran: reviewer keamanan aplikasi mobile.
Konteks: aplikasi Flutter (campus_notify), autentikasi token di
flutter_secure_storage, Dio untuk HTTP, Firebase FCM/Crashlytics/Analytics,
target Android. Backend belum ada (login masih mock).
Tugas: petakan potongan kode berikut ke OWASP Mobile Top 10 (2024).
Untuk setiap temuan berikan: kategori, alasan, dampak, bukti yang perlu
diperiksa, dan langkah verifikasi. Tandai ketidakpastian. Jangan mengarang
API atau perilaku paket.

Kode (sudah disamarkan):
[DAPATKAN_POTONGAN_KODE_RELEVAN]
```

## 3. Hipotesis AI dan hasil verifikasi

| # | Hipotesis AI | Kategori | Verifikasi yang dilakukan | Keputusan |
| --- | --- | --- | --- | --- |
| H1 | Token disimpan dengan aman, tetapi `clear()` memakai `deleteAll()` sehingga menghapus kunci fitur lain | M9 | Membaca `token_store.dart` + `api_key_store.dart`; keduanya memakai `FlutterSecureStorage` yang sama | **Benar** → SEC-004, diperbaiki + 3 test |
| H2 | Kunci API dikirim sebagai query parameter sehingga bocor lewat URL/exception | M1 | Membaca `gemini_api_client.dart`; menelusuri `RequestOptions.uri` pada `DioException` | **Benar** → SEC-001, diperbaiki + 3 test |
| H3 | Manifest kemungkinan membiarkan backup aktif | M8 | Membaca `AndroidManifest.xml`: tidak ada `allowBackup` sama sekali | **Benar** → SEC-002 |
| H4 | `print`/`debugPrint` tetap mencetak pada build rilis | M6 | Membaca `main.dart`, `push_service.dart`; membuktikan dengan logcat build rilis | **Benar** → SEC-003, diperbaiki + dibuktikan |
| H5 | `flutter_secure_storage` perlu `encryptedSharedPreferences: true` | M9 | Memeriksa sumber paket 11.2.0 di pub cache | **Salah / usang** → **ditolak** (bagian 4) |
| H6 | Perlu `android:debuggable="false"` eksplisit di manifest | M8 | Membaca perilaku Gradle/AGP: build type debug menandai debuggable otomatis; menulisnya manual justru berisiko | **Tidak diterapkan**; diganti pemeriksaan bahwa atribut itu **tidak ada** pada manifest APK |
| H7 | Obfuscation menyembunyikan API key di dalam binary | M7 | Meninjau dokumentasi Flutter: `--obfuscate` menyamarkan nama simbol, **bukan** string literal | **Salah** → dikoreksi; kunci tidak pernah ditanam di binary, jadi tidak relevan |
| H8 | Perlu certificate pinning segera | M5 | Menganalisis konsekuensi rotasi sertifikat domain pihak ketiga | **Ditunda** dengan alasan tertulis (R-02) |
| H9 | Validasi input di klien sudah cukup | M4 | Menelusuri `validators.dart` dan pemakaiannya | **Salah** — hanya untuk UX; validasi server wajib (SEC-008) |

## 4. Rekomendasi yang ditolak

### 4.1 `AndroidOptions(encryptedSharedPreferences: true)`

Ini rekomendasi paling penting untuk dicatat, karena **sumbernya bukan AI
saja** — codelab Minggu 15 sendiri memuatnya:

```dart
const storage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);
```

Codelab sudah memberi peringatan "periksa dokumentasi versi paket yang Anda
gunakan karena nama opsi dapat berubah antarversi". Peringatan itu terbukti
perlu.

**Verifikasi.**

```powershell
Select-String -Path "$env:LOCALAPPDATA\Pub\Cache\hosted\pub.dev\flutter_secure_storage-11.2.0\lib\options\android_options.dart" `
    -Pattern "encryptedSharedPreferences"
# -> tidak ada hasil
```

Konstruktor `AndroidOptions` 11.2.0 hanya menerima: `resetOnError`,
`migrateOnAlgorithmChange`, `migrateWithBackup`, `enforceBiometrics`,
`requireBiometricsPerOperation`, `keyCipherAlgorithm`,
`storageCipherAlgorithm`, `biometricType`, `requireBiometricConfirmation`,
`preferencesKeyPrefix`, `storageNamespace`, `biometricPromptTitle`,
`biometricPromptSubtitle`, `biometricPromptNegativeButton`.

**Keputusan.** Tidak diterapkan. Menuliskan kode itu akan **gagal
dikompilasi**. Diganti `AndroidOptions()` polos dengan komentar yang
menjelaskan bahwa v11 sudah memakai AES-GCM + RSA key wrapping sebagai
default.

**Bukti bahwa default itu benar-benar aktif** — dari perangkat, bukan dari
dokumentasi:

```xml
<!-- shared_prefs/FlutterSecureStorageConfiguration:FlutterSecureStorage.xml -->
<string name="FlutterSecureSAlgorithmStorage">AES_GCM_NoPadding</string>
<string name="FlutterSecureSAlgorithmKey">RSA_ECB_OAEPwithSHA_256andMGF1Padding</string>
```

Sumber: `docs/evidence/device/shared-prefs.txt`.

### 4.2 Menuliskan `android:debuggable="false"`

Saran ini masuk akal secara permukaan, tetapi salah sasaran: AGP menulis
`debuggable="true"` hanya pada build type debug. Menambahkan
`android:debuggable="false"` di manifest sumber akan **menimpa** perilaku itu
dan membuat build debug tidak dapat di-`run-as` — justru menghilangkan
kemampuan diagnostik yang dibutuhkan.

**Keputusan.** Tidak diterapkan. Diganti pemeriksaan yang lebih tepat:
memastikan `android:debuggable` **tidak muncul** pada manifest APK rilis
(`release_build_secure.ps1`, lolos).

### 4.3 "Obfuscation melindungi API key"

**Keputusan.** Ditolak sebagai klaim yang menyesatkan. Kunci Gemini tidak
pernah ada di binary (dimasukkan pengguna dan disimpan di secure storage),
jadi obfuscation tidak relevan untuk melindunginya. Obfuscation tetap
diterapkan untuk alasan yang benar: menaikkan biaya analisis kode (M7),
bukan menyembunyikan rahasia.

## 5. Temuan yang **terlewat** AI (false negative)

Ini bagian yang paling penting dari catatan verifikasi: apa yang tidak
ditemukan mesin.

| Temuan | Mengapa terlewat | Bagaimana akhirnya ditemukan |
| --- | --- | --- |
| Cache payload FCM sebagai teks biasa (SEC-007) | AI hanya membaca kode Dart; berkas `shared_prefs` ditulis **library**, bukan aplikasi | Inventaris `shared_prefs` lewat `run-as` pada perangkat |
| Token FCM tersimpan teks biasa oleh `com.google.android.gms.appid.xml` | Sama seperti di atas | Bukti perangkat yang sama |
| Label aplikasi masih `_06_week_6_authentication_security_fcm` | AI fokus pada atribut keamanan, bukan atribut yang dilihat pengguna | Membaca manifest baris per baris saat menulis perbaikan |
| `AppLog` awal memakai `dart:developer` sehingga tidak muncul di logcat | Rekomendasi AI tidak memperhitungkan cara bukti diambil | Uji nyata: 0 baris `campus_notify` pada build debug → diperbaiki |

Pelajaran yang diambil: **review statis saja tidak cukup**. Empat dari lima
temuan di atas hanya terlihat setelah aplikasi benar-benar dijalankan dan
direktori datanya diperiksa. Itulah alasan `device_evidence.ps1` ada di
folder `tool/`.

## 6. Checklist verifikasi yang dipakai

Setiap temuan AI melewati daftar ini sebelum masuk laporan:

- [x] Apakah temuan merujuk kode yang **benar-benar ada** pada versi saat ini?
      (dibaca ulang berkasnya, bukan dari ingatan)
- [x] Apakah ada **false positive** akibat konteks yang tidak lengkap?
      (contoh: H6 `debuggable`, H9 validasi klien)
- [x] Apakah ada **false negative** yang tidak disebut AI?
      (bagian 5 — empat temuan)
- [x] Apakah rekomendasi masih berlaku untuk **versi paket** yang dipakai?
      (bagian 4.1 — tidak)
- [x] Apakah perbaikan berpotensi menimbulkan **risiko baru**?
      (contoh: obfuscation vs. simbol; `debuggable` vs. `run-as`)
- [x] Apakah tersedia **test, bukti reproduksi, atau dokumentasi resmi**?
      (setiap perbaikan punya test atau bukti perangkat)

## 7. Kesimpulan

Dari 9 hipotesis AI, **5 benar dan diterapkan** (H1–H4, sebagian H8), **3
ditolak setelah verifikasi** (H5, H6, H7), dan **1 dikoreksi** (H9). AI juga
**melewatkan 4 temuan** yang hanya muncul dari bukti perangkat.

Rasio itu bukan alasan meninggalkan AI sebagai alat review — mempercepat
inventaris dan memberi hipotesis awal tetap berguna — tetapi menjadi alasan
kuat mengapa setiap klaim harus diuji. Rekomendasi yang tampak paling
otoritatif (berasal dari codelab resmi) justru yang paling jelas salah untuk
versi paket ini.
