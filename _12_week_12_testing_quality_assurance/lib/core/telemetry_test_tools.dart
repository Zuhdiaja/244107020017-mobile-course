import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Sakelar compile-time untuk alat uji telemetri Minggu 14.
///
/// Hanya aktif bila build dijalankan dengan
/// `--dart-define=TELEMETRY_TEST_TOOLS=true`. Pada build release biasa
/// nilainya `false`, sehingga menu uji (long-press judul Beranda) tidak
/// pernah muncul dan seluruh berkas ini dibuang oleh tree shaking.
///
/// Alasan dipisah dari `core/telemetry.dart`: kontrak [Telemetry] sengaja
/// tidak punya metode "buat crash", karena aplikasi produksi tidak boleh
/// punya jalan untuk menjatuhkan dirinya sendiri.
const bool kTelemetryTestTools = bool.fromEnvironment('TELEMETRY_TEST_TOOLS');

/// Event non-sensitif untuk membuktikan jalur Analytics hidup.
///
/// Parameter `rating` sengaja angka tetap, bukan input pengguna: tujuannya
/// menguji pipa, bukan mengumpulkan data.
Future<void> logBetaFeedbackTestEvent() {
  return FirebaseAnalytics.instance.logEvent(
    name: 'beta_feedback_sent',
    parameters: const {'screen_name': 'home', 'rating': 5},
  );
}

/// Error non-fatal buatan: muncul di Crashlytics tanpa menutup aplikasi.
Future<void> sendNonFatalTestError() {
  return FirebaseCrashlytics.instance.recordError(
    Exception('Uji non-fatal Minggu 14'),
    StackTrace.current,
    reason: 'telemetry_test_tools:non_fatal',
    fatal: false,
  );
}

/// Crash fatal buatan.
///
/// Memakai `crash()` (crash native yang disengaja), bukan `throw`, supaya
/// aplikasi benar-benar tertutup seperti crash sungguhan. Android baru
/// mengirim laporan saat aplikasi dibuka lagi — jadi setelah ini aplikasi
/// **harus** dijalankan ulang agar laporan muncul di dashboard.
Future<void> forceFatalTestCrash() async {
  FirebaseCrashlytics.instance.crash();
}

/// Mencetak penanda ke log agar urutan uji bisa dicocokkan dengan logcat.
void logTestStep(String step) {
  debugPrint('[TELEMETRY-TEST] $step');
}
