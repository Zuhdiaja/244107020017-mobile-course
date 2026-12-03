# Rencana Monitoring — Minggu 14

Dokumen ini menjawab satu pertanyaan: **data apa yang boleh meninggalkan
perangkat, dan bagaimana data itu dipakai untuk memutuskan rilis?**

Berkas pendamping: [`release-report.md`](release-report.md) (bukti nyata),
[`ai-log-review.md`](ai-log-review.md) (pemakaian AI saat membaca log).

---

## 1. Prinsip

1. **Telemetri bukan fitur.** Kegagalan mencatat event tidak boleh mengubah
   perilaku aplikasi. Semua pemanggilan Analytics/Crashlytics dibungkus
   `try/catch` dan tidak di-`await` pada alur yang menunggu UI
   (`lib/core/telemetry.dart`).
2. **Daftar-izin, bukan daftar-larang.** Parameter yang tidak terdaftar di
   `AppEvents.allowedParameters` **dibuang** sebelum dikirim
   (`sanitizeParameters`). Menambah parameter berarti mengubah dua tempat:
   kode dan dokumen ini.
3. **Data agregat adalah sinyal, bukan bukti.** Crash-free 99% tidak
   membuktikan tidak ada bug; ia hanya menunjukkan bug itu jarang. Setiap
   kesimpulan harus disertai reproduksi.
4. **Tidak ada data produksi di lingkungan uji.** Uji memakai akun mock
   (`mock-access-for-<email>`) dan data pengumuman bawaan aplikasi.

---

## 2. Kamus event

Hanya dua event. Keduanya sengaja miskin informasi.

### `assistant_question_sent`

| Aspek | Isi |
| --- | --- |
| Kapan | Setelah use case `AskAssistant` selesai, baik berhasil maupun gagal |
| Dipanggil dari | `AssistantChatNotifier.send()` |
| Parameter | `screen_name` = `assistant`; `result` = `ok` \| `failure` |
| **Tidak** dikirim | teks pertanyaan, panjang pertanyaan, API key, email, ID sesi |
| Dipakai untuk | mengukur apakah fitur AI benar-benar dipakai, dan seberapa sering gagal |

Pertanyaan pengguna tidak pernah dicatat karena isinya bisa memuat data
pribadi (mis. "nilai saya kenapa belum keluar?") dan karena isi chat bukan
kebutuhan evaluasi rilis.

### `beta_feedback_sent`

| Aspek | Isi |
| --- | --- |
| Kapan | Hanya dari menu alat uji (build ber-flag) |
| Parameter | `screen_name` = `home`; `rating` = angka tetap `5` |
| Dipakai untuk | membuktikan pipa Analytics hidup sebelum build dibagikan |

`rating` sengaja konstanta, bukan input pengguna: tujuannya menguji pipa,
bukan mengumpulkan penilaian.

---

## 3. Data yang dilarang

| Kategori | Contoh | Alasan |
| --- | --- | --- |
| Kredensial | access/refresh token, API key Gemini, password | kebocoran langsung |
| Identitas | email, NIM, nama, nomor HP | bukan kebutuhan evaluasi |
| Isi percakapan | teks pertanyaan, jawaban AI, konteks pengumuman | bisa memuat data pribadi |
| Isi formulir | apa pun yang diketik pengguna | sama seperti di atas |
| Lokasi & perangkat | GPS, IMEI, advertising ID | tidak dipakai untuk keputusan rilis |

Aturan operasional:

- Sebelum mengirim log ke siapa pun (termasuk AI), jalankan penyamaran:
  token → `<TOKEN>`, email → `<EMAIL>`, ID → `<ID>`, URL privat → `<URL>`.
- `google-services.json` memang ada di repository, tetapi ia hanya berisi
  ID klien publik, bukan secret. Yang **tidak** boleh masuk repo:
  keystore, `key.properties`, service account JSON.
- Jangan menganggap nilai yang dikompilasi ke aplikasi (mis. API key yang
  di-`--dart-define`) sebagai rahasia: siapa pun bisa membongkar APK.

---

## 4. Alur triage

```text
Crashlytics / Analytics / laporan tester
        |
        +-- ada issue baru?
              |
              +-- ya -> cocokkan stack trace dengan kode (baris & berkas)
                        |
                        +-- bisa direproduksi lokal?
                              +-- ya -> perbaiki, tambah test regresi
                              +-- tidak -> cari kondisi khusus (versi Android,
                                          perangkat, state login)
              +-- tidak -> bandingkan crash-free users/sessions antar versi
```

Urutan bukti yang dipakai, dari paling kuat ke paling lemah:

1. Reproduksi lokal pada commit yang sama.
2. Stack trace + nomor baris yang cocok dengan kode di commit itu.
3. Laporan tester dengan langkah reproduksi.
4. Angka agregat dashboard.

Nomor 4 tidak pernah dipakai sendirian untuk menyimpulkan akar masalah.

---

## 5. Ambang keputusan rilis

| Kondisi | Keputusan |
| --- | --- |
| Crash pada alur utama (login, daftar pengumuman, buka detail) | **Tahan** ekspansi; perbaiki dulu |
| Crash-free sessions < 99% pada build beta | **Tahan**; investigasi sebelum menambah tester |
| Crash hanya pada fitur sekunder + ada jalan pintas | **Lanjutkan** dengan catatan known issue |
| Error non-fatal yang tidak mengubah hasil (mis. retry berhasil) | **Lanjutkan**, pantau tren |
| Kebocoran data pribadi di log/telemetri | **Hentikan** distribusi, hapus event, rilis perbaikan |

Rollback di App Distribution berbeda dari Play Store: tidak ada "rollback
track". Yang dilakukan adalah **berhenti membagikan build baru** dan
mengirim build perbaikan dengan `versionCode` lebih tinggi ke tester yang
sama. Karena itu setiap build wajib punya nomor unik.

---

## 6. Yang tetap manual

| Bagian | Alasan |
| --- | --- |
| Verifikasi dashboard | Butuh login Firebase Console; tidak ada API yang dipakai di sini |
| Uji di perangkat nyata | FCM, notifikasi lokal, secure storage tidak ada di runner CI |
| Keputusan lanjut/tahan | Butuh konteks produk, bukan hanya angka |
| Penyamaran log sebelum dibagikan | Tidak ada alat otomatis yang aman untuk semua format log |
