import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:week12_testing_quality_assurance/core/failures.dart';
import 'package:week12_testing_quality_assurance/core/telemetry.dart';
import 'package:week12_testing_quality_assurance/features/assistant/domain/repositories/assistant_repository.dart';
import 'package:week12_testing_quality_assurance/features/assistant/presentation/providers/assistant_providers.dart';

/// Telemetri palsu: merekam apa yang akan dikirim ke Firebase.
///
/// Dipakai untuk membuktikan bahwa yang keluar dari aplikasi hanya nama
/// event + parameter yang diizinkan — bukan teks pertanyaan.
class _RecordingTelemetry implements Telemetry {
  final events = <({String name, Map<String, Object> parameters})>[];
  final nonFatal = <String>[];

  @override
  Future<void> logEvent(String name, {Map<String, Object>? parameters}) async {
    events.add((name: name, parameters: parameters ?? const {}));
  }

  @override
  Future<void> recordNonFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {
    nonFatal.add(reason ?? error.toString());
  }
}

class _FakeRepository implements AssistantRepository {
  _FakeRepository({this.failure});

  final Failure? failure;

  @override
  Future<({String reply, Failure? failure})> ask({
    required String system,
    required String question,
    required String context,
  }) async {
    return failure != null
        ? (reply: '', failure: failure)
        : (reply: 'Jawaban uji.', failure: null);
  }
}

ProviderContainer _containerWith(Telemetry telemetry, {Failure? failure}) {
  return ProviderContainer(
    overrides: [
      telemetryProvider.overrideWithValue(telemetry),
      assistantRepositoryProvider.overrideWithValue(
        _FakeRepository(failure: failure),
      ),
    ],
  );
}

void main() {
  group('sanitizeParameters', () {
    test('membuang parameter yang tidak terdaftar', () {
      final result = sanitizeParameters(AppEvents.assistantQuestionSent, {
        'screen_name': 'assistant',
        'result': 'ok',
        // Tiga baris di bawah ini adalah data yang TIDAK boleh terkirim.
        'question': 'Apa jadwal UAS semester 5?',
        'email': 'budi@example.com',
        'access_token': 'mock-access-for-budi@example.com',
      });

      expect(result, {'screen_name': 'assistant', 'result': 'ok'});
    });

    test('event yang tidak dikenal tidak membawa parameter apa pun', () {
      expect(
        sanitizeParameters('event_liar', {'screen_name': 'home'}),
        isEmpty,
      );
    });

    test('membuang nilai yang bukan String/int/double', () {
      final result = sanitizeParameters(AppEvents.betaFeedbackSent, {
        'screen_name': 'home',
        'rating': true, // bool tidak diterima Analytics
      });

      expect(result, {'screen_name': 'home'});
    });

    test('parameter kosong tetap menghasilkan map kosong', () {
      expect(sanitizeParameters(AppEvents.betaFeedbackSent, null), isEmpty);
      expect(sanitizeParameters(AppEvents.betaFeedbackSent, const {}), isEmpty);
    });
  });

  group('AssistantChatNotifier -> telemetri', () {
    test('pertanyaan berhasil mencatat event tanpa teks pertanyaan', () async {
      final telemetry = _RecordingTelemetry();
      final container = _containerWith(telemetry);
      addTearDown(container.dispose);

      await container
          .read(assistantChatProvider.notifier)
          .send('Apa jadwal UAS semester 5?');
      await pumpEventQueue();

      expect(telemetry.events, hasLength(1));
      final event = telemetry.events.single;
      expect(event.name, AppEvents.assistantQuestionSent);
      expect(event.parameters, {'screen_name': 'assistant', 'result': 'ok'});
      // Bukti tidak ada kebocoran: nilai apa pun tidak memuat pertanyaan.
      expect(event.parameters.values.join(' '), isNot(contains('UAS')));
    });

    test('kegagalan tetap tercatat dengan result=failure', () async {
      final telemetry = _RecordingTelemetry();
      final container = _containerWith(
        telemetry,
        failure: const NetworkFailure('Jaringan mati'),
      );
      addTearDown(container.dispose);

      await container
          .read(assistantChatProvider.notifier)
          .send('Pertanyaan rahasia saya');
      await pumpEventQueue();

      expect(telemetry.events.single.parameters['result'], 'failure');
      expect(
        telemetry.events.single.parameters.values.join(' '),
        isNot(contains('rahasia')),
      );
    });

    test('pertanyaan kosong tidak mengirim event apa pun', () async {
      final telemetry = _RecordingTelemetry();
      final container = _containerWith(telemetry);
      addTearDown(container.dispose);

      await container.read(assistantChatProvider.notifier).send('   ');
      await pumpEventQueue();

      expect(telemetry.events, isEmpty);
    });
  });

  group('NoopTelemetry', () {
    test('tidak melakukan apa pun dan tidak melempar', () async {
      const telemetry = NoopTelemetry();

      await telemetry.logEvent('event_apa_saja', parameters: {'a': 'b'});
      await telemetry.recordNonFatal(Exception('uji'), StackTrace.empty);
    });
  });

  test('default provider memakai NoopTelemetry', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(telemetryProvider), isA<NoopTelemetry>());
  });
}
