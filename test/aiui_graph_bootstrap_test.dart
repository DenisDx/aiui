/// Production composition tests for the `aiui_graph` server graph.
///
/// * `server_full` (aiui_graph + sound_device + screen_chat) must build with
///   the real `/ws/v1/graph` transport even when the local Qwen provider is
///   disabled.
/// * The shell lifecycle must own the server connection: hang-up closes it,
///   reconnect opens a fresh session and disposal tears both down.
library;

import 'dart:async';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/nodes/aiui/aiui_ws_transport.dart';
import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/presentation/router_chat_backend.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'sound_device_fakes.dart';

const String _serverFullConfiguration = '''
{ schema_version: 1,
  server: { endpoint: "https://server.test" },
  nodes: {
    aiui_graph: { outputs: ["sound_device", "screen_chat"] },
    sound_device: { outputs: ["aiui_graph"] },
    screen_chat: { outputs: ["aiui_graph"] } } }
''';

Future<AiuiRuntime> _bootstrap({AiuisrvTransport? aiuiGraphTransport}) {
  final storage = AisetMemoryStorage(initialText: _serverFullConfiguration);
  return bootstrapAiui(
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    braveToolsEnabled: false,
    appConfigOptions: AppConfigBootstrapOptions.memory(memoryStorage: storage),
    recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    secrets: MapSecretsProvider(const <String, String>{}),
    platformAudioBackend: FakePlatformAudioBackend(),
    aiuiGraphTransport: aiuiGraphTransport,
  );
}

final class _FakeSession implements AiuisrvSession {
  final StreamController<Packet> _events = StreamController<Packet>();
  bool closed = false;

  @override
  Stream<Packet> get events => _events.stream;

  @override
  Future<void> sendAudio(AudioPacket packet) async {}

  @override
  Future<void> sendEvent(EventPacket packet) async {}

  @override
  Future<void> cancel() async {}

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _events.close();
  }
}

final class _FakeTransport implements AiuisrvTransport {
  final List<_FakeSession> sessions = <_FakeSession>[];

  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) async {
    final session = _FakeSession();
    sessions.add(session);
    return session;
  }
}

final class _FailingTransport implements AiuisrvTransport {
  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) =>
      Future<AiuisrvSession>.error(
        const AiuisrvUnavailableException('the aiui graph server is unreachable'),
      );
}

Future<void> _pumpUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('the condition was not reached before the deadline');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  test(
    'server_full builds the graph with the real transport without Qwen',
    () async {
      final runtime = await _bootstrap();
      addTearDown(runtime.dispose);

      final voice = runtime.voiceGraph;
      expect(voice, isNotNull);
      expect(voice!.model, isNull);
      final graph = voice.aiuiGraph;
      expect(graph, isNotNull);
      expect(graph!.type, 'aiui_graph');
      expect(graph.transport, isA<AiuisrvWsTransport>());
      expect(voice.sound.id, 'sound_device');
      expect(voice.chat.id, 'screen_chat');
    },
  );

  test('hang-up and dispose close the server graph and reconnect opens a fresh '
      'session', () async {
    final transport = _FakeTransport();
    final runtime = await _bootstrap(aiuiGraphTransport: transport);
    final voice = runtime.voiceGraph!;
    final backend = RouterChatBackend(
      router: voice.router,
      chat: voice.chat,
      sound: voice.sound,
      aiuiGraph: voice.aiuiGraph,
    );
    addTearDown(() async {
      await backend.dispose();
      await runtime.dispose();
    });

    expect(transport.sessions, isEmpty);

    // A typed command flows screen_chat -> aiui_graph and opens the session.
    expect(backend.sendText('hello'), isTrue);
    await _pumpUntil(() => transport.sessions.isNotEmpty);
    final first = transport.sessions.single;

    await backend.hangUp();
    expect(first.closed, isTrue);
    expect(transport.sessions, hasLength(1));

    // Reconnect opens a fresh server session on the same router session.
    await backend.reconnect();
    await _pumpUntil(() => transport.sessions.length == 2);
    final second = transport.sessions.last;
    expect(second.closed, isFalse);

    await backend.dispose();
    expect(second.closed, isTrue);
    expect(voice.aiuiGraph!.transport, isA<_FakeTransport>());
  });

  test('server_full reports the server graph connection state', () async {
    final transport = _FakeTransport();
    final runtime = await _bootstrap(aiuiGraphTransport: transport);
    final voice = runtime.voiceGraph!;
    final backend = RouterChatBackend(
      router: voice.router,
      chat: voice.chat,
      sound: voice.sound,
      aiuiGraph: voice.aiuiGraph,
    );
    final states = <QwenConnectionState>[];
    final subscription = backend.connectionChanges.listen(states.add);
    addTearDown(() async {
      await subscription.cancel();
      await backend.dispose();
      await runtime.dispose();
    });

    expect(backend.connectionState, QwenConnectionState.disconnected);

    // Without a local model the server graph itself drives the panel state.
    expect(backend.sendText('hello'), isTrue);
    await _pumpUntil(
      () => backend.connectionState == QwenConnectionState.connected,
    );
    expect(states, contains(QwenConnectionState.connected));
    expect(transport.sessions, hasLength(1));

    await backend.hangUp();
    await _pumpUntil(
      () => backend.connectionState == QwenConnectionState.disconnected,
    );
    expect(states, contains(QwenConnectionState.disconnected));

    await backend.reconnect();
    await _pumpUntil(
      () =>
          transport.sessions.length == 2 &&
          backend.connectionState == QwenConnectionState.connected,
    );
  });

  test('server_full reports a server graph connection error', () async {
    final runtime = await _bootstrap(aiuiGraphTransport: _FailingTransport());
    final backend = RouterChatBackend(
      router: runtime.voiceGraph!.router,
      chat: runtime.voiceGraph!.chat,
      sound: runtime.voiceGraph!.sound,
      aiuiGraph: runtime.voiceGraph!.aiuiGraph,
    );
    addTearDown(() async {
      await backend.dispose();
      await runtime.dispose();
    });

    expect(backend.sendText('hello'), isTrue);
    await _pumpUntil(
      () => backend.connectionState == QwenConnectionState.error,
    );
  });

  test('runtime disposal disposes the server graph node', () async {
    final transport = _FakeTransport();
    final runtime = await _bootstrap(aiuiGraphTransport: transport);
    final backend = RouterChatBackend(
      router: runtime.voiceGraph!.router,
      chat: runtime.voiceGraph!.chat,
      sound: runtime.voiceGraph!.sound,
      aiuiGraph: runtime.voiceGraph!.aiuiGraph,
    );

    expect(backend.sendText('hello'), isTrue);
    await _pumpUntil(() => transport.sessions.isNotEmpty);
    final session = transport.sessions.single;

    await runtime.dispose();
    expect(session.closed, isTrue);
    await backend.dispose();
  });
}
