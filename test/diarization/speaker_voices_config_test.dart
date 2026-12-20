import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui/diarization/speaker_voice_embeddings.dart';
import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:flutter_test/flutter_test.dart';

import '../server/fake_server_http.dart';

void main() {
  group('diarization.voices config', () {
    test('declares the voice array and round-trips decoded entries', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final voicesNode = descriptor.nodeAt('/diarization/voices');
      expect(voicesNode, isNotNull);
      expect(voicesNode!.type, 'array');
      final itemNode = descriptor.nodeAt('/diarization/voices/0');
      expect(itemNode, isNotNull);
      expect(itemNode!.type, 'object');
      expect(
        itemNode.children!.keys,
        containsAll(<String>['speaker_id', 'name', 'storage', 'embeddings']),
      );
      expect(itemNode.children!['speaker_id']!.type, 'string');
      expect(itemNode.children!['name']!.type, 'string');
      expect(itemNode.children!['storage']!.type, 'string');
      expect(itemNode.children!['storage']!.enumValues, <String>[
        'server',
        'local',
        'both',
      ]);
      expect(itemNode.children!['storage']!.defaultValue, 'both');
      expect(itemNode.children!['embeddings']!.type, 'array');

      final embedding = Float32List.fromList(<double>[0.25, -0.5, 1.25]);
      final encoded = SpeakerVoice.encodeEmbedding(embedding);
      final storageReference = SpeakerVoice.storageReferenceFor(
        'speakers.voice-1',
      );
      final map = AppConfigSchema.defaults(includeBraveTools: true);
      final diarization = map['diarization']! as Map<String, Object?>;
      expect(diarization['voices'], isEmpty);
      diarization['voices'] = <Object?>[
        <String, Object?>{
          'speaker_id': 'voice-1',
          'name': 'Alice',
          'storage': 'both',
          'embeddings': <Object?>[encoded, storageReference],
        },
        <String, Object?>{
          'speaker_id': 'voice-2',
          'name': 'Bob',
          'storage': 'server',
          'embeddings': <Object?>[],
        },
      ];
      final outcome = validateDocument(map, descriptor.root);
      expect(
        outcome.valid,
        isTrue,
        reason: outcome.issues.map((issue) => issue.toString()).join('\n'),
      );
      expect(
        AppConfigSchema.validateMap(map, includeBraveTools: true),
        isEmpty,
      );

      final voices = AppConfigValues.fromRoot(map).diarizationVoices;
      expect(voices, hasLength(2));
      expect(voices[0].speakerId, 'voice-1');
      expect(voices[0].name, 'Alice');
      expect(voices[0].storage, 'both');
      expect(voices[0].hasLocalCopy, isTrue);
      expect(voices[0].hasServerCopy, isTrue);
      expect(voices[0].sampleCount, 1);
      expect(voices[0].embeddings, <String>[encoded, storageReference]);
      expect(voices[0].base64EmbeddingEntries, <String>[encoded]);
      expect(voices[0].storageReferenceEntries, <String>[storageReference]);
      expect(voices[0].storageAssetNames, <String>['speakers.voice-1']);
      expect(voices[0].localEmbeddings, hasLength(1));
      expect(
        voices[0].localEmbeddings.single,
        orderedEquals(<double>[0.25, -0.5, 1.25]),
      );
      expect(
        SpeakerVoice.classifyEmbedding(encoded),
        SpeakerEmbeddingKind.base64,
      );
      expect(
        SpeakerVoice.classifyEmbedding(storageReference),
        SpeakerEmbeddingKind.storageReference,
      );
      expect(
        SpeakerVoice.storageReferenceFilename(storageReference),
        'speakers.voice-1',
      );
      expect(SpeakerVoice.storageReferenceFilename(encoded), isNull);
      expect(voices[1].speakerId, 'voice-2');
      expect(voices[1].storage, 'server');
      expect(voices[1].hasLocalCopy, isFalse);
      expect(voices[1].embeddings, isEmpty);

      final roundTrip = jsonDecode(jsonEncode(voices[0].toMap()));
      expect(roundTrip, isA<Map<String, Object?>>());
      final roundTripMap = roundTrip! as Map<String, Object?>;
      expect(roundTripMap['speaker_id'], 'voice-1');
      expect(roundTripMap['name'], 'Alice');
      expect(roundTripMap['storage'], 'both');
      expect(roundTripMap['embeddings'], <Object?>[encoded, storageReference]);
      final decodedAgain = SpeakerVoice.decodeEmbedding(
        (roundTripMap['embeddings']! as List<Object?>).first! as String,
      );
      expect(decodedAgain, isNotNull);
      expect(decodedAgain, orderedEquals(<double>[0.25, -0.5, 1.25]));
    });

    test('decodes tolerant defaults for absent and malformed values', () {
      final validEmbedding = SpeakerVoice.encodeEmbedding(
        Float32List.fromList(<double>[1.0]),
      );
      final localRoot = <String, Object?>{
        'server': <String, Object?>{'endpoint': ''},
        'diarization': <String, Object?>{
          'voices': <Object?>[
            <String, Object?>{
              'speaker_id': 'v1',
              'name': 'No storage',
              'embeddings': <Object?>[
                'not-base64',
                'AAAA',
                validEmbedding,
                'storage:speakers.v1',
              ],
            },
            <String, Object?>{'speaker_id': 'v2'},
            <String, Object?>{'speaker_id': '', 'name': 'No id'},
            'not-an-object',
            <String, Object?>{
              'speaker_id': 'v3',
              'name': 'Bad storage',
              'storage': 'cloud',
            },
          ],
        },
      };
      final localVoices = AppConfigValues.fromRoot(localRoot).diarizationVoices;
      expect(localVoices, hasLength(3));
      expect(localVoices[0].storage, 'local');
      expect(localVoices[0].sampleCount, 3);
      expect(localVoices[0].embeddings, hasLength(4));
      expect(localVoices[0].embeddings.last, 'storage:speakers.v1');
      expect(localVoices[0].localEmbeddings, hasLength(1));
      expect(localVoices[0].storageAssetNames, <String>['speakers.v1']);
      expect(localVoices[1].speakerId, 'v2');
      expect(localVoices[1].name, 'v2');
      expect(localVoices[1].storage, 'local');
      expect(localVoices[1].embeddings, isEmpty);
      expect(localVoices[2].storage, 'local');

      final serverVoices = AppConfigValues.fromRoot(<String, Object?>{
        'diarization': <String, Object?>{
          'voices': <Object?>[
            <String, Object?>{'speaker_id': 'v4', 'name': 'Server voice'},
          ],
        },
      }).diarizationVoices;
      expect(serverVoices, hasLength(1));
      expect(serverVoices.single.storage, 'both');
    });

    test('rejects duplicate voice ids', () {
      final map = AppConfigSchema.defaults(includeBraveTools: true);
      final diarization = map['diarization']! as Map<String, Object?>;
      diarization['voices'] = <Object?>[
        <String, Object?>{'speaker_id': 'same', 'name': 'One'},
        <String, Object?>{'speaker_id': 'same', 'name': 'Two'},
      ];
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(
        issues.map((issue) => issue.path),
        contains('/diarization/voices/1/speaker_id'),
      );
    });
  });

  group('speaker voice embeddings resolution', () {
    test(
      'decodes base64 entries and resolves storage references once',
      () async {
        final localEntry = SpeakerVoice.encodeEmbedding(
          Float32List.fromList(<double>[0.25, 0.5]),
        );
        final reference = SpeakerVoice.storageReferenceFor('speakers.voice-1');
        final voice = SpeakerVoice(
          speakerId: 'voice-1',
          name: 'Alice',
          storage: 'both',
          embeddings: <String>[localEntry, reference, reference],
        );
        final http = FakeHttpClient((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/assets/speakers.voice-1');
          return HttpTransportResponse(
            statusCode: 200,
            headers: const <String, String>{
              'content-type': 'application/octet-stream',
            },
            body: jsonEncode(<String, Object?>{
              'name': 'Alice',
              'embeddings': <Object?>[
                <Object?>[0.5, -0.25],
                <Object?>[1.0],
              ],
            }),
          );
        });
        final client = AiuiServerClient(
          origin: Uri.parse('https://server.test'),
          apiToken: 'token',
          httpClient: http,
        );

        final resolved = await resolveSpeakerVoiceEmbeddings(voice, client);

        expect(resolved, hasLength(3));
        expect(resolved[0], orderedEquals(<double>[0.25, 0.5]));
        expect(resolved[1], orderedEquals(<double>[0.5, -0.25]));
        expect(resolved[2], orderedEquals(<double>[1.0]));
        expect(http.requests, hasLength(1));

        final speakers = serverConfigSpeakers(<String, Object?>{
          'voice_recognition': <String, Object?>{
            'speakers': <String, Object?>{
              'voice-1': <String, Object?>{'name': 'Alice'},
            },
          },
        });
        expect(speakers.keys, <String>['voice-1']);
        expect(speakers['voice-1'], <String, Object?>{'name': 'Alice'});
      },
    );

    test(
      'is total without a client and on failed or malformed assets',
      () async {
        final localEntry = SpeakerVoice.encodeEmbedding(
          Float32List.fromList(<double>[2.0]),
        );
        final voice = SpeakerVoice(
          speakerId: 'v',
          name: 'V',
          embeddings: <String>[localEntry, 'storage:speakers.v', 'storage:'],
        );

        final offline = await resolveSpeakerVoiceEmbeddings(voice, null);
        expect(offline, hasLength(1));
        expect(offline.single, orderedEquals(<double>[2.0]));

        final missingHttp = FakeHttpClient(
          (_) => errorResponse('ASSET_NOT_FOUND', 'missing', status: 404),
        );
        final missingClient = AiuiServerClient(
          origin: Uri.parse('https://server.test'),
          apiToken: 'token',
          httpClient: missingHttp,
        );
        final missing = await resolveSpeakerVoiceEmbeddings(
          voice,
          missingClient,
        );
        expect(missing, hasLength(1));
        expect(missing.single, orderedEquals(<double>[2.0]));

        final malformedHttp = FakeHttpClient(
          (_) => const HttpTransportResponse(statusCode: 200, body: 'not json'),
        );
        final malformedClient = AiuiServerClient(
          origin: Uri.parse('https://server.test'),
          apiToken: 'token',
          httpClient: malformedHttp,
        );
        final malformed = await resolveSpeakerVoiceEmbeddings(
          voice,
          malformedClient,
        );
        expect(malformed, hasLength(1));
        expect(malformed.single, orderedEquals(<double>[2.0]));
      },
    );
  });
}
