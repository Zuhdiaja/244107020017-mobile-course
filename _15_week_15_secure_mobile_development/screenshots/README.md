# Bukti visual

Semua tangkapan layar diambil dari perangkat **sendiri** (Oppo CPH2363,
Android 14) dengan `adb shell screencap`. Tidak ada data pribadi asli:
akun uji memakai email fiktif, dan nilai token yang tampil sudah dipotong
oleh aplikasi sendiri (`maskSecret`) sebelum masuk ke layar.

| Berkas | Build | Yang dibuktikan |
| --- | --- | --- |
| `01-beranda-debug.png` | debug (`1.0.0+4`) | Aplikasi berjalan setelah hardening; token sesi dan token FCM tampil **terpotong** (`mock-access-...`, `f7ucvfOkReiJ...`), bukan nilai utuh |
| `02-beranda-release.png` | release ter-obfuscate (`1.0.0+4`) | Build rilis ter-obfuscate berjalan normal — obfuscation tidak merusak UI |
| `03-pengumuman.png` | release ter-obfuscate | Fitur daftar pengumuman berfungsi pada build ter-obfuscate (parsing JSON manual tetap bekerja) |
| `04-asisten.png` | release ter-obfuscate | Halaman asisten AI + banner "API key belum diatur" — jalur kegagalan yang ramah, bukan crash |
| `05-pengaturan-ai.png` | release ter-obfuscate | Halaman Pengaturan AI: kolom kunci bersifat *obscured*, teks privasi menjelaskan data yang dikirim |

## Yang tidak difoto, dan mengapa

- **Layar login** — alur masuk otomatis karena sesi uji masih tersimpan.
  Bukti login ada di `test/login_page_test.dart` (widget test) dan pada kartu
  "Login berhasil" di tangkapan layar 01/02.
- **Isi secure storage** — dibuktikan sebagai **teks** di
  `docs/evidence/device/shared-prefs.txt`, bukan tangkapan layar, karena
  isinya berkas XML di dalam sandbox aplikasi.
- **Logcat** — dibuktikan sebagai berkas teks di `docs/evidence/device/`.

## Catatan keamanan

Tangkapan layar 01 sengaja diambil dari build **debug** karena build debug
yang mengizinkan `run-as`; build rilis tidak (dibuktikan
`release-log-check.json`: `runAsRejected: true`). Keduanya memakai versi
`1.0.0+4` sehingga dapat dibandingkan.
