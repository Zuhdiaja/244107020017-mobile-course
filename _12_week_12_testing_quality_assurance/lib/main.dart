import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/app_log.dart';
import 'core/format.dart';
import 'core/telemetry.dart';
import 'features/auth/data/datasources/api_errors.dart';
import 'features/auth/presentation/providers/auth_providers.dart';
import 'features/notifications/data/push_service.dart';

/// Container global: dipakai router untuk membaca state auth di luar widget
/// tree (pola `container.read(authStateProvider)` pada redirect GoRouter).
///
/// Minggu 12: router dibangun lewat [createRouter] di `app.dart` supaya
/// integration test bisa memakai container sendiri tanpa Firebase.
///
/// Minggu 14: telemetri nyata hanya dipasang di platform mobile. Di web
/// (dan di test) provider tetap [NoopTelemetry], jadi tidak ada layar yang
/// gagal hanya karena Firebase belum siap.
final container = ProviderContainer(
  overrides: [
    if (!kIsWeb) telemetryProvider.overrideWithValue(const FirebaseTelemetry()),
  ],
);

final _appRouter = createRouter(container);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Firebase hanya di platform mobile: web tidak punya konfigurasi
  // FirebaseOptions (aplikasi ini Android-only sejak Minggu 6), dan FCM
  // web butuh setup tambahan (service worker + VAPID). Di web, aplikasi
  // tetap jalan dengan login mock + fitur pengumuman.
  if (!kIsWeb) {
    // Wajib sebelum runApp: inisialisasi Firebase
    await Firebase.initializeApp();

    // Minggu 14: seluruh error framework (termasuk `throw` di callback
    // tombol) dan error async yang tidak tertangkap dilempar ke Crashlytics.
    // Dipasang SETELAH initializeApp: memanggil Crashlytics sebelum
    // Firebase siap akan gagal senyap.
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };

    // Praktikum 3: handler background (top-level, isolate terpisah).
    registerBackgroundHandler();
  }

  // Perbaikan layar putih (ditemukan saat uji manual Minggu 9): runApp
  // tidak boleh ditahan oleh init FCM. `getToken()` bisa lama/menggantung
  // di emulator, sementara frame pertama harus tampil sesegera mungkin.
  runApp(CampusNotifyApp(container: container, router: _appRouter));

  if (!kIsWeb) {
    // Praktikum 2: permission + notifikasi lokal + token lifecycle —
    // dijalankan SETELAH frame pertama, tanpa menahan UI.
    await initLocalNotifications();
    await requestNotificationPermission();

    // Dio dari apiClientProvider (interceptor 401 + token access otomatis).
    final dio = container.read(apiClientProvider);

    await initFcmToken(
      onToken: (token) async {
        // Minggu 15 (SEC-003): token FCM adalah kredensial — nilainya dipotong
        // lewat `maskSecret` DAN ditulis lewat `AppLog`, yang tidak menulis
        // apa pun pada build release. Sebelumnya baris ini memakai `print`,
        // yang tetap mencetak di APK rilis.
        AppLog.debug('Mendaftarkan device, token FCM: ${maskSecret(token)}');
        try {
          // Kirim token ke backend (endpoint POST /devices).
          final res = await dio.post(
            '/devices',
            data: {'fcm_token': token, 'platform': 'android'},
          );
          AppLog.debug(
            'FCM token terkirim ke backend (POST /devices): '
            'status ${res.statusCode}',
          );
        } on DioException catch (e) {
          // Backend memang belum ada (example-campus-api.test) -> error ini
          // DIHARAPKAN dan justru jadi bukti percobaan pengiriman.
          AppLog.warn(
            'Gagal kirim token ke backend',
            error: mapDioException(e).message,
          );
        } catch (e) {
          AppLog.warn('Gagal kirim token ke backend', error: e);
        }
      },
    );

    // Praktikum 3: state foreground + background (diklik) -> deep link.
    listenForeground(_appRouter.go);
    setDeepLinkNavigator(_appRouter.go);
    // State terminated: tangani pesan yang membuka app dari notifikasi.
    // Dipanggil setelah router siap (runApp di atas).
    await handleTerminated(_appRouter.go);
  }
}
