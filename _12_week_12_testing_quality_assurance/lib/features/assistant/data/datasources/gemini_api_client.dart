import 'package:dio/dio.dart';

import '../models/gemini_response_model.dart';

/// Kontrak sumber data Gemini API.
///
/// Dibuat abstrak supaya repository bisa diuji dengan fake tanpa jaringan
/// (pola seam yang sama dengan [AssistantRepository]).
abstract class GeminiApiClient {
  Future<String> generateText({
    required String apiKey,
    required String model,
    required String system,
    required String question,
    required String context,
  });
}

/// Implementasi `GeminiApiClient` memakai Dio.
///
/// Endpoint: `POST {base}/models/{model}:generateContent`
/// (Google Generative Language API). API key dikirim lewat header
/// `x-goog-api-key` — nilainya datang dari `ApiKeyStore`, tidak pernah
/// di-hardcode.
///
/// **Minggu 15 (SEC-001):** sebelumnya kunci dikirim sebagai query param
/// `?key=...`. Query string adalah bagian dari URL, dan URL adalah hal yang
/// paling mudah bocor: ia ikut tercetak pada `DioException.toString()`,
/// tersimpan di cache/proxy perantara, dan tampil di log apa pun yang
/// mencatat alamat permintaan. Header tidak ikut pada semua jalur itu.
/// Google mendukung kedua bentuk, jadi perpindahan ini tidak mengubah
/// perilaku API — hanya mengurangi permukaan kebocoran.
///
/// Timeout sengaja diset (mitigasi risiko "API error/down" di codelab):
/// permintaan yang menggantung lebih baik gagal cepat lalu menampilkan
/// pesan ramah + tombol coba lagi daripada membiarkan UI menggantung.
class GeminiApiClientDio implements GeminiApiClient {
  GeminiApiClientDio({Dio? dio, String baseUrl = defaultBaseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );

  static const defaultBaseUrl =
      'https://generativelanguage.googleapis.com/v1beta';

  /// Model default: flash-lite generasi terbaru — kuota gratisnya paling
  /// longgar dan latensinya kecil untuk chat singkat. Jawaban pendek
  /// (maks ~200 token) sesuai system prompt "maksimal 2 kalimat" sekaligus
  /// mitigasi biaya. Bisa diganti dari halaman Pengaturan AI.
  static const defaultModel = 'gemini-3.5-flash-lite';

  final Dio _dio;

  @override
  Future<String> generateText({
    required String apiKey,
    required String model,
    required String system,
    required String question,
    required String context,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/models/$model:generateContent',
      options: Options(headers: {'x-goog-api-key': apiKey}),
      data: {
        // System prompt terpisah dari isi percakapan (API Gemini mendukung).
        'systemInstruction': {
          'parts': [
            {'text': system},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              // Konteks + pertanyaan dalam satu bagian: konteks berupa
              // judul pengumuman (data non-sensitif) milik aplikasi sendiri.
              {'text': '$context\n\nPertanyaan: $question'},
            ],
          },
        ],
        // Jawaban pendek = hemat token = mitigasi biaya (tabel risiko).
        'generationConfig': {'temperature': 0.4, 'maxOutputTokens': 200},
      },
    );

    final body = response.data;
    if (body == null) {
      throw StateError('Respons Gemini kosong.');
    }
    final parsed = GeminiResponseModel.fromJson(body);
    if (parsed.blockReason != null) {
      throw StateError(
        'Permintaan diblokir safety filter: ${parsed.blockReason}',
      );
    }
    if (parsed.text.isEmpty) {
      throw StateError('Respons Gemini tidak berisi teks.');
    }
    return parsed.text;
  }
}
