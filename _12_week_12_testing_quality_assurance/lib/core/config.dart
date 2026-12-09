/// Konfigurasi build-time aplikasi.
///
/// Nilai di sini **bukan** rahasia. Codelab Minggu 15 menegaskan bahwa
/// `--dart-define` ikut terkompilasi ke dalam aplikasi dan dapat diekstrak
/// dari APK, jadi yang boleh lewat sini hanya alamat server, nama
/// environment, atau sakelar fitur — tidak pernah API key, token, atau
/// password. Kunci API asisten AI tetap milik pengguna dan disimpan di
/// secure storage (`ApiKeyStore`).
///
/// Sebelum Minggu 15 alamat server ditulis langsung di `api_client.dart`
/// (temuan SEC-005). Akibatnya build staging dan produksi tidak bisa
/// dibedakan tanpa mengubah kode, dan tidak ada satu tempat untuk meninjau
/// alamat mana yang benar-benar dipakai sebuah artefak.
library;

/// Alamat default bila `--dart-define=API_BASE_URL` tidak diberikan.
///
/// Sengaja memakai HTTPS dan domain `.test` (TLD yang dijamin tidak pernah
/// terdaftar) supaya build tanpa konfigurasi gagal dengan jelas, bukan
/// diam-diam mengirim data ke server orang lain.
const String kDefaultApiBaseUrl = 'https://example-campus-api.test';

const String _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// Alamat API yang dipakai aplikasi.
///
/// ```bash
/// flutter run --dart-define=API_BASE_URL=https://staging.example.ac.id
/// flutter build appbundle --release \
///   --dart-define=API_BASE_URL=https://api.example.ac.id
/// ```
String get apiBaseUrl => resolveApiBaseUrl(_envApiBaseUrl);

/// Membersihkan nilai konfigurasi: spasi dibuang dan garis miring di akhir
/// dihilangkan agar penggabungan path di Dio tidak menghasilkan `//`.
///
/// Nilai kosong berarti "tidak dikonfigurasi" dan jatuh ke
/// [kDefaultApiBaseUrl]. Dipisah sebagai fungsi murni supaya aturannya bisa
/// diuji tanpa menjalankan build dengan `--dart-define` yang berbeda.
String resolveApiBaseUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return kDefaultApiBaseUrl;
  return trimmed.replaceFirst(RegExp(r'/+$'), '');
}

/// `true` bila [url] memakai HTTPS.
///
/// Dipakai sebagai pemeriksaan cepat pada review keamanan: komunikasi yang
/// membawa data pengguna wajib lewat TLS (OWASP M5).
bool isSecureBaseUrl(String url) => url.toLowerCase().startsWith('https://');
