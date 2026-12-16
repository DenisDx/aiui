// MCP standard-panel visibility in the voice workspace.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/presentation/voice_chat_page.dart';
import 'package:aiui/server/mcp_status_controller.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'qwen_fakes.dart' show FakeQwenServer;
import 'server/fake_server_http.dart';
import 'sound_device_fakes.dart';
import 'voice_graph_qwen_fixture.dart';

Future<(AiuiRuntime, FakeQwenServer, FakePlatformAudioBackend)>
_bootstrap() async {
  final audio = FakePlatformAudioBackend(
    captureFormat: PcmFormat(sampleRate: 16000),
    playbackFormat: PcmFormat(sampleRate: 16000),
  );
  final server = FakeQwenServer();
  final runtime = await bootstrapAiui(
    appConfigOptions: const AppConfigBootstrapOptions.memory(),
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

Future<McpStatusController> _mcpStatus(List<String> names) async {
  final controller = McpStatusController(
    resolveOrigin: () => Uri.parse('https://server.test'),
    resolveApiToken: () => 'test-token',
    httpClient: FakeHttpClient((_) {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'servers': <Object?>[
          for (final name in names)
            <String, Object?>{
              'name': name,
              'label': null,
              'address': null,
              'status': 'connected',
              'error': null,
            },
        ],
      });
    }),
  );
  await controller.refresh();
  return controller;
}

Future<void> _pumpVoice(
  WidgetTester tester,
  AiuiRuntime runtime,
  ServerStatsController stats,
  McpStatusController mcpStatus,
) async {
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
        mcpStatus: mcpStatus,
        appConfig: runtime.appConfig,
        serverGraphMode: false,
        serverConfigured: true,
        workingMode: AiuiWorkingMode.offline,
        maxWidthPx: 1000,
        widthPercent: 100,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('internal-only MCP sources hide the MCP standard panel', (
    tester,
  ) async {
    final (runtime, _, audio) = await _bootstrap();
    final stats = await _stats();
    final mcp = await _mcpStatus(const <String>['internal']);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(runtime.dispose);
      await audio.dispose();
      stats.dispose();
      mcp.dispose();
    });

    await _pumpVoice(tester, runtime, stats, mcp);

    expect(find.byKey(const Key('panel-mcp')), findsNothing);
  });

  testWidgets('a non-internal MCP source shows the MCP standard panel', (
    tester,
  ) async {
    final (runtime, _, audio) = await _bootstrap();
    final stats = await _stats();
    final mcp = await _mcpStatus(const <String>['internal', 'xiaozhi']);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(runtime.dispose);
      await audio.dispose();
      stats.dispose();
      mcp.dispose();
    });

    await _pumpVoice(tester, runtime, stats, mcp);

    expect(find.byKey(const Key('panel-mcp')), findsOneWidget);
  });
}
