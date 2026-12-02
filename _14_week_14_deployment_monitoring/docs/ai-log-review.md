# Pemakaian AI saat Membaca Log — Minggu 14

Codelab meminta penggunaan AI dicatat: konteks log yang disamarkan, saran yang
diterima/ditolak, dan cara memverifikasinya. Dokumen ini mencatat apa yang
benar-benar terjadi, termasuk saran yang **salah**.

---

## 1. Aturan sebelum log dikirim ke AI

Tidak ada log yang dikirim ke layanan AI sebelum disamarkan. Yang diganti
sebelum menyalin:

| Asli | Diganti |
| --- | --- |
| access/refresh token (`mock-access-for-<email>`) | `<TOKEN>` |
| email (`beta.tester@polinema.ac.id`) | `<EMAIL>` |
| token FCM (`f7ucvfOkReiJ...`) | `<FCM_TOKEN>` |
| API key Gemini | `<API_KEY>` |
| nama perangkat & `device_id` | `<DEVICE>` |

Contoh nyata — baris log yang dipakai:

```text
V FA-SVC  : Logging event: origin=app,name=assistant_question_sent,
params=Bundle[{result=failure, screen_name=assistant, ...}]
```

Baris ini **tidak** butuh penyamaran karena memang tidak memuat data pribadi.
Inilah keuntungan desain daftar-izin di `AppEvents`: log yang dihasilkan
sendiri sudah aman dibagikan.

Sebaliknya, baris seperti ini **tidak pernah** disalin utuh:

```text
I flutter : Mendaftarkan device, token FCM: <FCM_TOKEN>
access : mock-access-...
```

---

## 2. Tiga pertanyaan yang diajukan ke AI

### 2.1 "Kenapa `output-metadata.json` tidak ada setelah build AAB?"

**Jawaban AI:** "File itu ditulis Gradle di `build/app/outputs/bundle/release/`;
kalau tidak ada, build mungkin gagal atau memakai cache lama."

**Verifikasi:** `Get-ChildItem build -Recurse -Filter output-metadata.json`.
Hasilnya: berkas **ada**, tetapi di `build/app/intermediates/bundle_ide_model/release/...`,
bukan di folder output. Jadi jawaban AI benar soal nama berkas, **salah soal
lokasi**.

**Keputusan:** tolak. Skrip `release_build.ps1` diubah membaca versi dari APK
lewat `aapt2 dump badging`, bukan dari JSON. Alasan yang lebih kuat: `aapt2`
membaca artefak yang benar-benar akan dipasang, sehingga tidak mungkin berbeda
dari `pubspec.yaml` tanpa ketahuan.

### 2.2 "Apakah `FirebaseCrashlytics.instance.crash()` cukup untuk menguji crash fatal?"

**Jawaban AI:** "Ya, panggil `crash()` lalu cek dashboard."

**Verifikasi di perangkat:** setelah `crash()`, aplikasi **memang** tertutup dan
logcat mencatat:

```text
E AndroidRuntime: FATAL EXCEPTION: main
E AndroidRuntime: io.flutter.plugins.firebase.crashlytics.FirebaseCrashlyticsTestCrash
V FirebaseCrashlytics: Persisting fatal event for session <SESSION>
```

Tetapi laporan **belum terkirim** saat itu. Crashlytics menulis ke disk dulu;
pengiriman terjadi pada start berikutnya. Tanpa membuka ulang aplikasi,
dashboard tetap kosong dan kita akan salah menyimpulkan "Crashlytics rusak".

**Keputusan:** terima sebagian. Saran AI ditambah satu langkah wajib: **buka
ulang aplikasi** setelah crash. Ini sudah ditulis di subtitle menu uji
("Buka ulang app setelah ini agar laporan terkirim") supaya tidak jadi jebakan
bagi penguji lain.

### 2.3 "Kenapa `adb shell input text` mengisi email jadi `fff@`?"

**Jawaban AI:** "Karakter `@` dan `.` perlu di-escape; gunakan `input text`
dengan tanda kutip tunggal."

**Verifikasi:** dicoba `input text 'beta.tester'` lalu keyevent `77` (`@`) lalu
`polinema.ac.id`. Hasilnya tetap kacau pada percobaan pertama, karena keyboard
Oppo mengaktifkan saran otomatis yang menimpa isi field.

**Keputusan:** tolak. Yang dipakai: `uiautomator dump` untuk membaca
`bounds` tombol, lalu tap pada koordinat yang benar. Pendekatan ini juga
menghasilkan bukti yang bisa diperiksa ulang (koordinat + screenshot), bukan
tebakan.

---

## 3. Saran AI yang dipakai

| Saran | Verifikasi |
| --- | --- |
| Bungkus telemetri di balik interface agar test tidak butuh Firebase | 139 test lulus tanpa Firebase; `NoopTelemetry` jadi default provider |
| Saring parameter dengan daftar-izin sebelum dikirim | `test/telemetry_test.dart` membuktikan `question`, `email`, `access_token` dibuang |
| Pakai `unawaited` agar pencatatan event tidak menunda balasan | Balasan tetap tampil; logcat menunjukkan event tercatat setelahnya |
| Aktifkan `log.tag.FA VERBOSE` untuk melihat payload event | Logcat menampilkan `params=Bundle[{result=failure, screen_name=assistant}]` |

---

## 4. Batas yang diakui

- AI **tidak** dipakai untuk memutuskan lanjut/tahan rilis. Keputusan itu
  diambil dari reproduksi di perangkat + log, sesuai
  [`monitoring-plan.md`](monitoring-plan.md) bagian 4.
- AI **tidak** diberi akses ke Firebase Console, keystore, atau
  `google-services.json`.
- Satu saran AI (2.1) terbukti salah dan tidak dipakai. Ini dicatat supaya
  dokumen ini tidak terlihat seperti pembenaran.
