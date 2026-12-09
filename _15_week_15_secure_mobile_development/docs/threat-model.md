# Threat Model  Campus Notify

Threat model ringkas untuk aplikasi `campus_notify` (project
`_12_week_12_testing_quality_assurance`). Disusun dengan empat pertanyaan
codelab: apa yang dilindungi, siapa yang menyalahgunakan, bagaimana jalur
serangannya, kontrol apa yang tersedia.

Batas sistem: aplikasi Flutter di perangkat Android, secure storage
perangkat, Firebase (FCM, Analytics, Crashlytics), Google Generative Language
API (Gemini), dan backend kampus yang **belum ada** (masih mock).

## 1. Aset

| ID | Aset | Klasifikasi | Lokasi | Dampak bila bocor |
| --- | --- | --- | --- | --- |
| A1 | Access token sesi | Terbatas | `flutter_secure_storage` | Pengambilalihan sesi pengguna |
| A2 | Refresh token | Terbatas | `flutter_secure_storage` | Sesi dapat diperpanjang tanpa batas |
| A3 | API key Gemini milik pengguna | Terbatas | `flutter_secure_storage`, lalu header HTTP | Penyalahgunaan kuota/biaya atas nama pengguna |
| A4 | Token registrasi FCM | Konfidensial | secure storage + dikirim ke backend | Pengiriman notifikasi palsu ke perangkat |
| A5 | Kredensial login (email + password) | Terbatas | hanya di memori saat submit | Pengambilalihan akun |
| A6 | Isi pengumuman kampus | Publik | backend + cache memori | Reputasi institusi bila dipalsukan |
| A7 | Riwayat pertanyaan ke asisten AI | Konfidensial | memori + dikirim ke Gemini | Kebocoran kebiasaan/minat pengguna |
| A8 | Artefak build (APK/AAB) + peta simbol | Internal | CI, `build/` | Pembongkaran logika, pemalsuan aplikasi |

## 2. Aktor dan kemampuan

| Aktor | Kemampuan | Motivasi |
| --- | --- | --- |
| Pengguna sah | akses penuh ke perangkat sendiri |  |
| Penyerang dengan akses fisik | memegang perangkat tak terkunci, dapat memasang CA, dapat mencadangkan data | mencuri sesi |
| Penyerang di jaringan | menguasai Wi-Fi publik, dapat melakukan MITM | menyadap token |
| Pihak ketiga rantai pasok | pemilik paket/action yang dipakai | menyisipkan kode |
| Pengguna nakal | akun sah, mencoba mengakses objek milik orang lain | eskalasi hak |

## 3. Ancaman dan kontrol

Format: ancaman → jalur → kontrol yang **sudah ada** (kolom "status" merujuk
temuan di `security-review.md`).

| ID | Ancaman | Jalur | Kontrol | Status |
| --- | --- | --- | --- | --- |
| T1 | Token dibaca dari penyimpanan biasa | `SharedPreferences`/file/cache | `flutter_secure_storage` (AES-GCM + KeyStore) sejak Minggu 6 | ada, dibuktikan (SEC-004, bukti `shared-prefs.txt`) |
| T2 | Token/API key bocor lewat log perangkat | `print`/`debugPrint` di rilis | `AppLog` bergerbang `kDebugMode` + `redactSecrets` | **diperbaiki Minggu 15** (SEC-003) |
| T3 | API key bocor lewat URL | query param ikut `DioException.toString()`, proxy, log | kunci pindah ke header `x-goog-api-key` | **diperbaiki** (SEC-001) |
| T4 | Data aplikasi disalin lewat backup | `adb backup`, auto-backup Google | `allowBackup=false` | **diperbaiki** (SEC-002) |
| T5 | Penyadapan token di jaringan | HTTP tanpa TLS, CA palsu | `usesCleartextTraffic=false` + network security config (hanya CA sistem) | **diperbaiki**; pinning belum (R-02) |
| T6 | Logout menghapus data pengguna lain | `deleteAll()` di secure storage | `clear()` hanya menghapus 2 kunci token | **diperbaiki** (SEC-004) |
| T7 | Kode rilis mudah dibongkar | APK tanpa obfuscation | `--obfuscate --split-debug-info` | **diperbaiki** (SEC-006) |
| T8 | Akses objek milik pengguna lain (IDOR) | memanggil endpoint dengan ID lain | otorisasi server | **belum ada**  backend belum ada (R-01) |
| T9 | Input berbahaya diterima server | input klien dimanipulasi | validasi server | **belum ada**  backend belum ada (R-01) |
| T10 | Dependensi rentan/usang | paket tidak terpelihara | `pubspec.lock`, review manual | sebagian (R-04) |
| T11 | Aplikasi palsu ditandatangani kunci publik | debug keystore dipakai untuk rilis | signing rilis + secret | **belum** (R-03) |
| T12 | Data pribadi terkirim ke AI | prompt memuat identitas | prompt hanya memuat judul pengumuman + pertanyaan | ada (dijaga `AppEvents` + teks halaman) |
| T13 | Payload notifikasi ter-cache sebagai teks biasa | cache internal FCM | tidak dikontrol aplikasi | **risiko diterima** (R-05) |

## 4. Penilaian risiko awal

Skala: Likelihood (L) dan Impact (I) 1–5; skor = L × I. Ambang: ≥15 tinggi,
8–14 sedang, ≤7 rendah.

| ID | Ancaman | L | I | Skor | Prioritas |
| --- | --- | --- | --- | --- | --- |
| T1 | Token di penyimpanan biasa | 3 | 5 | 15 | **Tinggi**  sudah dikontrol sejak Minggu 6 |
| T2 | Kebocoran lewat log | 5 | 4 | 20 | **Tinggi**  dikerjakan pertama |
| T3 | API key di URL | 3 | 4 | 12 | Sedang  dikerjakan |
| T4 | Backup | 3 | 4 | 12 | Sedang  dikerjakan |
| T5 | Penyadapan jaringan | 3 | 5 | 15 | **Tinggi**  dikerjakan sebagian |
| T6 | `deleteAll()` | 4 | 2 | 8 | Sedang  dikerjakan |
| T7 | Tanpa obfuscation | 4 | 2 | 8 | Sedang  dikerjakan |
| T8 | IDOR | 3 | 5 | 15 | **Tinggi**  tidak dapat dikerjakan (tanpa backend) |
| T9 | Validasi server | 3 | 4 | 12 | Sedang  tidak dapat dikerjakan |
| T10 | Dependensi | 3 | 3 | 9 | Sedang  dipantau |
| T11 | Debug signing | 2 | 5 | 10 | Sedang  diwarisi, dicatat |
| T12 | Data pribadi ke AI | 2 | 4 | 8 | Sedang  dikontrol |
| T13 | Cache FCM | 3 | 2 | 6 | Rendah  diterima |

## 5. Yang tidak masuk cakupan

- Serangan pada backend (tidak ada).
- Eksploitasi kernel/perangkat ter-root (perangkat uji tidak di-root).
- Rekayasa balik mendalam atas APK (hanya pemeriksaan manifest + hash).
- Firebase Console (kontrol akses dashboard di luar kode aplikasi).

## 6. Kesimpulan

Dua risiko berskor tertinggi yang **dapat** dikendalikan dari sisi klien
(kebocoran log dan penyadapan jaringan) sudah ditangani dan dibuktikan pada
perangkat. Risiko tertinggi yang **tidak** dapat dikendalikan dari klien
adalah otorisasi server (T8/T9): selama backend belum ada, aplikasi tidak
boleh dianggap siap produksi, sekalipun seluruh temuan klien sudah ditutup.
