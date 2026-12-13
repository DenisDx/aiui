/// Graph-source selection in server graph mode (proposal_aiui_client_graph).
///
/// When the account configuration's `nodes` branch declares an enabled
/// `aiui_graph` node, the server's internal graph must not become the client's
/// local graph: the client builds its fixed thin-client graph instead, so
/// microphone audio and display traffic reach `/ws/v1/graph`.
library;

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/app/server_graph.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart';

/// The Qwen provider block used by every case, so a `qwen_live_sound_llm` node
/// would be built when the authored `nodes` branch asks for one.
const String _qwenProvider = '''
  providers: { qwen: {
    enabled: true,
    credential_ref: "DASHSCOPE_API_KEY",
    workspace_id: "ws-test",
    region: "ap-southeast-1",
    model: "qwen3.8-omni-flash-realtime"
  } }''';

/// The server's own graph, as synced from the account (`spec_server_graph.md`
/// §3.1). It has no `sound_device` and no `screen_chat`.
const String _serverConfiguration = '''
{ schema_version: 1,
  server: { endpoint: "https://server.test" },
  $_qwenProvider,
  nodes: {
    aiui_graph: { outputs: ["qwen_live_sound_llm", "context_builder"] },
    qwen_live_sound_llm: { outputs: ["aiui_graph", "tool_caller"] },
    context_builder: { outputs: ["qwen_live_sound_llm"] },
    tool_caller: { outputs: ["context_builder"] } } }
''';

/// An authored client-side graph without `aiui_graph` (an offline graph).
const String _offlineConfiguration = '''
{ schema_version: 1,
  server: { endpoint: "https://server.test" },
  $_qwenProvider,
  nodes: {
    sound_device: { outputs: ["qwen_live_sound_llm"] },
    qwen_live_sound_llm: { outputs: ["sound_device", "screen_chat"] },
    screen_chat: { outputs: ["qwen_live_sound_llm"] } } }
''';

/// The same offline graph plus a disabled `aiui_graph` node.
const String _disabledServerConfiguration = '''
{ schema_version: 1,
  server: { endpoint: "https://server.test" },
  $_qwenProvider,
  nodes: {
    aiui_graph: { enabled: false },
    sound_device: { outputs: ["qwen_live_sound_llm"] },
    qwen_live_sound_llm: { outputs: ["sound_device", "screen_chat"] },
    screen_chat: { outputs: ["qwen_live_sound_llm"] } } }
''';

Future<AiuiRuntime> _bootstrap(String initialText) {
  final storage = AisetMemoryStorage(initialText: initialText);
  return bootstrapAiui(
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    braveToolsEnabled: false,
    appConfigOptions: AppConfigBootstrapOptions.memory(memoryStorage: storage),
    secrets: MapSecretsProvider(const <String, String>{}),
    platformAudioBackend: FakePlatformAudioBackend(),
  );
}

void main() {
  test('the thin-client constant is the documented server_full graph', () {
    expect(serverThinClientGraphNodes.keys, <String>{
      'aiui_graph',
      'sound_device',
      'screen_chat',
    });
    expect(
      serverThinClientGraphNodes['aiui_graph'],
      <String, Object?>{
        'outputs': <String>['sound_device', 'screen_chat'],
      },
    );
    expect(
      serverThinClientGraphNodes['sound_device'],
      <String, Object?>{
        'outputs': <String>['aiui_graph'],
      },
    );
    expect(
      serverThinClientGraphNodes['screen_chat'],
      <String, Object?>{
        'outputs': <String>['aiui_graph'],
      },
    );
  });

  test('an enabled aiui_graph builds the thin-client graph, not the server '
      'nodes', () async {
    final runtime = await _bootstrap(_serverConfiguration);
    addTearDown(runtime.dispose);

    final voice = runtime.voiceGraph;
    expect(voice, isNotNull);
    // The client-side nodes exist, so microphone and display traffic reach
    // `/ws/v1/graph`.
    expect(voice!.sound.id, 'sound_device');
    expect(voice.chat.id, 'screen_chat');
    expect(voice.aiuiGraph, isNotNull);
    expect(voice.aiuiGraph!.type, 'aiui_graph');
    // The server's internal nodes are opaque and must not be built locally.
    expect(voice.model, isNull);
    expect(voice.contextBuilder, isNull);
    expect(voice.toolCaller, isNull);
  });

  test('an authored graph without aiui_graph still builds that graph', () async {
    final runtime = await _bootstrap(_offlineConfiguration);
    addTearDown(runtime.dispose);

    final voice = runtime.voiceGraph;
    expect(voice, isNotNull);
    expect(voice!.sound.id, 'sound_device');
    expect(voice.chat.id, 'screen_chat');
    expect(voice.model, isNotNull);
    expect(voice.aiuiGraph, isNull);
  });

  test('a disabled aiui_graph does not select the thin-client graph', () async {
    final runtime = await _bootstrap(_disabledServerConfiguration);
    addTearDown(runtime.dispose);

    final voice = runtime.voiceGraph;
    expect(voice, isNotNull);
    expect(voice!.sound.id, 'sound_device');
    expect(voice.chat.id, 'screen_chat');
    expect(voice.model, isNotNull);
    expect(voice.aiuiGraph, isNull);
  });
}
