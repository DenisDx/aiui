// Header balance tag and handset/duration on the voice workspace.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/qwen/qwen_ws_transport.dart';
import 'package:aiui/presentation/theme/aiui_tokens.dart';
import 'package:aiui/presentation/voice_chat_page.dart';
import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart' show AisetMemoryStorage;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'qwen_fakes.dart' show FakeQwenServer;
import 'server/fake_server_http.dart';
import 'sound_device_fakes.dart' show FakePlatformAudioBackend;
import 'voice_graph_qwen_fixture.dart';

const String _baseConfig = '''
{ schema_version: 1, server: { endpoint: "" } }
''';

const String _serverCodexConfig = '''
{ schema_version: 1, server: { endpoint: "" },
  server_config: { revision: "rev-1",
    selection: { codex_id: "assistant_default" },
    codices: { "assistant_2": {
      version: 1, description: "Second codex", system_instructions: "x" } } } }
''';

/// A fake config + codex-switch server that stores the uploaded config.
FakeHttpClient _codexServerHttp() {
  var stored = <String, Object?>{};
  var revision = 'rev-1';
  return FakeHttpClient((request) {
    if (request.method == 'POST' &&
        request.url.path == '/api/v1/graph/use_codex') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'codex_id': 'assistant_2',
        'description': 'Second codex',
        'switched': true,
        'pass_context': true,
        'sessions_switched': 1,
      });
    }
    if (request.method == 'PUT' && request.url.path == '/api/v1/config') {
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      stored = (body['config'] as Map).cast<String, Object?>();
      revision = 'rev-2';
      return jsonResponse(<String, Object?>{
        'ok': true,
        'revision': revision,
        'updated_at': 1,
      });
    }
    return jsonResponse(<String, Object?>{
      'ok': true,
      'config': stored,
      'revision': revision,
      'updated_at': 1,
    });
  });
}

Future<(AiuiRuntime, FakeQwenServer, FakePlatformAudioBackend)> _bootstrap({
  String initialText = _baseConfig,
}) async {
  final audio = FakePlatformAudioBackend(
    captureFormat: PcmFormat(sampleRate: 16000),
    playbackFormat: PcmFormat(sampleRate: 16000),
  );
  final server = FakeQwenServer();
  final runtime = await bootstrapAiui(
    appConfigOptions: AppConfigBootstrapOptions.memory(
      memoryStorage: AisetMemoryStorage(initialText: initialText),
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

/// A loaded server-stats controller with [balanceMicro] and an optional
/// server-published low-balance threshold.
Future<ServerStatsController> _stats(
  int balanceMicro, {
  int? serverThreshold,
  String? apiToken = 'test-token',
}) async {
  final info = <String, Object?>{
    ...sampleInfo,
    'limits': <String, Object?>{
      'low_balance_threshold_micro': ?serverThreshold,
    },
  };
  final account = <String, Object?>{
    ...sampleAccount,
    'balance': '0',
    'balance_micro': '$balanceMicro',
  };
  final controller = ServerStatsController(
    origin: Uri.parse('https://server.test'),
    apiToken: apiToken,
    httpClient: FakeHttpClient((request) {
      return switch (request.url.path) {
        '/info' => jsonResponse(info),
        '/api/v1/account' => jsonResponse(account),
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
  bool serverGraphMode = true,
  bool serverConfigured = true,
  AiuiWorkingMode workingMode = AiuiWorkingMode.serverFull,
  ServerConfigSync? serverConfigSync,
}) async {
  tester.view.physicalSize = const Size(1000, 800);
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
        serverConfigured: serverConfigured,
        workingMode: workingMode,
        serverConfigSync: serverConfigSync,
        maxWidthPx: 1000,
        widthPercent: 100,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mixed mode without a token shows only finish setup', (
    tester,
  ) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(600000, apiToken: null);
    addTearDown(stats.dispose);

    await _pumpVoice(
      tester,
      runtime,
      stats,
      workingMode: AiuiWorkingMode.localModelServer,
    );

    expect(find.byKey(const Key('panel-finish_setup')), findsOneWidget);
    expect(find.byKey(const Key('panel-chat')), findsNothing);
    expect(find.byKey(const Key('panel-record')), findsNothing);
    expect(find.byKey(const Key('panel-tokens_turn')), findsNothing);
    expect(find.byKey(const Key('panel-server')), findsNothing);
  });

  testWidgets('a low balance shows the yellow header tag', (tester) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(100000, serverThreshold: 500000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    expect(find.byKey(const Key('header-balance-banner')), findsOneWidget);
    expect(find.text('Low balance'), findsOneWidget);
  });

  testWidgets('a zero balance shows the empty tag', (tester) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(0, serverThreshold: 500000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    expect(find.byKey(const Key('header-balance-banner')), findsOneWidget);
    expect(find.text('Balance empty'), findsOneWidget);
  });

  testWidgets('a healthy balance has no tag', (tester) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(600000, serverThreshold: 500000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    expect(find.byKey(const Key('header-balance-banner')), findsNothing);
  });

  testWidgets('the tag is gated on server graph mode', (tester) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(100000, serverThreshold: 500000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats, serverGraphMode: false);

    expect(find.byKey(const Key('header-balance-banner')), findsNothing);
  });

  testWidgets('the client threshold override wins over the server value', (
    tester,
  ) async {
    final (runtime, _, _) = await _bootstrap(
      initialText: '''
{ schema_version: 1,
  server: { endpoint: "", low_balance_threshold_micro: 50000 } }
''',
    );
    addTearDown(runtime.dispose);
    final stats = await _stats(100000, serverThreshold: 500000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    expect(find.byKey(const Key('header-balance-banner')), findsNothing);
  });

  testWidgets('the handset is gray when the server is not configured', (
    tester,
  ) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(600000);
    addTearDown(stats.dispose);

    await _pumpVoice(
      tester,
      runtime,
      stats,
      serverGraphMode: true,
      serverConfigured: false,
    );

    final button = tester.widget<IconButton>(
      find.byKey(const Key('header-call')),
    );
    expect(button.onPressed, isNull);
    expect(find.byIcon(Icons.call), findsWidgets);
    expect(find.byKey(const Key('header-session-duration')), findsNothing);
  });

  testWidgets('the handset is green before the session connects', (
    tester,
  ) async {
    final (runtime, _, _) = await _bootstrap();
    addTearDown(runtime.dispose);
    final stats = await _stats(600000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    final context = tester.element(find.byKey(const Key('header-call')));
    final tokens = AiuiTokens.of(context);
    final icon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('header-call')),
        matching: find.byIcon(Icons.call),
      ),
    );
    expect(icon.color, tokens.palette.success);
    expect(find.byKey(const Key('header-session-duration')), findsNothing);
    final button = tester.widget<IconButton>(
      find.byKey(const Key('header-call')),
    );
    expect(button.iconSize, greaterThan(24));
    expect(find.byKey(const Key('header-connect-label')), findsOneWidget);
    final label = tester.widget<Text>(
      find.byKey(const Key('header-connect-label')),
    );
    expect(label.data, 'Connect');
    expect(label.style?.color, tokens.palette.success);
    expect(label.style?.fontSize, 10);
  });

  testWidgets('connecting shows a red handset and the session duration', (
    tester,
  ) async {
    final (runtime, server, audio) = await _bootstrap();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await runtime.dispose();
      await audio.dispose();
    });
    final stats = await _stats(600000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    await tester.tap(find.byKey(const Key('chat-start-voice')));
    await tester.pumpAndSettle();
    audio.captureTone(sampleCount: 320);
    for (var attempt = 0; attempt < 100; attempt++) {
      if (server.transports.isNotEmpty && server.last.connected) break;
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(server.transports, isNotEmpty);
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
    for (var attempt = 0; attempt < 100; attempt++) {
      if (find
              .byKey(const Key('header-session-duration'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const Key('recording-session-duration'))
              .evaluate()
              .isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump();

    expect(find.byKey(const Key('header-call')), findsOneWidget);
    expect(find.byKey(const Key('header-session-duration')), findsOneWidget);
    expect(find.byKey(const Key('recording-session-duration')), findsOneWidget);
    expect(find.text('00:00'), findsWidgets);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:01'), findsWidgets);

    await tester.tap(find.byKey(const Key('header-call')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    final headerCall = find.descendant(
      of: find.byKey(const Key('header-call')),
      matching: find.byIcon(Icons.call),
    );
    for (var attempt = 0; attempt < 100; attempt++) {
      if (headerCall.evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(headerCall, findsOneWidget);
    expect(find.byKey(const Key('header-session-duration')), findsNothing);
  });

  testWidgets('selecting a codex persists it for the next session', (
    tester,
  ) async {
    final (runtime, _, _) = await _bootstrap(initialText: _serverCodexConfig);
    addTearDown(runtime.dispose);
    final stats = await _stats(600000);
    addTearDown(stats.dispose);
    final http = _codexServerHttp();
    final sync = ServerConfigSync(
      store: runtime.appConfig.serverConfigStore,
      resolveOrigin: () => Uri.parse('https://server.test'),
      resolveApiToken: () => 'test-token',
      httpClient: http,
    );
    addTearDown(sync.dispose);

    Map<String, Object?> selection() =>
        (runtime.appConfig.serverConfigContent['selection'] as Map)
            .cast<String, Object?>();
    expect(selection()['codex_id'], 'assistant_default');
    await _pumpVoice(tester, runtime, stats, serverConfigSync: sync);

    await tester.tap(find.byKey(const Key('chat-codex')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckedPopupMenuItem<String>>(
            find.widgetWithText(
              CheckedPopupMenuItem<String>,
              'assistant_2 — Second codex',
            ),
          )
          .checked,
      isFalse,
    );
    await tester.tap(
      find.text('assistant_2 — Second codex'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    // No live session: the new default is only stored for the next handshake.
    expect(selection()['codex_id'], 'assistant_2');
    expect(find.text('Codex switched.'), findsOneWidget);
    expect(http.requests.map((request) => request.method), <String>[
      'PUT',
      'GET',
    ]);
    expect(
      http.requests.any(
        (request) => request.url.path == '/api/v1/graph/use_codex',
      ),
      isFalse,
    );
  });

  testWidgets('a live session also switches the server codex', (tester) async {
    final (runtime, server, audio) = await _bootstrap(
      initialText: _serverCodexConfig,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await runtime.dispose();
      await audio.dispose();
    });
    final stats = await _stats(600000);
    addTearDown(stats.dispose);
    final http = _codexServerHttp();
    final sync = ServerConfigSync(
      store: runtime.appConfig.serverConfigStore,
      resolveOrigin: () => Uri.parse('https://server.test'),
      resolveApiToken: () => 'test-token',
      httpClient: http,
    );
    addTearDown(sync.dispose);

    await _pumpVoice(tester, runtime, stats, serverConfigSync: sync);
    await tester.tap(find.byKey(const Key('chat-start-voice')));
    await tester.pumpAndSettle();
    audio.captureTone(sampleCount: 320);
    for (var attempt = 0; attempt < 100; attempt++) {
      if (server.transports.isNotEmpty && server.last.connected) break;
      await tester.pump(const Duration(milliseconds: 10));
    }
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
    for (var attempt = 0; attempt < 100; attempt++) {
      if (find
          .byKey(const Key('header-session-duration'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump();

    await tester.tap(find.byKey(const Key('chat-codex')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.text('assistant_2 — Second codex'),
      warnIfMissed: false,
    );
    // A live session runs a periodic duration timer, so the tree never settles;
    // pump until the async persist + switch complete.
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (find.text('Codex switched.').evaluate().isNotEmpty) break;
    }

    expect(find.text('Codex switched.'), findsOneWidget);
    expect(
      http.requests.any(
        (request) =>
            request.method == 'POST' &&
            request.url.path == '/api/v1/graph/use_codex',
      ),
      isTrue,
    );
    expect(
      http.requests
          .firstWhere((request) => request.method == 'POST')
          .headers['Authorization'],
      'Bearer test-token',
    );

    // Hang up so the teardown does not await a live capture.
    await tester.tap(find.byKey(const Key('header-call')));
    for (var attempt = 0; attempt < 100; attempt++) {
      if (find.byIcon(Icons.call).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 10));
    }
  });

  testWidgets('a failed connect leaves the microphone off', (tester) async {
    final (runtime, server, audio) = await _bootstrap();
    // No `runtime.dispose()` here: a failed connect leaves the model node's
    // `_initFuture` set, and awaiting it in the fake-async teardown stalls
    // `dispose()` (a clean hang-up clears it, but a failed connect does not).
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await audio.dispose();
    });
    final stats = await _stats(600000);
    addTearDown(stats.dispose);

    await _pumpVoice(tester, runtime, stats);

    // The next two connect attempts fail (the initial attempt and its retry).
    server.connectErrors.addAll(<Object>[
      const QwenWsTransportException('the WebSocket connection failed'),
      const QwenWsTransportException('the WebSocket connection failed'),
    ]);

    final model = runtime.voiceGraph!.model!;
    await tester.tap(find.byKey(const Key('header-call')));
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (model.connectionState == QwenConnectionState.error) break;
    }
    await tester.pump();

    expect(model.connectionState, QwenConnectionState.error);
    // The failed reconnect must not open the microphone.
    expect(audio.startCaptureCalls, 0);
    expect(audio.captureStarted, isFalse);
  });
}
