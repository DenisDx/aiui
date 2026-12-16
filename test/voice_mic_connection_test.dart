// Connection/microphone follow-up on the live voice page: a failed connection
// or hang-up must always stop capture, including an in-flight async start.

import 'dart:async';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/nodes/node_aiui_graph.dart';
import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/presentation/voice_chat_page.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:aiset_core/aiset_core.dart' show AisetMemoryStorage;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'qwen_fakes.dart';
import 'server/fake_server_http.dart';
import 'sound_device_fakes.dart';
import 'voice_graph_qwen_fixture.dart';

const String _localConfig = '''
{ schema_version: 1, server: { endpoint: "" } }
''';

const String _serverFullConfig = '''
{ schema_version: 1,
  server: { endpoint: "https://server.test" },
  nodes: {
    aiui_graph: { outputs: ["sound_device", "screen_chat"] },
    sound_device: { outputs: ["aiui_graph"] },
    screen_chat: { outputs: ["aiui_graph"] } } }
''';

final class _FakeGraphSession implements AiuisrvSession {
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
    if (!_events.isClosed) await _events.close();
  }

  void serverSend(Packet packet) {
    if (!_events.isClosed) _events.add(packet);
  }
}

final class _FakeGraphTransport implements AiuisrvTransport {
  final List<_FakeGraphSession> sessions = <_FakeGraphSession>[];

  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) async {
    final session = _FakeGraphSession();
    sessions.add(session);
    return session;
  }
}

Future<(AiuiRuntime, FakeQwenServer, FakePlatformAudioBackend)>
_bootstrapLocal() async {
  final audio = FakePlatformAudioBackend(
    captureFormat: PcmFormat(sampleRate: 16000),
    playbackFormat: PcmFormat(sampleRate: 16000),
  );
  final server = FakeQwenServer();
  final runtime = await bootstrapAiui(
    appConfigOptions: AppConfigBootstrapOptions.memory(
      memoryStorage: AisetMemoryStorage(initialText: _localConfig),
    ),
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    qwenConfig: QwenConfig(workspaceId: 'ws-test'),
    qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
    qwenTransportFactory: server.create,
    qwenUseWebProxy: false,
    secrets: MapSecretsProvider(<String, String>{
      SecretNames.dashscopeApiKey: 'test-key',
    }),
    platformAudioBackend: audio,
    voiceGraphJson5: directQwenVoiceGraphJson5,
  );
  return (runtime, server, audio);
}

Future<(AiuiRuntime, _FakeGraphTransport, FakePlatformAudioBackend)>
_bootstrapServer() async {
  final audio = FakePlatformAudioBackend(
    captureFormat: PcmFormat(sampleRate: 16000),
    playbackFormat: PcmFormat(sampleRate: 16000),
  );
  final transport = _FakeGraphTransport();
  final runtime = await bootstrapAiui(
    appConfigOptions: AppConfigBootstrapOptions.memory(
      memoryStorage: AisetMemoryStorage(initialText: _serverFullConfig),
    ),
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    secrets: MapSecretsProvider(<String, String>{
      SecretNames.serverApiToken: 'test-token',
    }),
    httpClient: FakeHttpClient(
      (_) => errorResponse('OFFLINE', 'offline test server', status: 503),
    ),
    platformAudioBackend: audio,
    aiuiGraphTransport: transport,
  );
  return (runtime, transport, audio);
}

Future<ServerStatsController> _stats() async {
  final controller = ServerStatsController(
    origin: Uri.parse('https://server.test'),
    apiToken: 'test-token',
    httpClient: FakeHttpClient((request) {
      return switch (request.url.path) {
        '/info' => jsonResponse(sampleInfo),
        '/api/v1/account' => jsonResponse(sampleAccount),
        _ => jsonResponse(sampleLedger),
      };
    }),
  );
  await controller.refresh();
  return controller;
}

Future<void> _pumpVoice(
  WidgetTester tester,
  AiuiRuntime runtime,
  ServerStatsController stats, {
  required bool serverGraphMode,
}) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final voice = runtime.voiceGraph!;
  await tester.pumpWidget(
    MaterialApp(
      home: VoiceChatPage(
        router: voice.router,
        chat: voice.chat,
        sound: voice.sound,
        model: voice.model,
        aiuiGraph: voice.aiuiGraph,
        serverStats: stats,
        appConfig: runtime.appConfig,
        serverGraphMode: serverGraphMode,
        serverConfigured: true,
        workingMode: AiuiWorkingMode.serverFull,
        maxWidthPx: 1200,
        widthPercent: 100,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition,
) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

Future<void> _sendText(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('chat-input')), text);
  await tester.tap(find.byKey(const Key('chat-send')));
  await tester.pump();
}

void _disposeAfterTest(
  WidgetTester tester,
  AiuiRuntime runtime,
  FakePlatformAudioBackend audio, {
  bool disposeRuntime = true,
}) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    if (disposeRuntime) {
      await tester.runAsync(runtime.dispose);
    }
    await audio.dispose();
  });
}

void main() {
  testWidgets('local model text error close stops an in-flight mic start', (
    tester,
  ) async {
    final (runtime, server, audio) = await _bootstrapLocal();
    final stats = await _stats();
    addTearDown(stats.dispose);
    _disposeAfterTest(tester, runtime, audio, disposeRuntime: false);
    final gate = Completer<void>();
    audio.startGate = gate;
    await _pumpVoice(tester, runtime, stats, serverGraphMode: false);
    await _sendText(tester, 'hello');
    await _pumpUntil(
      tester,
      () => server.transports.any((t) => t.connected && t.sent.isNotEmpty),
    );
    server.last.serverSend(<String, Object?>{
      'type': 'session.created',
      'event_id': 'evt_created',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    server.last.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    final model = runtime.voiceGraph!.model!;
    await _pumpUntil(
      tester,
      () =>
          model.connectionState == QwenConnectionState.connected &&
          audio.startCaptureCalls == 1,
    );

    // The server closes the session while capture opening is still in flight.
    server.last.serverDone();
    await _pumpUntil(
      tester,
      () =>
          model.connectionState == QwenConnectionState.error &&
          audio.stopCaptureCalls >= 1,
    );
    gate.complete();
    await tester.pump();
    await _pumpUntil(tester, () => !audio.captureStarted);
    expect(audio.captureStarted, isFalse);
  });

  testWidgets('server graph text fatal error stops an in-flight mic start', (
    tester,
  ) async {
    final (runtime, transport, audio) = await _bootstrapServer();
    final stats = await _stats();
    addTearDown(stats.dispose);
    _disposeAfterTest(tester, runtime, audio, disposeRuntime: false);
    final gate = Completer<void>();
    audio.startGate = gate;

    await _pumpVoice(tester, runtime, stats, serverGraphMode: true);
    await _sendText(tester, 'hello');
    final graph = runtime.voiceGraph!.aiuiGraph!;
    await _pumpUntil(
      tester,
      () =>
          graph.connectionState == AiuiGraphConnectionState.connected &&
          audio.startCaptureCalls == 1 &&
          transport.sessions.isNotEmpty,
    );

    transport.sessions.single.serverSend(
      EventPacket(
        sid: 's1',
        ttl: 8,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'server',
        kind: EventKinds.sessionError,
        payload: const <String, Object?>{
          'code': 'insufficient_balance',
          'message': 'The balance is empty.',
          'fatal': true,
        },
      ),
    );
    await _pumpUntil(
      tester,
      () =>
          graph.connectionState == AiuiGraphConnectionState.error &&
          audio.stopCaptureCalls >= 1,
    );
    gate.complete();
    await tester.pump();
    await _pumpUntil(tester, () => !audio.captureStarted);
    expect(audio.captureStarted, isFalse);
  });

  testWidgets('local model hang-up stops the microphone', (tester) async {
    final (runtime, server, audio) = await _bootstrapLocal();
    final stats = await _stats();
    addTearDown(stats.dispose);
    _disposeAfterTest(tester, runtime, audio);

    await _pumpVoice(tester, runtime, stats, serverGraphMode: false);
    await _sendText(tester, 'hello');
    await _pumpUntil(
      tester,
      () => server.transports.any((t) => t.connected && t.sent.isNotEmpty),
    );
    server.last.serverSend(<String, Object?>{
      'type': 'session.created',
      'event_id': 'evt_created',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    server.last.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    final model = runtime.voiceGraph!.model!;
    await _pumpUntil(
      tester,
      () =>
          model.connectionState == QwenConnectionState.connected &&
          audio.captureStarted,
    );

    await tester.tap(find.byKey(const Key('voice-hang-up')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await _pumpUntil(
      tester,
      () =>
          model.connectionState == QwenConnectionState.disconnected &&
          !audio.captureStarted,
    );
    expect(audio.captureStarted, isFalse);
    expect(audio.stopCaptureCalls, greaterThan(0));
  });

  testWidgets('server graph hang-up stops the microphone', (tester) async {
    final (runtime, transport, audio) = await _bootstrapServer();
    final stats = await _stats();
    addTearDown(stats.dispose);
    _disposeAfterTest(tester, runtime, audio);

    await _pumpVoice(tester, runtime, stats, serverGraphMode: true);
    await _sendText(tester, 'hello');
    final graph = runtime.voiceGraph!.aiuiGraph!;
    await _pumpUntil(
      tester,
      () =>
          graph.connectionState == AiuiGraphConnectionState.connected &&
          audio.captureStarted &&
          transport.sessions.isNotEmpty,
    );

    await tester.tap(find.byKey(const Key('voice-hang-up')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await _pumpUntil(
      tester,
      () =>
          graph.connectionState == AiuiGraphConnectionState.disconnected &&
          !audio.captureStarted &&
          transport.sessions.single.closed,
    );
    expect(audio.captureStarted, isFalse);
    expect(audio.stopCaptureCalls, greaterThan(0));
  });
}
