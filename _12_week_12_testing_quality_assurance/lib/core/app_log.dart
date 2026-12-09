import 'package:flutter/foundation.dart';

/// Penerima satu baris log. Bisa diganti di test agar isi log bisa diperiksa
/// tanpa membaca output terminal.
typedef LogSink = void Function(String line);

/// Pencatat log aplikasi — satu-satunya pintu keluar pesan diagnostik.
///
/// Alasan kelas ini ada (Minggu 15, temuan SEC-003):
///
/// - `print` dan `debugPrint` **tetap mencetak di build release**. Artinya
///   payload notifikasi, token FCM, dan pesan error yang "hanya untuk debug"
///   ikut terbaca siapa pun yang memasang adb atau mengambil log perangkat.
///   Di sini seluruh penulisan bergerbang [enabled], yang bernilai
///   `kDebugMode` — `false` pada `flutter build --release`, sehingga tidak ada
///   satu pun baris yang ditulis pada build yang dibagikan ke pengguna.
/// - Setiap pesan dilewatkan [redactSecrets] lebih dulu. Gerbang saja tidak
///   cukup: satu `print` baru di masa depan akan langsung membocorkan nilai
///   sensitif. Redaksi membuat kesalahan itu tidak berakibat fatal.
/// - Nama kanal tetap (`campus_notify`) ditulis di awal setiap baris supaya
///   `adb logcat` bisa disaring dengan `campus_notify` saat mengambil bukti.
///
/// Batas yang diakui: redaksi bekerja pada **teks** yang kita kirim, bukan
/// pada data yang sudah terlanjur ditulis oleh paket lain (mis. Dio bila
/// `LogInterceptor` dipasang). Karena itu `LogInterceptor` tidak dipakai.
abstract final class AppLog {
  static const channel = 'campus_notify';

  static bool _enabled = kDebugMode;

  /// `true` bila log ditulis. Nilainya `kDebugMode`; test boleh menimpanya.
  static bool get enabled => _enabled;

  @visibleForTesting
  static set enabled(bool value) => _enabled = value;

  static LogSink _sink = _defaultSink;

  @visibleForTesting
  static set sink(LogSink value) => _sink = value;

  /// Kembalikan penerima ke bawaan (dipakai `tearDown` test).
  @visibleForTesting
  static void resetSink() => _sink = _defaultSink;

  static void debug(String message) => _write('debug', message);

  static void warn(String message, {Object? error}) =>
      _write('warn', message, error: error);

  static void error(String message, {Object? error, StackTrace? stack}) =>
      _write('error', message, error: error, stack: stack);

  static void _write(
    String level,
    String message, {
    Object? error,
    StackTrace? stack,
  }) {
    if (!_enabled) return;
    _sink('$channel [$level] ${redactSecrets(message)}');
    if (error != null) {
      _sink('$channel [$level] penyebab: ${redactSecrets('$error')}');
    }
    if (stack != null) {
      // Stack trace tidak memuat nilai rahasia, tetapi tetap disaring agar
      // satu aturan berlaku untuk semua keluaran.
      _sink('$channel [$level] stack: ${redactSecrets('$stack')}');
    }
  }
}

/// Penerima bawaan: `debugPrint`.
///
/// Ini satu-satunya `debugPrint` yang tersisa di `lib/` — disengaja, dan
/// dijaga test regresi (`test/security_hardening_test.dart`) yang melarang
/// `print`/`debugPrint` di berkas lain. Aman karena seluruh pemanggilan
/// melewati gerbang [AppLog.enabled]; pada build rilis `kDebugMode` bernilai
/// `false`, sehingga `debugPrint` ini tidak pernah dieksekusi.
///
/// `dart:developer` sengaja tidak dipakai: keluarannya hanya terlihat lewat
/// VM service/DevTools dan tidak muncul di `adb logcat` pada peluncuran
/// biasa, padahal justru logcat yang dipakai saat mengambil bukti uji.
void _defaultSink(String line) => debugPrint(line);

// ---------------------------------------------------------------------------
// Redaksi nilai sensitif
// ---------------------------------------------------------------------------

/// `Authorization: Bearer <token>` dan bentuk `Bearer <token>` lainnya.
final _bearer = RegExp(r'(Bearer\s+)[A-Za-z0-9\-._~+/]+=*');

/// Pasangan `key=value` untuk nama kunci yang lazim membawa rahasia,
/// termasuk `?key=` milik Google Generative Language API (temuan SEC-001).
final _secretPair = RegExp(
  r'((?:api[_-]?key|key|token|access_token|refresh_token|password|secret|'
  r'signature)=)[^\s&",}]+',
  caseSensitive: false,
);

/// Kunci API Google mentah (`AIza...`) yang muncul tanpa nama parameter,
/// mis. di dalam pesan error atau `toString()` sebuah objek.
final _googleApiKey = RegExp(r'AIza[0-9A-Za-z\-_]{10,}');

/// Menyamarkan nilai sensitif pada teks log.
///
/// Fungsi murni: tidak menyentuh I/O, sehingga bisa diuji langsung dan
/// dipakai ulang oleh siapa pun yang perlu menulis pesan diagnostik.
String redactSecrets(String input) {
  var out = input.replaceAllMapped(_bearer, (m) => '${m[1]}<redacted>');
  out = out.replaceAllMapped(_secretPair, (m) => '${m[1]}<redacted>');
  out = out.replaceAllMapped(_googleApiKey, (_) => '<redacted-api-key>');
  return out;
}
