import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/diarization/speaker_embedding_service.dart';
import 'package:aiui/presentation/diarization/speaker_recognition_screen.dart';
import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../server/fake_server_http.dart';
import '../sound_device_fakes.dart';

const String _emptyStored = '''
{ schema_version: 1, diarization: { enabled: true, voices: [] } }
''';

Future<AiuiRuntime> _bootstrap({String? stored}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  // Avoid loading the bundled graph asset through rootBundle between tests.
  voiceGraphJson5: 'not a graph',
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(initialText: stored ?? _emptyStored),
  ),
);

void _dispose(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pump(
  WidgetTester tester,
  AiuiRuntime runtime, {
  AiuiServerClient? serverClient,
  String Function()? idGenerator,
  PlatformAudioBackend? audioBackend,
  Future<SpeakerEmbeddingService> Function()? embeddingServiceLoader,
}) async {
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SpeakerRecognitionScreen(
        appConfig: runtime.appConfig,
        serverClient: serverClient,
        audioBackend: audioBackend,
        embeddingServiceLoader: embeddingServiceLoader,
        idGenerator: idGenerator,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

AiuiServerClient _fakeServerClient(FakeHttpClient http) => AiuiServerClient(
  origin: Uri.parse('https://server.test'),
  apiToken: 'test-token',
  httpClient: http,
);

String _storedVoice({
  required String storage,
  List<String> embeddings = const <String>[],
}) => jsonEncode(<String, Object?>{
  'schema_version': 1,
  'server': <String, Object?>{'endpoint': ''},
  'diarization': <String, Object?>{
    'enabled': true,
    'voices': <Object?>[
      <String, Object?>{
        'speaker_id': 'voice-1',
        'name': 'Alice',
        'storage': storage,
        'embeddings': <Object?>[...embeddings],
      },
    ],
  },
});

final class _FakeEmbeddingService extends SpeakerEmbeddingService {
  _FakeEmbeddingService(this.embedding, {this.onExtract});

  final Float32List embedding;
  final void Function(Float32List pcm)? onExtract;
  int extractCalls = 0;

  @override
  Future<void> initialize() async {}

  @override
  Float32List extract(Float32List pcm16le16khz) {
    extractCalls++;
    onExtract?.call(pcm16le16khz);
    return embedding;
  }

  @override
  void dispose() {}
}

void main() {
  testWidgets('creates, renames and deletes a voice through AppConfig', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _dispose(tester, runtime);
    await _pump(tester, runtime, idGenerator: () => 'voice-1');

    expect(find.byKey(const Key('speaker-voice-voice-1')), findsNothing);
    await tester.tap(find.byKey(const Key('speaker-add-voice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-name-dialog')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('speaker-name-input')),
      'Alice',
    );
    await tester.tap(find.byKey(const Key('speaker-name-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('speaker-voice-voice-1')), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Server and local'), findsOneWidget);
    expect(find.text('No samples'), findsOneWidget);
    var voices = runtime.appConfig.values.diarizationVoices;
    expect(voices, hasLength(1));
    expect(voices.single.speakerId, 'voice-1');
    expect(voices.single.name, 'Alice');
    expect(voices.single.storage, 'both');
    expect(voices.single.embeddings, isEmpty);

    await tester.tap(find.byKey(const Key('speaker-rename-voice-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-name-dialog')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('speaker-name-input')),
      'Alicia',
    );
    await tester.tap(find.byKey(const Key('speaker-name-save')));
    await tester.pumpAndSettle();

    expect(find.text('Alicia'), findsOneWidget);
    expect(find.text('Alice'), findsNothing);
    voices = runtime.appConfig.values.diarizationVoices;
    expect(voices.single.name, 'Alicia');

    await tester.tap(find.byKey(const Key('speaker-delete-voice-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-voice-voice-1')), findsNothing);
    expect(runtime.appConfig.values.diarizationVoices, isEmpty);
  });

  testWidgets('voices with fewer than 3 samples are marked inactive', (
    tester,
  ) async {
    for (final count in <int>[0, 1, 2, 3]) {
      final embeddings = List<String>.generate(
        count,
        (index) => SpeakerVoice.encodeEmbedding(
          Float32List.fromList(<double>[1.0, index.toDouble()]),
        ),
      );
      final runtime = await _bootstrap(
        stored: _storedVoice(storage: 'local', embeddings: embeddings),
      );
      _dispose(tester, runtime);
      await _pump(tester, runtime);
      final note = find.byKey(const Key('speaker-min-samples-voice-1'));
      if (count < 3) {
        expect(note, findsOneWidget, reason: 'sampleCount=$count');
        expect(
          find.text('3 or more samples are needed for recognition.'),
          findsOneWidget,
          reason: 'sampleCount=$count',
        );
      } else {
        expect(note, findsNothing, reason: 'sampleCount=$count');
        expect(
          find.text('3 or more samples are needed for recognition.'),
          findsNothing,
          reason: 'sampleCount=$count',
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('storage changes and deletes manage the server asset copy', (
    tester,
  ) async {
    final embedding = SpeakerVoice.encodeEmbedding(
      Float32List.fromList(<double>[0.5, -0.25]),
    );
    final stored = jsonEncode(<String, Object?>{
      'schema_version': 1,
      'diarization': <String, Object?>{
        'enabled': true,
        'voices': <Object?>[
          <String, Object?>{
            'speaker_id': 'voice-1',
            'name': 'Alice',
            'storage': 'both',
            'embeddings': <Object?>[embedding],
          },
        ],
      },
    });
    final runtime = await _bootstrap(stored: stored);
    _dispose(tester, runtime);
    final http = FakeHttpClient(
      (request) => jsonResponse(<String, Object?>{'ok': true}),
    );
    await _pump(tester, runtime, serverClient: _fakeServerClient(http));

    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('1 sample'), findsOneWidget);

    await tester.tap(find.byKey(const Key('speaker-storage-menu-voice-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('speaker-storage-option-local')));
    await tester.pumpAndSettle();

    var voices = runtime.appConfig.values.diarizationVoices;
    expect(voices.single.storage, 'local');
    expect(voices.single.sampleCount, 1);
    expect(
      http.requests.where(
        (request) =>
            request.method == 'DELETE' &&
            request.url.path == '/api/v1/assets/speakers.voice-1',
      ),
      hasLength(1),
    );

    await tester.tap(find.byKey(const Key('speaker-erase-voice-1')));
    await tester.pumpAndSettle();
    voices = runtime.appConfig.values.diarizationVoices;
    expect(voices.single.embeddings, isEmpty);
    expect(find.text('No samples'), findsOneWidget);
    // Local-only after the storage switch: erasing does not call the server.
    expect(
      http.requests.where((request) => request.method == 'DELETE'),
      hasLength(1),
    );

    await tester.tap(find.byKey(const Key('speaker-storage-menu-voice-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('speaker-storage-option-server')));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.diarizationVoices.single.storage, 'server');

    await tester.tap(find.byKey(const Key('speaker-delete-voice-1')));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.diarizationVoices, isEmpty);
    expect(
      http.requests.where(
        (request) =>
            request.method == 'DELETE' &&
            request.url.path == '/api/v1/assets/speakers.voice-1',
      ),
      hasLength(2),
    );
  });

  testWidgets('erase and delete remove storage-reference assets', (
    tester,
  ) async {
    final stored = jsonEncode(<String, Object?>{
      'schema_version': 1,
      'diarization': <String, Object?>{
        'enabled': true,
        'voices': <Object?>[
          <String, Object?>{
            'speaker_id': 'voice-ref',
            'name': 'Ref Voice',
            'storage': 'both',
            'embeddings': <Object?>['storage:speakers.voice-ref'],
          },
          <String, Object?>{
            'speaker_id': 'voice-local-ref',
            'name': 'Local Ref',
            'storage': 'local',
            'embeddings': <Object?>['storage:speakers.voice-local-ref'],
          },
        ],
      },
    });
    final runtime = await _bootstrap(stored: stored);
    _dispose(tester, runtime);
    final http = FakeHttpClient(
      (request) => jsonResponse(<String, Object?>{'ok': true}),
    );
    await _pump(tester, runtime, serverClient: _fakeServerClient(http));

    expect(find.text('Ref Voice'), findsOneWidget);
    expect(find.text('Local Ref'), findsOneWidget);

    await tester.tap(find.byKey(const Key('speaker-erase-voice-ref')));
    await tester.pumpAndSettle();
    var voices = runtime.appConfig.values.diarizationVoices;
    expect(voices.first.embeddings, isEmpty);
    expect(
      http.requests.where(
        (request) =>
            request.method == 'DELETE' &&
            request.url.path == '/api/v1/assets/speakers.voice-ref',
      ),
      hasLength(1),
    );

    await tester.tap(find.byKey(const Key('speaker-delete-voice-local-ref')));
    await tester.pumpAndSettle();
    voices = runtime.appConfig.values.diarizationVoices;
    expect(voices.map((voice) => voice.speakerId), <String>['voice-ref']);
    expect(
      http.requests.where(
        (request) =>
            request.method == 'DELETE' &&
            request.url.path == '/api/v1/assets/speakers.voice-local-ref',
      ),
      hasLength(1),
    );
  });

  testWidgets('defaults a new voice to local without a server', (tester) async {
    final runtime = await _bootstrap(
      stored: '''
{ schema_version: 1,
  server: { endpoint: "" },
  diarization: { enabled: true, voices: [] } }
''',
    );
    _dispose(tester, runtime);
    await _pump(tester, runtime, idGenerator: () => 'voice-local');

    await tester.tap(find.byKey(const Key('speaker-add-voice')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('speaker-name-input')),
      'Local voice',
    );
    await tester.tap(find.byKey(const Key('speaker-name-save')));
    await tester.pumpAndSettle();

    final voices = runtime.appConfig.values.diarizationVoices;
    expect(voices, hasLength(1));
    expect(voices.single.storage, 'local');
    expect(find.text('Local'), findsOneWidget);
  });

  testWidgets(
    'add sample resamples, appends a base64 embedding offline and updates count',
    (tester) async {
      final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
      _dispose(tester, runtime);
      final backend = FakePlatformAudioBackend(
        captureFormat: PcmFormat(sampleRate: 48000),
      );
      final expected = Float32List.fromList(
        List<double>.generate(192, (index) => (index - 96) / 256),
      );
      Float32List? extractedFrom;
      final service = _FakeEmbeddingService(
        expected,
        onExtract: (pcm) => extractedFrom = pcm,
      );
      await _pump(
        tester,
        runtime,
        audioBackend: backend,
        embeddingServiceLoader: () async => service,
      );

      await tester.tap(find.byKey(const Key('speaker-add-sample-voice-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('speaker-sample-dialog')), findsOneWidget);
      expect(find.byKey(const Key('speaker-sample-waveform')), findsOneWidget);
      expect(backend.startCaptureCalls, 1);
      expect(backend.request?.format.sampleRate, 16000);
      expect(backend.request?.format.channels, 1);

      // 3 s at 48 kHz: the dialog accumulates the frames and resamples on stop.
      backend.capture(pcm16Tone(sampleCount: 144000, amplitude: 0.5));
      await tester.pump();
      expect(find.text('3 / 30 s'), findsOneWidget);

      await tester.tap(find.byKey(const Key('speaker-sample-stop')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('speaker-sample-dialog')), findsNothing);
      expect(backend.stopCaptureCalls, 1);
      expect(service.extractCalls, 1);
      expect(extractedFrom, isNotNull);
      expect(extractedFrom!.length, inInclusiveRange(47990, 48010));

      final voices = runtime.appConfig.values.diarizationVoices;
      expect(voices.single.embeddings, hasLength(1));
      expect(
        SpeakerVoice.isStorageReference(voices.single.embeddings.single),
        isFalse,
      );
      final decoded = SpeakerVoice.decodeEmbedding(
        voices.single.embeddings.single,
      );
      expect(decoded, orderedEquals(expected));
      expect(find.text('1 sample'), findsOneWidget);
    },
  );

  testWidgets('a too-short sample is rejected with a message', (tester) async {
    final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
    _dispose(tester, runtime);
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(Float32List(192));
    await _pump(
      tester,
      runtime,
      audioBackend: backend,
      embeddingServiceLoader: () async => service,
    );

    await tester.tap(find.byKey(const Key('speaker-add-sample-voice-1')));
    await tester.pumpAndSettle();
    // 1 s is below the default 2.5 s minimum.
    backend.capture(pcm16Tone(sampleCount: 16000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-sample-stop')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('speaker-sample-dialog')), findsOneWidget);
    expect(find.byKey(const Key('speaker-sample-error')), findsOneWidget);
    expect(
      find.text('The sample is too short. Record at least 2.5 s.'),
      findsOneWidget,
    );
    expect(service.extractCalls, 0);
    expect(
      runtime.appConfig.values.diarizationVoices.single.embeddings,
      isEmpty,
    );

    await tester.tap(find.byKey(const Key('speaker-sample-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-error')), findsNothing);
    expect(backend.startCaptureCalls, 2);
  });

  testWidgets('server-copy voice shows the asset vector count', (tester) async {
    final runtime = await _bootstrap(
      stored: _storedVoice(
        storage: 'both',
        embeddings: <String>['storage:speakers.voice-1'],
      ),
    );
    _dispose(tester, runtime);
    final http = FakeHttpClient((request) {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/assets/speakers.voice-1') {
        return HttpTransportResponse(
          statusCode: 200,
          headers: const <String, String>{
            'content-type': 'application/octet-stream',
          },
          body: jsonEncode(<String, Object?>{
            'name': 'Alice',
            'storage': 'both',
            'embeddings': <Object?>[
              <Object?>[1.0, 0.0],
              <Object?>[0.0, 1.0],
              <Object?>[0.5, 0.5],
            ],
          }),
        );
      }
      return errorResponse('UNEXPECTED', 'unexpected request', status: 500);
    });
    await _pump(tester, runtime, serverClient: _fakeServerClient(http));

    expect(find.text('3 samples'), findsOneWidget);
    expect(runtime.appConfig.values.diarizationVoices.single.sampleCount, 0);
    expect(
      http.requests.where(
        (request) =>
            request.method == 'GET' &&
            request.url.path == '/api/v1/assets/speakers.voice-1',
      ),
      hasLength(1),
    );
  });

  testWidgets('server path uploads embeddings and stores a storage reference', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      stored: _storedVoice(
        storage: 'both',
        embeddings: <String>['storage:speakers.voice-1'],
      ),
    );
    _dispose(tester, runtime);
    final backend = FakePlatformAudioBackend();
    final expected = Float32List.fromList(
      List<double>.generate(192, (index) => (index - 96) / 256),
    );
    final service = _FakeEmbeddingService(expected);
    final http = FakeHttpClient((request) {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/assets/speakers.voice-1') {
        return HttpTransportResponse(
          statusCode: 200,
          headers: const <String, String>{
            'content-type': 'application/octet-stream',
          },
          body: jsonEncode(<String, Object?>{
            'name': 'Alice',
            'storage': 'both',
            'embeddings': <Object?>[
              <Object?>[1.0, 0.0],
            ],
          }),
        );
      }
      if (request.method == 'PUT' &&
          request.url.path == '/api/v1/assets/speakers.voice-1') {
        return jsonResponse(<String, Object?>{'ok': true});
      }
      return errorResponse('UNEXPECTED', 'unexpected request', status: 500);
    });
    await _pump(
      tester,
      runtime,
      serverClient: _fakeServerClient(http),
      audioBackend: backend,
      embeddingServiceLoader: () async => service,
    );
    expect(find.text('1 sample'), findsOneWidget);

    await tester.tap(find.byKey(const Key('speaker-add-sample-voice-1')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-sample-stop')));
    await tester.pumpAndSettle();

    expect(find.text('2 samples'), findsOneWidget);
    final voices = runtime.appConfig.values.diarizationVoices;
    expect(voices.single.embeddings, <String>['storage:speakers.voice-1']);
    // Two asset reads (initial sample count and the add-sample resolve); the
    // `/api/v1/assets` listing is a separate discovery request.
    expect(
      http.requests.where(
        (request) =>
            request.method == 'GET' &&
            request.url.path == '/api/v1/assets/speakers.voice-1',
      ),
      hasLength(2),
    );
    final puts = http.requests
        .where((request) => request.method == 'PUT')
        .toList();
    expect(puts, hasLength(1));
    final payload =
        jsonDecode(utf8.decode(puts.single.bodyBytes!)) as Map<String, Object?>;
    expect(payload['name'], 'Alice');
    expect(payload['storage'], 'both');
    final vectors = payload['embeddings']! as List<Object?>;
    expect(vectors, hasLength(2));
    final existing = vectors[0]! as List<Object?>;
    expect(existing, hasLength(2));
    expect((existing[0]! as num).toDouble(), 1.0);
    expect((existing[1]! as num).toDouble(), 0.0);
    final added = vectors[1]! as List<Object?>;
    expect(added, hasLength(192));
    for (var index = 0; index < 192; index++) {
      expect((added[index]! as num).toDouble(), closeTo(expected[index], 1e-6));
    }
  });

  testWidgets('test recognition resolves enrolled voices and shows the match', (
    tester,
  ) async {
    final vector = Float32List.fromList(
      List<double>.generate(192, (index) => index == 0 ? 1 : 0),
    );
    final stored = _storedVoice(
      storage: 'local',
      embeddings: <String>[SpeakerVoice.encodeEmbedding(vector)],
    );
    final runtime = await _bootstrap(stored: stored);
    _dispose(tester, runtime);
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(vector);
    await _pump(
      tester,
      runtime,
      audioBackend: backend,
      embeddingServiceLoader: () async => service,
    );

    await tester.tap(find.byKey(const Key('speaker-test-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-test-dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();

    expect(find.text('Recognized: Alice'), findsOneWidget);
    expect(find.text('Confidence: 100%'), findsOneWidget);
    expect(find.text('Duration: 3 s'), findsOneWidget);
  });

  testWidgets(
    'test recognition asks to enroll a voice when none have samples',
    (tester) async {
      final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
      _dispose(tester, runtime);
      final backend = FakePlatformAudioBackend();
      final service = _FakeEmbeddingService(Float32List(192));
      await _pump(
        tester,
        runtime,
        audioBackend: backend,
        embeddingServiceLoader: () async => service,
      );

      await tester.tap(find.byKey(const Key('speaker-test-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('speaker-test-dialog')), findsNothing);
      expect(find.text('Enroll a voice first'), findsOneWidget);
    },
  );

  testWidgets('discovers server speaker voices and adds storage references', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _dispose(tester, runtime);
    final http = FakeHttpClient((request) {
      if (request.method == 'GET' && request.url.path == '/api/v1/assets') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[
            <String, Object?>{
              'name': 'speakers.voice-remote',
              'size': 64,
              'updated': '2026-12-19T00:00:00Z',
            },
          ],
        });
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/assets/speakers.voice-remote') {
        return jsonResponse(<String, Object?>{
          'name': 'Remote Alice',
          'storage': 'both',
          'embeddings': <Object?>[
            <Object?>[1.0, 0.0],
          ],
        });
      }
      return errorResponse('UNEXPECTED', 'unexpected request', status: 500);
    });
    await _pump(tester, runtime, serverClient: _fakeServerClient(http));

    expect(find.text('Remote Alice'), findsOneWidget);
    final voices = runtime.appConfig.values.diarizationVoices;
    expect(voices, hasLength(1));
    expect(voices.single.speakerId, 'voice-remote');
    expect(voices.single.name, 'Remote Alice');
    expect(voices.single.storage, 'both');
    expect(voices.single.embeddings, <String>['storage:speakers.voice-remote']);
  });

  testWidgets(
    'server voice already present locally is not duplicated or overwritten',
    (tester) async {
      final stored = jsonEncode(<String, Object?>{
        'schema_version': 1,
        'server': <String, Object?>{'endpoint': ''},
        'diarization': <String, Object?>{
          'enabled': true,
          'voices': <Object?>[
            <String, Object?>{
              'speaker_id': 'voice-remote',
              'name': 'Local Alice',
              'storage': 'local',
              'embeddings': <Object?>[],
            },
          ],
        },
      });
      final runtime = await _bootstrap(stored: stored);
      _dispose(tester, runtime);
      final http = FakeHttpClient((request) {
        if (request.method == 'GET' && request.url.path == '/api/v1/assets') {
          return jsonResponse(<String, Object?>{
            'ok': true,
            'files': <Object?>[
              <String, Object?>{
                'name': 'speakers.voice-remote',
                'size': 64,
                'updated': '2026-12-19T00:00:00Z',
              },
            ],
          });
        }
        return errorResponse('UNEXPECTED', 'unexpected request', status: 500);
      });
      await _pump(tester, runtime, serverClient: _fakeServerClient(http));

      expect(find.text('Local Alice'), findsOneWidget);
      expect(find.text('Remote Alice'), findsNothing);
      final voices = runtime.appConfig.values.diarizationVoices;
      expect(voices, hasLength(1));
      expect(voices.single.speakerId, 'voice-remote');
      expect(voices.single.name, 'Local Alice');
      expect(voices.single.storage, 'local');
      expect(
        http.requests.where(
          (request) =>
              request.method == 'GET' &&
              request.url.path == '/api/v1/assets/speakers.voice-remote',
        ),
        isEmpty,
      );
    },
  );
  testWidgets('adding a server-copy voice uploads its metadata immediately', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _dispose(tester, runtime);
    Map<String, Object?>? uploaded;
    final http = FakeHttpClient((request) {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/api/v1/assets') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[],
        });
      }
      if (request.method == 'GET' &&
          path == '/api/v1/assets/speakers.voice-1') {
        return errorResponse('ASSET_NOT_FOUND', 'missing', status: 404);
      }
      if (request.method == 'PUT' &&
          path == '/api/v1/assets/speakers.voice-1') {
        uploaded =
            jsonDecode(utf8.decode(request.bodyBytes!)) as Map<String, Object?>;
        return jsonResponse(<String, Object?>{'ok': true});
      }
      return errorResponse(
        'UNEXPECTED',
        'unexpected ${request.method} $path',
        status: 500,
      );
    });
    await _pump(
      tester,
      runtime,
      serverClient: _fakeServerClient(http),
      idGenerator: () => 'voice-1',
    );

    await tester.tap(find.byKey(const Key('speaker-add-voice')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('speaker-name-input')),
      'Alice',
    );
    await tester.tap(find.byKey(const Key('speaker-name-save')));
    await tester.pumpAndSettle();

    expect(uploaded, isNotNull);
    expect(uploaded!['name'], 'Alice');
    expect(uploaded!['storage'], 'both');
    expect(uploaded!['embeddings'], isEmpty);
    expect(runtime.appConfig.values.diarizationVoices.single.storage, 'both');
  });

  testWidgets('renaming a server-copy voice updates the server JSON', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      stored: _storedVoice(
        storage: 'both',
        embeddings: <String>['storage:speakers.voice-1'],
      ),
    );
    _dispose(tester, runtime);
    Map<String, Object?>? uploaded;
    final http = FakeHttpClient((request) {
      final path = request.url.path;
      if (request.method == 'GET' &&
          path == '/api/v1/assets/speakers.voice-1') {
        return jsonResponse(<String, Object?>{
          'name': 'Alice',
          'storage': 'both',
          'embeddings': <Object?>[
            <Object?>[1.0, 0.0],
          ],
        });
      }
      if (request.method == 'PUT' &&
          path == '/api/v1/assets/speakers.voice-1') {
        uploaded =
            jsonDecode(utf8.decode(request.bodyBytes!)) as Map<String, Object?>;
        return jsonResponse(<String, Object?>{'ok': true});
      }
      if (request.method == 'GET' && path == '/api/v1/assets') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[],
        });
      }
      return errorResponse(
        'UNEXPECTED',
        'unexpected ${request.method} $path',
        status: 500,
      );
    });
    await _pump(tester, runtime, serverClient: _fakeServerClient(http));
    expect(find.text('1 sample'), findsOneWidget);

    await tester.tap(find.byKey(const Key('speaker-rename-voice-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('speaker-name-input')),
      'Alicia',
    );
    await tester.tap(find.byKey(const Key('speaker-name-save')));
    await tester.pumpAndSettle();

    expect(uploaded, isNotNull);
    expect(uploaded!['name'], 'Alicia');
    expect(uploaded!['storage'], 'both');
    expect(uploaded!['embeddings'], hasLength(1));
  });

  testWidgets('save configuration stores the settings file on the server', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _dispose(tester, runtime);
    Map<String, Object?>? putBody;
    final http = FakeHttpClient((request) {
      final path = request.url.path;
      if (path == '/api/v1/assets') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[],
        });
      }
      if (request.method == 'GET' && path == '/api/v1/files/app_settings') {
        return errorResponse('FILE_EMPTY', 'no file', status: 404);
      }
      if (request.method == 'PUT' && path == '/api/v1/files/app_settings') {
        putBody = jsonDecode(request.body!) as Map<String, Object?>;
        return jsonResponse(<String, Object?>{'ok': true, 'revision': 'rev-1'});
      }
      return errorResponse(
        'UNEXPECTED',
        'unexpected ${request.method} $path',
        status: 500,
      );
    });
    await _pump(tester, runtime, serverClient: _fakeServerClient(http));

    final save = find.byKey(const Key('speaker-save-config-server'));
    expect(tester.widget<OutlinedButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(putBody, isNotNull);
    expect(putBody!['expected_revision'], isNull);
    final text = utf8.decode(base64Decode(putBody!['source']! as String));
    expect(text, contains('diarization:'));
    final root = parse(text).storedValue() as Map;
    expect(root['revision'], 1);
    expect(root['timestamp'], runtime.appConfig.values.configTimestamp);
    expect(find.text('Settings stored on the server.'), findsOneWidget);
  });

  testWidgets('shows a processing dialog while a sample is analyzed', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
    _dispose(tester, runtime);
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(Float32List(192));
    final loader = Completer<SpeakerEmbeddingService>();
    await _pump(
      tester,
      runtime,
      audioBackend: backend,
      embeddingServiceLoader: () => loader.future,
    );

    await tester.tap(find.byKey(const Key('speaker-add-sample-voice-1')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-sample-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('speaker-sample-processing')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    loader.complete(service);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-processing')), findsNothing);
    expect(find.text('1 sample'), findsOneWidget);
  });

  testWidgets('processing dialog is removed after analysis failure', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
    _dispose(tester, runtime);
    final backend = FakePlatformAudioBackend();
    final loader = Completer<SpeakerEmbeddingService>();
    await _pump(
      tester,
      runtime,
      audioBackend: backend,
      embeddingServiceLoader: () => loader.future,
    );

    await tester.tap(find.byKey(const Key('speaker-add-sample-voice-1')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-sample-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('speaker-sample-processing')), findsOneWidget);

    loader.completeError(StateError('analysis failed'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-processing')), findsNothing);
    expect(find.text('The sample could not be analyzed.'), findsOneWidget);
  });

  testWidgets(
    'voice action buttons have equal width at wide and narrow sizes',
    (tester) async {
      final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
      _dispose(tester, runtime);
      await _pump(tester, runtime);
      final keys = <String>[
        'speaker-rename-voice-1',
        'speaker-add-sample-voice-1',
        'speaker-erase-voice-1',
        'speaker-delete-voice-1',
      ];
      void expectUniformWidth() {
        expect(tester.takeException(), isNull);
        final widths = <double>[
          for (final key in keys) tester.getSize(find.byKey(Key(key))).width,
        ];
        for (final width in widths) {
          expect(width, closeTo(widths.first, 0.01));
        }
      }

      expectUniformWidth();
      tester.view.physicalSize = const Size(360, 1400);
      await tester.pumpAndSettle();
      expectUniformWidth();
    },
  );

  testWidgets('processing dialog is removed when the screen is disposed', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _storedVoice(storage: 'local'));
    _dispose(tester, runtime);
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(Float32List(192));
    final loader = Completer<SpeakerEmbeddingService>();
    await _pump(
      tester,
      runtime,
      audioBackend: backend,
      embeddingServiceLoader: () => loader.future,
    );

    await tester.tap(find.byKey(const Key('speaker-add-sample-voice-1')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-sample-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('speaker-sample-processing')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(find.byKey(const Key('speaker-sample-processing')), findsNothing);
    loader.complete(service);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
