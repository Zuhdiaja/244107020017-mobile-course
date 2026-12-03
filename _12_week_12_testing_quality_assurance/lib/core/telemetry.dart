import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Nama event Analytics yang diizinkan beserta parameter yang boleh dikirim.
///
/// Kamus ini adalah gerbang terakhir sebelum data meninggalkan perangkat:
/// [Telemetry.logEvent] membuang setiap parameter yang tidak terdaftar di
/// sini, sehingga teks pertanyaan, email, token, atau ID pengguna tidak
/// pernah ikut terkirim meski suatu saat ada yang menambahkannya secara
/// tidak sengaja.
///
/// Menambah event/parameter berarti menambah baris di sini **dan** di
/// `_14_week_14_deployment_monitoring/docs/monitoring-plan.md`.
abstract final class AppEvents {
  /// Pengguna menekan kirim di halaman Asisten Kampus.
  ///
  /// Parameter: `screen_name` (selalu `assistant`) dan `result`
  /// (`ok` bila balasan diterima, `failure` bila use case menolak/gagal).
  /// Isi pertanyaan tidak pernah dicatat.
  static const assistantQuestionSent = 'assistant_question_sent';

  /// Uji manual Minggu 14: bukti event non-sensitif sampai di dashboard.
  static const betaFeedbackSent = 'beta_feedback_sent';

  /// Parameter yang boleh dikirim untuk tiap event.
  static const Map<String, Set<String>> allowedParameters = {
    assistantQuestionSent: {'screen_name', 'result'},
    betaFeedbackSent: {'screen_name', 'rating'},
  };
}

/// Parameter yang lolos saringan: hanya key yang terdaftar untuk [name].
///
/// Nilai tetap harus `String`, `int`, atau `double` — tipe lain dibuang,
/// karena Analytics tidak menerimanya dan bisa gagal diam-diam.
Map<String, Object> sanitizeParameters(
  String name,
  Map<String, Object>? parameters,
) {
  if (parameters == null || parameters.isEmpty) return const {};
  final allowed = AppEvents.allowedParameters[name] ?? const <String>{};
  return {
    for (final entry in parameters.entries)
      if (allowed.contains(entry.key) &&
          (entry.value is String ||
              entry.value is int ||
              entry.value is double))
        entry.key: entry.value,
  };
}

/// Kontrak telemetri yang dipakai lapisan presentation.
///
/// Dipisah dari Firebase supaya widget test tidak perlu menyalakan
/// Firebase, dan supaya tidak ada satu pun layar yang mengimpor
/// `firebase_analytics`/`firebase_crashlytics` secara langsung.
abstract interface class Telemetry {
  /// Catat satu event Analytics. Nama dan parameter disaring lewat
  /// [sanitizeParameters]; implementasi wajib tidak melempar error ke UI.
  Future<void> logEvent(String name, {Map<String, Object>? parameters});

  /// Catat error non-fatal (tidak menutup aplikasi).
  Future<void> recordNonFatal(Object error, StackTrace stack, {String? reason});
}

/// Implementasi diam-diam: dipakai sebagai default provider dan di test.
///
/// Semua panggilan selesai seketika tanpa efek samping, sehingga 130 test
/// lama tetap berjalan tanpa Firebase dan tanpa jaringan.
class NoopTelemetry implements Telemetry {
  const NoopTelemetry();

  @override
  Future<void> logEvent(String name, {Map<String, Object>? parameters}) async {}

  @override
  Future<void> recordNonFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {}
}

/// Implementasi nyata: Firebase Analytics + Crashlytics.
///
/// Hanya dipasang di `main.dart` setelah `Firebase.initializeApp()` sukses.
class FirebaseTelemetry implements Telemetry {
  const FirebaseTelemetry();

  @override
  Future<void> logEvent(String name, {Map<String, Object>? parameters}) async {
    try {
      await FirebaseAnalytics.instance.logEvent(
        name: name,
        parameters: sanitizeParameters(name, parameters),
      );
    } catch (_) {
      // Telemetri tidak boleh menjatuhkan alur pengguna: kegagalan mencatat
      // event cukup diabaikan (dan tidak dilaporkan balik ke Crashlytics
      // agar tidak terjadi lingkaran laporan).
    }
  }

  @override
  Future<void> recordNonFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {
    try {
      await FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        reason: reason,
        fatal: false,
      );
    } catch (_) {
      // Sama seperti di atas: gagal mengirim laporan bukan alasan untuk
      // mengganggu pengguna.
    }
  }
}

/// Default aman: tanpa Firebase. `main.dart` menimpanya dengan
/// [FirebaseTelemetry] pada platform non-web.
final telemetryProvider = Provider<Telemetry>((ref) => const NoopTelemetry());
