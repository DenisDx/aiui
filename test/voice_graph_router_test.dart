/// Event-level round trip through the shipped voice graph and the router:
/// `local_sound` microphone -> `qwenaudio` (fake transport) -> `local_sound`
/// playback, plus transcript delivery to `local_chat`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/nodes/local_chat_node.dart';
import 'package:aiui/nodes/local_sound_node.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/qwenaudio_node.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'local_sound_fakes.dart' show FakePlatformAudioBackend;
import 'qwen_fakes.dart'
    show FakeQwenServer, ManualQwenTimerScheduler, pumpUntil;

const String _key = 'test-dashscope-key';

NodeKindDescriptor _descriptor(Node node) => NodeKindDescriptor(
  kind: node.kind,
  inputs: node.inputs,
  outputs: node.outputs,
  supportedEvents: node.supportedEvents,
);

void main() {
  test('microphone frames reach the model and model audio reaches playback', () async {
    final audio = FakePlatformAudioBackend(
      captureFormat: PcmFormat(sampleRate: 16000),
      playbackFormat: PcmFormat(sampleRate: 16000),
    );
    final server = FakeQwenServer();
    final timers = ManualQwenTimerScheduler();
    final sound = LocalSoundNode(
      id: 'local_sound',
      backend: audio,
      clock: () => 1000,
    );
    final qwen = QwenAudioNode(
      id: 'qwenaudio',
      config: QwenConfig(workspaceId: 'ws-test', model: qwenLiveModel),
      secrets: MapSecretsProvider(<String, String>{
        SecretNames.dashscopeApiKey: _key,
      }),
      contextProvider: (_) async => const QwenInitialContextSnapshot(),
      transportFactory: server.create,
      useWebProxy: false,
      timers: timers,
      readyTimeout: const Duration(seconds: 1),
    );
    final chat = LocalChatNode(id: 'local_chat', clock: () => 1000);
    final kinds = <String, NodeKindDescriptor>{
      'local_sound': _descriptor(sound),
      'qwenaudio': _descriptor(qwen),
      'local_chat': _descriptor(chat),
    };
    final source = File('assets/voice_graph.json5').readAsStringSync();
    final loaded = loadGraphFromJson5(
      source,
      kinds: kinds,
      origin: 'assets/voice_graph.json5',
    );
    expect(loaded.report.errors, isEmpty);
    final graph = loaded.graph!;

    final router = RouterImpl(
      graph: graph,
      nodeProvider: (id) => switch (id) {
        'local_sound' => sound,
        'qwenaudio' => qwen,
        'local_chat' => chat,
        _ => throw StateError('unexpected graph node "$id"'),
      },
    );
    final displays = <EventPacket>[];
    final subscription = chat.displayEvents.listen(displays.add);
    addTearDown(() async {
      await subscription.cancel();
      chat.dispose();
      await sound.dispose();
      await qwen.dispose();
      router.closeSession('s1');
      timers.advance(const Duration(seconds: 5));
      await audio.dispose();
    });

    final session = router.openSession('s1');
    await sound.start(session);
    expect(audio.captureStarted, isTrue);

    // A microphone frame travels local_sound.audio_out -> qwenaudio.audio_in and
    // establishes the model session.
    audio.captureTone(sampleCount: 320, sampleOffset: 0);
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

    // Model transcript is routed qwenaudio.event_out -> local_chat.event_in.
    server.last.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_in_1',
      'delta': 'hello',
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(
      () => displays.any(
        (event) =>
            event.kind == EventKinds.transcriptPartial &&
            event.payload?['text'] == 'hello',
      ),
    );

    // Model voice is routed qwenaudio.audio_out -> local_sound.audio_in and is
    // handed to the platform playback backend.
    server.last.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_out_1',
      'delta': base64Encode(List<int>.filled(960, 3)),
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(() => audio.played.isNotEmpty);

    expect(audio.played.single.pcm.length, greaterThan(0));
    await router.flush();
  });
}
