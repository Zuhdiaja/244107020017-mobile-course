import 'package:dio/dio.dart';

import '../../../../core/config.dart';
import '../../domain/repositories/auth_repository.dart';
import 'token_store.dart';

Dio buildApiClient(TokenStore store, AuthRepository auth) {
  final dio = Dio(
    BaseOptions(
      // Minggu 15 (SEC-005): alamat server datang dari konfigurasi build,
      // bukan dari kode. Default-nya HTTPS sehingga build tanpa
      // `--dart-define` pun tidak pernah mengirim token lewat HTTP biasa.
      baseUrl: apiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final access = await store.readAccess();
        if (access != null) {
          options.headers['Authorization'] = 'Bearer $access';
        }
        handler.next(options);
      },
      onError: (e, handler) async {
        if (e.response?.statusCode == 401) {
          final refresh = await store.readRefresh();
          if (refresh == null) return handler.next(e);
          try {
            final renewed = await auth.refresh(refresh);
            if (renewed.access == null) {
              throw Exception(renewed.failure?.message);
            }
            await store.save(access: renewed.access!, refresh: refresh);
            final retry = await dio.fetch(
              e.requestOptions
                ..headers['Authorization'] = 'Bearer ${renewed.access}',
            );
            return handler.resolve(retry);
          } catch (_) {
            await store.clear(); // refresh ikut mati -> paksa login ulang
          }
        }
        handler.next(e);
      },
    ),
  );
  return dio;
}
