/// Event-level round trip through the shipped voice graph and the router:
/// `sound_device` microphone -> `qwen_live_sound_llm` (fake transport) -> `sound_device`
/// playback, plus transcript delivery to `screen_chat`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/nodes/node_context_builder.dart';
import 'package:aiui/nodes/node_screen_chat.dart';
import 'package:aiui/nodes/node_sound_device.dart';
import 'package:aiui/nodes/node_tool_caller.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart' show FakePlatformAudioBackend;
import 'qwen_fakes.dart'
    show FakeQwenServer, ManualQwenTimerScheduler, pumpUntil;

const String _key = 'test-dashscope-key';

NodeKindDescriptor _descriptor(Node node) => NodeKindDescriptor(
  type: node.type,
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
    final sound = NodeSoundDevice(
      id: 'sound_device',
      backend: audio,
      clock: () => 1000,
    );
    final qwen = NodeQwenLiveSoundLLM(
      id: 'qwen_live_sound_llm',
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
    final chat = NodeScreenChat(id: 'screen_chat', clock: () => 1000);
    final toolRegistry = AiuiRegistryImpl(logChains: false)..freeze();
    final toolRuntime = ToolRuntime(
      registry: ToolRegistryImpl(catalog: toolRegistry),
      taskStore: InMemoryTaskStore(),
      hooks: toolRegistry,
      diagnostics: const NullRouterDiagnosticSink(),
    );
    final tools = NodeToolCaller(id: 'tool_caller1', runtime: toolRuntime);
    final context = NodeContextBuilder(
      id: 'context_builder',
      source: (_, _) async => null,
      sourceType: (nodeId) => switch (nodeId) {
        'screen_chat' => 'screen_chat',
        'tool_caller1' => 'tool_caller',
        _ => null,
      },
    );
    final kinds = <String, NodeKindDescriptor>{
      'sound_device': _descriptor(sound),
      'qwen_live_sound_llm': _descriptor(qwen),
      'screen_chat': _descriptor(chat),
      'context_builder': _descriptor(context),
      'tool_caller': _descriptor(tools),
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
        'sound_device' => sound,
        'qwen_live_sound_llm' => qwen,
        'screen_chat' => chat,
        'context_builder' => context,
        'tool_caller1' => tools,
        _ => throw StateError('unexpected graph node "$id"'),
      },
    );
    final displays = <EventPacket>[];
    final subscription = chat.displayEvents.listen(displays.add);
    addTearDown(() async {
      await subscription.cancel();
      chat.dispose();
      tools.dispose();
      toolRuntime.dispose();
      await sound.dispose();
      await qwen.dispose();
      router.closeSession('s1');
      timers.advance(const Duration(seconds: 5));
      await audio.dispose();
    });

    final session = router.openSession('s1');
    await sound.start(session);
    expect(audio.captureStarted, isTrue);

    // A microphone frame travels sound_device.audio_out -> qwen_live_sound_llm.audio_in and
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

    // Model transcript is routed qwen_live_sound_llm.event_out -> screen_chat.event_in.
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

    // Model voice is routed qwen_live_sound_llm.audio_out -> sound_device.audio_in and is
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
