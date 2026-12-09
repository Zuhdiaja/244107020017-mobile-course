import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:week12_testing_quality_assurance/core/app_log.dart';
import 'package:week12_testing_quality_assurance/core/config.dart';
import 'package:week12_testing_quality_assurance/features/assistant/data/datasources/gemini_api_client.dart';
import 'package:week12_testing_quality_assurance/features/auth/data/datasources/token_store.dart';

/// Secure storage palsu: mencatat kunci yang dihapus dan menghitung berapa
/// kali `deleteAll()` dipanggil.
///
/// Dipakai untuk membuktikan SEC-004 tanpa menyentuh plugin platform: kalau
/// `TokenStore.clear()` kembali memakai `deleteAll()`, penghitung di sini
/// naik dan test gagal.
class _FakeSecureStorage extends FlutterSecureStorage {
  _FakeSecureStorage([Map<String, String>? initial]) : data = {...?initial};

  final Map<String, String> data;
  final List<String> deletedKeys = [];
  int deleteAllCalls = 0;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deletedKeys.add(key);
    data.remove(key);
  }

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteAllCalls++;
    data.clear();
  }
}

/// Adapter Dio yang merekam `RequestOptions` lalu membalas tanpa jaringan.
class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter({this.statusCode = 200, this.body = _okBody});

  static const _okBody =
      '{"candidates":[{"content":{"parts":[{"text":"Halo dari Gemini."}]}}]}';

  final int statusCode;
  final String body;
  RequestOptions? captured;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    captured = options;
    return ResponseBody.fromString(
      body,
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  /// Isi XML tanpa komentar: komentar dokumentasi boleh menyebut nama atribut
  /// yang justru dilarang, sehingga pemeriksaan harus melihat elemen nyata.
  String withoutComments(String xml) =>
      xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
  // -------------------------------------------------------------------------
  // SEC-001 — API key Gemini tidak lagi berada di URL.
  // -------------------------------------------------------------------------
  group('GeminiApiClientDio — kunci API di header, bukan URL', () {
    test('kunci dikirim lewat header x-goog-api-key', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio(BaseOptions(baseUrl: GeminiApiClientDio.defaultBaseUrl))
        ..httpClientAdapter = adapter;

      final reply = await GeminiApiClientDio(dio: dio).generateText(
        apiKey: 'AIza-rahasia-uji-123456',
        model: 'gemini-3.5-flash-lite',
        system: 'sistem',
        question: 'Kapan UAS?',
        context: 'konteks',
      );

      expect(reply, 'Halo dari Gemini.');
      expect(
        adapter.captured!.headers['x-goog-api-key'],
        'AIza-rahasia-uji-123456',
      );
    });

    test('URL permintaan tidak memuat kunci atau parameter key', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio(BaseOptions(baseUrl: GeminiApiClientDio.defaultBaseUrl))
        ..httpClientAdapter = adapter;

      await GeminiApiClientDio(dio: dio).generateText(
        apiKey: 'AIza-rahasia-uji-123456',
        model: 'gemini-3.5-flash-lite',
        system: 'sistem',
        question: 'q',
        context: 'c',
      );

      final uri = adapter.captured!.uri.toString();
      expect(uri, isNot(contains('AIza')));
      expect(uri, isNot(contains('key=')));
      expect(adapter.captured!.queryParameters, isEmpty);
    });

    test('exception Dio tidak membawa kunci pada URI-nya', () async {
      final adapter = _CapturingAdapter(
        statusCode: 400,
        body: '{"error":{"message":"API key not valid"}}',
      );
      final dio = Dio(BaseOptions(baseUrl: GeminiApiClientDio.defaultBaseUrl))
        ..httpClientAdapter = adapter;

      await expectLater(
        GeminiApiClientDio(dio: dio).generateText(
          apiKey: 'AIza-rahasia-uji-123456',
          model: 'gemini-3.5-flash-lite',
          system: 'sistem',
          question: 'q',
          context: 'c',
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.requestOptions.uri.toString(),
            'uri permintaan',
            isNot(contains('AIza')),
          ),
        ),
      );
    });
  });

  // -------------------------------------------------------------------------
  // SEC-003 — log bergerbang dan disaring.
  // -------------------------------------------------------------------------
  group('AppLog — tidak menulis di build rilis', () {
    late List<String> lines;

    setUp(() {
      lines = [];
      AppLog.sink = lines.add;
    });

    tearDown(() {
      AppLog.resetSink();
      AppLog.enabled = true;
    });

    test('saat enabled=false tidak ada satu baris pun ditulis', () {
      AppLog.enabled = false;

      AppLog.debug('payload={"route":"/pengumuman/3"}');
      AppLog.warn('gagal', error: Exception('token=abc'));
      AppLog.error('fatal', error: Exception('x'), stack: StackTrace.current);

      expect(lines, isEmpty);
    });

    test('saat enabled=true pesan ditulis dengan level', () {
      AppLog.enabled = true;

      AppLog.debug('halo');

      expect(lines, ['campus_notify [debug] halo']);
    });

    test('nilai sensitif disamarkan sebelum ditulis', () {
      AppLog.enabled = true;

      AppLog.debug(
        'Authorization: Bearer abc.def.ghi '
        'url=https://api.test/x?key=AIzaSyBocor123456789&page=2',
      );

      final line = lines.single;
      expect(line, isNot(contains('abc.def.ghi')));
      expect(line, isNot(contains('AIzaSyBocor123456789')));
      expect(line, contains('Bearer <redacted>'));
      expect(line, contains('page=2'));
    });

    test('pesan error ikut disaring', () {
      AppLog.enabled = true;

      AppLog.warn('gagal', error: Exception('refresh_token=rahasia-panjang'));

      expect(lines.join(' '), isNot(contains('rahasia-panjang')));
      expect(lines.join(' '), contains('<redacted>'));
    });
  });

  group('redactSecrets — fungsi murni', () {
    test('menyamarkan Bearer token', () {
      expect(
        redactSecrets('header Bearer eyJhbGciOiJIUzI1NiJ9.abc'),
        'header Bearer <redacted>',
      );
    });

    test('menyamarkan pasangan nama kunci sensitif', () {
      expect(
        redactSecrets('?access_token=abc&page=1'),
        '?access_token=<redacted>&page=1',
      );
      expect(redactSecrets('api_key=xyz'), 'api_key=<redacted>');
      expect(redactSecrets('password=hunter2'), 'password=<redacted>');
    });

    test('menyamarkan kunci API Google tanpa nama parameter', () {
      expect(redactSecrets('AIzaSyA1b2C3d4E5f6G7h8I9j0'), '<redacted-api-key>');
    });

    test('teks tanpa rahasia tidak berubah', () {
      const aman = 'Membuka /pengumuman/3 status=200';
      expect(redactSecrets(aman), aman);
    });
  });

  // -------------------------------------------------------------------------
  // SEC-005 — alamat API dari konfigurasi build.
  // -------------------------------------------------------------------------
  group('config — alamat API', () {
    test('nilai kosong jatuh ke default', () {
      expect(resolveApiBaseUrl(''), kDefaultApiBaseUrl);
      expect(resolveApiBaseUrl('   '), kDefaultApiBaseUrl);
    });

    test('spasi dibuang dan garis miring akhir dihilangkan', () {
      expect(
        resolveApiBaseUrl(' https://staging.example.ac.id/// '),
        'https://staging.example.ac.id',
      );
    });

    test('default memakai HTTPS', () {
      expect(isSecureBaseUrl(kDefaultApiBaseUrl), isTrue);
      expect(isSecureBaseUrl('http://example.ac.id'), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // SEC-004 — logout tidak menghapus data fitur lain.
  // -------------------------------------------------------------------------
  group('TokenStore.clear — hanya menghapus sesi', () {
    test('menghapus dua kunci token dan menyisakan kunci AI', () async {
      final storage = _FakeSecureStorage({
        'access_token': 'access-lama',
        'refresh_token': 'refresh-lama',
        'ai_api_key': 'AIza-milik-pengguna',
        'ai_model': 'gemini-3.5-flash-lite',
      });
      final store = TokenStore(storage: storage);

      await store.clear();

      expect(await store.readAccess(), isNull);
      expect(await store.readRefresh(), isNull);
      expect(storage.data['ai_api_key'], 'AIza-milik-pengguna');
      expect(storage.data['ai_model'], 'gemini-3.5-flash-lite');
    });

    test('tidak memanggil deleteAll()', () async {
      final storage = _FakeSecureStorage({
        'access_token': 'a',
        'ai_api_key': 'k',
      });

      await TokenStore(storage: storage).clear();

      expect(storage.deleteAllCalls, 0);
      expect(storage.deletedKeys, containsAll(TokenStore.ownedKeys));
    });

    test('clear() pada storage kosong tidak melempar', () async {
      final storage = _FakeSecureStorage();

      await expectLater(TokenStore(storage: storage).clear(), completes);
    });
  });

  // -------------------------------------------------------------------------
  // SEC-002 — konfigurasi Android yang diperiksa langsung dari berkas.
  // -------------------------------------------------------------------------
  group('konfigurasi Android — hardening manifest', () {
    final manifest = withoutComments(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
    );

    test('backup dimatikan', () {
      expect(manifest, contains('android:allowBackup="false"'));
    });

    test('cleartext traffic ditolak', () {
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
    });

    test('network security config dipasang', () {
      expect(
        manifest,
        contains(
          'android:networkSecurityConfig="@xml/network_security_config"',
        ),
      );
    });

    test('label aplikasi bukan nama project Minggu 6', () {
      expect(manifest, contains('android:label="Campus Notify"'));
      expect(manifest, isNot(contains('_06_week_6')));
    });

    test('tidak ada debuggable eksplisit di manifest', () {
      expect(manifest, isNot(contains('android:debuggable')));
    });

    test(
      'network security config menolak cleartext dan hanya percaya CA sistem',
      () {
        final config = withoutComments(
          File('android/app/src/main/res/xml/network_security_config.xml')
              .readAsStringSync(),
        );

        expect(config, contains('cleartextTrafficPermitted="false"'));
        expect(config, contains('<certificates src="system" />'));
        // CA yang dipasang pengguna / alat intersepsi tidak boleh dipercaya.
        expect(config, isNot(contains('debug-overrides')));
        expect(config, isNot(contains('src="user"')));
      },
    );
  });

  // -------------------------------------------------------------------------
  // Regresi: print/debugPrint tidak boleh kembali ke kode aplikasi.
  //
  // Satu pengecualian disengaja: `lib/core/app_log.dart` memakai `debugPrint`
  // sebagai penerima bawaan. Itu satu-satunya jalan keluar log, dan seluruh
  // pemanggilannya melewati gerbang `AppLog.enabled`. Kalau pengecualian ini
  // dihapus, `AppLog` tidak punya cara menulis apa pun ke logcat.
  // -------------------------------------------------------------------------
  test('lib/ tidak memakai print/debugPrint di luar app_log.dart', () {
    const allowed = {'lib/core/app_log.dart'};
    final offenders = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

    final callPattern = RegExp(r'^\s*(print|debugPrint)\s*\(');
    for (final file in files) {
      final normalized = file.path.replaceAll('\\', '/');
      if (allowed.contains(normalized)) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (callPattern.hasMatch(lines[i])) {
          offenders.add('$normalized:${i + 1} ${lines[i].trim()}');
        }
      }
    }

    expect(offenders, isEmpty, reason: 'Pakai AppLog, bukan print/debugPrint.');
  });
}
