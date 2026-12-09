/// Drives the live shell backend end to end with a fake audio backend and a
/// fake Qwen transport (no network, no microphone).
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui/presentation/router_chat_backend.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart' show FakePlatformAudioBackend;
import 'qwen_fakes.dart' show FakeQwenServer, pumpUntil;

const String _key = 'test-dashscope-key';

void main() {
  test(
    'the shell backend starts the session, sends mic audio, receives a '
    'transcript and model voice, sends text and cancels through the router',
    () async {
      final audio = FakePlatformAudioBackend(
        captureFormat: PcmFormat(sampleRate: 16000),
        playbackFormat: PcmFormat(sampleRate: 16000),
      );
      final server = FakeQwenServer();
      final source = File('assets/voice_graph.json5').readAsStringSync();
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        qwenConfig: QwenConfig(workspaceId: 'ws-test', model: qwenLiveModel),
        qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
        qwenTransportFactory: server.create,
        qwenUseWebProxy: false,
        secrets: MapSecretsProvider(<String, String>{
          SecretNames.dashscopeApiKey: _key,
        }),
        platformAudioBackend: audio,
        voiceGraphJson5: source,
      );

      final voice = runtime.voiceGraph;
      expect(voice, isNotNull);
      expect(runtime.router, isNotNull);
      expect(voice!.router, same(runtime.router));

      final backend = RouterChatBackend(
        router: voice.router,
        chat: voice.chat,
        sound: voice.sound,
        model: voice.model,
      );
      final model = ChatPresentationModel(backend: backend);
      addTearDown(() async {
        model.dispose();
        await backend.dispose();
        await runtime.dispose();
        await audio.dispose();
      });

      // Rendering the production page does not open the microphone.
      expect(audio.captureStarted, isFalse);
      expect(backend.session, isNull);

      await backend.start();
      expect(audio.captureStarted, isTrue);
      final session = backend.session!;
      expect(voice.router.session(session.sid), same(session));

      // Microphone frame -> sound_device -> qwen_live_sound_llm (fake transport).
      audio.captureTone(sampleCount: 320);
      await pumpUntil(
        () => server.transports.isNotEmpty && server.last.connected,
      );
      server.last.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
        'session': <String, Object?>{'id': 'sess_1'},
      });
      await pumpUntil(
        () => server.last.sentJson.any(
          (frame) => frame['type'] == 'session.input_audio.append',
        ),
      );

      // Transcript -> screen_chat -> presentation model.
      server.last.serverSend(<String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_in_1',
        'delta': 'hello',
        'start_ms': 0,
        'end_ms': 20,
      });
      await pumpUntil(
        () => model.items.any(
          (item) => item is ChatTranscriptItem && item.text == 'hello',
        ),
      );

      // Model audio -> qwen_live_sound_llm -> sound_device -> fake playback.
      server.last.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_out_1',
        'delta': base64Encode(List<int>.filled(960, 3)),
        'start_ms': 0,
        'end_ms': 20,
      });
      await pumpUntil(() => audio.played.isNotEmpty);

      // Typed text -> screen_chat -> qwen_live_sound_llm -> model session.
      model.sendText('typed hello');
      await pumpUntil(
        () => server.last.sent.any((frame) => frame.contains('typed hello')),
      );

      // Cancel uses the router path (new epoch) and stops local playback.
      final epochBefore = session.epoch;
      expect(backend.cancel(), isTrue);
      await voice.router.flush();
      expect(session.epoch, greaterThan(epochBefore));
      await pumpUntil(() => audio.stopPlaybackCalls > 0);

      // A confirmation is owned by screen_chat and answered through it.
      voice.router.publishEvent(
        EventPacket(
          sid: session.sid,
          ttl: 16,
          epoch: session.epoch,
          seq: 0,
          ts: DateTime.now().millisecondsSinceEpoch,
          src: routerSourceId,
          kind: EventKinds.confirmationRequired,
          payload: const <String, Object?>{
            'call_id': 'conf-1',
            'tool': 'memory_write',
            'target': 'memory_write: key=name',
            'mode': 'execute',
          },
        ),
      );
      await voice.router.flush();
      expect(voice.chat.ownsConfirmation('conf-1'), isTrue);
      expect(backend.respondConfirmation('conf-1', allow: true), isTrue);
      expect(voice.chat.ownsConfirmation('conf-1'), isFalse);
    },
  );

  test('the backend exposes connection status, hangs up the WebSocket and '
      'reconnects without touching the microphone', () async {
    final audio = FakePlatformAudioBackend(
      captureFormat: PcmFormat(sampleRate: 16000),
      playbackFormat: PcmFormat(sampleRate: 16000),
    );
    final server = FakeQwenServer();
    final source = File('assets/voice_graph.json5').readAsStringSync();
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      qwenConfig: QwenConfig(workspaceId: 'ws-test', model: qwenLiveModel),
      qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
      qwenTransportFactory: server.create,
      qwenUseWebProxy: false,
      secrets: MapSecretsProvider(<String, String>{
        SecretNames.dashscopeApiKey: _key,
      }),
      platformAudioBackend: audio,
      voiceGraphJson5: source,
    );

    final voice = runtime.voiceGraph!;
    final backend = RouterChatBackend(
      router: voice.router,
      chat: voice.chat,
      sound: voice.sound,
      model: voice.model,
    );
    final heard = <String>[];
    final transcriptSubscription = backend.inputTranscripts.listen(heard.add);
    addTearDown(() async {
      await transcriptSubscription.cancel();
      await backend.dispose();
      await runtime.dispose();
      await audio.dispose();
    });

    expect(backend.connectionState, QwenConnectionState.disconnected);

    await backend.start();
    expect(audio.captureStarted, isTrue);
    // The first captured frame opens the model session.
    audio.captureTone(sampleCount: 320);
    await pumpUntil(
      () => server.transports.isNotEmpty && server.last.connected,
    );
    final first = server.last;
    first.serverSend(<String, Object?>{
      'type': 'session.created',
      'event_id': 'evt_created',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    first.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await pumpUntil(
      () => backend.connectionState == QwenConnectionState.connected,
    );

    // What the model heard is exposed; the model answer is not. Send the
    // input transcript first: its packet belongs to the session epoch before
    // the model reply advances it.
    first.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_in_1',
      'delta': 'hello model',
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(() => heard.isNotEmpty);
    expect(heard, <String>['hello model']);

    first.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_out_1',
      'delta': 'hello user',
      'start_ms': 0,
      'end_ms': 20,
    });
    await Future<void>.delayed(Duration.zero);
    await voice.router.flush();
    expect(heard, <String>['hello model']);

    // Hang-up closes the provider socket but leaves capture running.
    await backend.hangUp();
    expect(backend.connectionState, QwenConnectionState.disconnected);
    expect(first.closed, isTrue);
    expect(audio.captureStarted, isTrue);
    expect(audio.stopCaptureCalls, 0);

    // Reconnect opens a fresh session on a new transport.
    final reconnect = backend.reconnect();
    await pumpUntil(
      () => server.transports.length == 2 && server.last.connected,
    );
    server.last.serverSend(<String, Object?>{
      'type': 'session.created',
      'event_id': 'evt_created_2',
      'session': <String, Object?>{'id': 'sess_2'},
    });
    server.last.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated_2',
      'session': <String, Object?>{'id': 'sess_2'},
    });
    await reconnect;
    expect(backend.connectionState, QwenConnectionState.connected);
    expect(server.transports, hasLength(2));
  });
}
