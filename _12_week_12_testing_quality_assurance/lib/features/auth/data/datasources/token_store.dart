import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Sumber data lokal: penyimpanan token yang aman.
///
/// Berada di layer `data` karena ia tahu detail teknis
/// (`flutter_secure_storage`). Domain tidak pernah menyentuh kelas ini.
///
/// Method di sini sengaja melempar exception bila gagal; repository
/// (`AuthRepositoryImpl`) yang menangkapnya dan mengubahnya menjadi [Failure].
/// Dengan begitu exception tidak pernah bocor sampai presentation.
///
/// **Minggu 15:** tiga hal diperbaiki di sini.
///
/// 1. `clear()` sebelumnya memanggil `deleteAll()`. Akibatnya logout sesi
///    ikut menghapus `ai_api_key` milik fitur asisten — data milik pengguna
///    yang tidak ada hubungannya dengan sesi, dan pengguna harus menempel
///    ulang kuncinya. Sekarang hanya dua kunci milik kelas ini yang dihapus
///    (temuan SEC-004).
/// 2. Opsi Android ditulis eksplisit. Banyak contoh di internet memakai
///    `AndroidOptions(encryptedSharedPreferences: true)`; parameter itu
///    **tidak ada lagi** di `flutter_secure_storage` 11.x. Versi 11 sudah
///    memakai AES-GCM dengan kunci yang dibungkus KeyStore
///    (`RSA/ECB/OAEPWithSHA-256AndMGF1Padding`) sebagai default, jadi tidak
///    ada yang perlu dinyalakan. Menuliskannya eksplisit membuat review
///    tidak perlu menebak apa yang dipakai.
/// 3. Token tidak pernah ditulis ke log: tidak ada `print` di kelas ini,
///    dan pemanggilnya (`main.dart`, `push_service.dart`) memakai `AppLog`
///    yang menyaring nilai sensitif.
class TokenStore {
  TokenStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // Setara default paket; ditulis agar terlihat pada review.
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              // Token hanya dibaca aplikasi ini, setelah perangkat pertama
              // kali dibuka, dan tidak ikut tersinkron ke iCloud.
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';

  /// Dua kunci yang dimiliki kelas ini. Dipakai juga oleh test untuk
  /// membuktikan `clear()` tidak menyentuh data fitur lain.
  static const ownedKeys = [_accessKey, _refreshKey];

  Future<void> save({required String access, required String refresh}) async {
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<String?> readAccess() => _storage.read(key: _accessKey);
  Future<String?> readRefresh() => _storage.read(key: _refreshKey);

  /// Hapus sesi saja — bukan seluruh isi secure storage.
  ///
  /// `deleteAll()` akan ikut menghapus API key asisten AI, dan karena
  /// `flutter_secure_storage` dipakai bersama oleh dua fitur, efek samping
  /// itu nyata (SEC-004). Daftar kunci yang dihapus sengaja eksplisit agar
  /// kunci baru di masa depan tidak terhapus tanpa sengaja.
  Future<void> clear() async {
    for (final key in ownedKeys) {
      await _storage.delete(key: key);
    }
  }
}
