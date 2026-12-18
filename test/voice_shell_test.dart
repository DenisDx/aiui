/// The shell switches to the live voice page only when the production graph was
/// built, and the microphone starts only from the explicit control.
library;

import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/presentation/chat_demo.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart'
    show AisetMemoryStorage, AisetOperation, AisetOperationKind;
// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart' show referenceWords;
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';
import 'sound_device_fakes.dart' show FakePlatformAudioBackend;
import 'qwen_fakes.dart' show FakeQwenServer;

/// A stored recovery key suppresses the onboarding start screen.
Future<RecoveryKeyStore> _seededStore() async {
  final store = RecoveryKeyStore(FakeRecoveryKeyBackend());
  await store.save(referenceWords);
  return store;
}

/// A stored default panel layout so the one-time initial collapse is skipped.
const String _persistedPanelLayout = '''
{ schema_version: 1,
  ui: { panels: { order: ["record", "tokens_turn", "tokens_total", "server"],
                    hidden: [] } } }
''';

/// Initial layout with all collapsible panels seen except `server`, so its
/// first appearance settles the panel set and triggers the initial collapse.
const String _settlingPanelLayout = '''
{ schema_version: 1,
  ui: { panels: { seen: ["tokens_turn", "tokens_total", "mcp", "record",
                         "balance"] } } }
''';

/// Offline account transport so startup login/sync never reaches the network.
FakeHttpClient _offlineHttp() => FakeHttpClient(
  (_) => errorResponse('OFFLINE', 'offline test server', status: 503),
);

MapSecretsProvider _secrets({required bool dashscope}) =>
    MapSecretsProvider(<String, String>{
      SecretNames.serverApiToken: 'test-token',
      if (dashscope) SecretNames.dashscopeApiKey: 'test-key',
    });

void main() {
  testWidgets(
    'the shell shows the live page and starts the microphone only on request',
    (tester) async {
      final audio = FakePlatformAudioBackend(
        captureFormat: PcmFormat(sampleRate: 16000),
        playbackFormat: PcmFormat(sampleRate: 16000),
      );
      final server = FakeQwenServer();
      final source = File('assets/voice_graph.json5').readAsStringSync();
      final store = await _seededStore();
      final runtime = await bootstrapAiui(
        appConfigOptions: AppConfigBootstrapOptions.memory(
          memoryStorage: AisetMemoryStorage(initialText: _persistedPanelLayout),
        ),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        qwenConfig: QwenConfig(workspaceId: 'ws-test'),
        qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
        qwenTransportFactory: server.create,
        qwenUseWebProxy: false,
        secrets: _secrets(dashscope: true),
        recoveryKeyStore: store,
        httpClient: _offlineHttp(),
        platformAudioBackend: audio,
        voiceGraphJson5: source,
      );
      addTearDown(() async {
        await runtime.dispose();
        await audio.dispose();
      });

      expect(runtime.voiceGraph, isNotNull);

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();

      expect(find.byType(ChatPreparedDemoPage), findsNothing);
      expect(find.byKey(const Key('chat-start-voice')), findsOneWidget);
      expect(audio.captureStarted, isFalse);

      await tester.tap(find.byKey(const Key('chat-start-voice')));
      await tester.pumpAndSettle();
      expect(audio.captureStarted, isTrue);

      // Merely starting the microphone does not open a model session; the
      // connection begins with the first captured frame. Both the recording
      // panel and the server panel report the shared connection state.
      expect(find.text('Model disconnected'), findsWidgets);

      // The same toggle stops capture through the node's stop seam. The stop
      // chain crosses a stream-subscription cancel, so pump until it settles.
      await tester.tap(find.byKey(const Key('chat-start-voice')));
      for (var attempt = 0; attempt < 20 && audio.captureStarted; attempt++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(audio.captureStarted, isFalse);
      expect(audio.stopCaptureCalls, greaterThan(0));

      // Hiding a panel shows the reopen control immediately; the layout save
      // is debounced and persists `ui.panels.hidden`/order after about 1 s.
      await tester.tap(find.byKey(const Key('panel-hide-tokens_turn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel-tokens_turn')), findsNothing);
      expect(find.byKey(const Key('panel-show-tokens_turn')), findsOneWidget);
      expect(runtime.appConfig.values.uiHiddenPanels, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(runtime.appConfig.values.uiHiddenPanels, contains('tokens_turn'));
      final order = runtime.appConfig.values.uiPanelOrder;
      expect(order, <String>[
        'record',
        'tokens_turn',
        'tokens_total',
        'server',
      ]);
      // The default endpoint is configured, so no setup prompt is registered.
      expect(order, isNot(contains('server_config')));

      await tester.tap(find.byKey(const Key('panel-show-tokens_turn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel-tokens_turn')), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(runtime.appConfig.values.uiHiddenPanels, isEmpty);
    },
  );

  testWidgets('the shell shows the panel workspace without a voice graph', (
    tester,
  ) async {
    final store = await _seededStore();
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      recoveryKeyStore: store,
      httpClient: _offlineHttp(),
      secrets: _secrets(dashscope: false),
      voiceGraphJson5: 'not a graph',
    );
    addTearDown(runtime.dispose);

    expect(runtime.voiceGraph, isNull);
    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPreparedDemoPage), findsNothing);
    expect(find.byKey(const Key('panel-server')), findsOneWidget);
    // The non-voice workspace never registers the conversation panel.
    expect(find.byKey(const Key('panel-chat')), findsNothing);
    expect(find.byKey(const Key('chat-start-voice')), findsNothing);
  });

  testWidgets('the main workspace is a single column on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final runtime = await bootstrapAiui(
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(initialText: _settlingPanelLayout),
      ),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      qwenConfig: QwenConfig(workspaceId: 'ws-test'),
      qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
      qwenTransportFactory: FakeQwenServer().create,
      qwenUseWebProxy: false,
      secrets: _secrets(dashscope: true),
      recoveryKeyStore: await _seededStore(),
      httpClient: _offlineHttp(),
      platformAudioBackend: FakePlatformAudioBackend(
        captureFormat: PcmFormat(sampleRate: 16000),
        playbackFormat: PcmFormat(sampleRate: 16000),
      ),
      voiceGraphJson5: File('assets/voice_graph.json5').readAsStringSync(),
    );
    addTearDown(runtime.dispose);
    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();

    // The initial small layout collapses collapsible panels in order until
    // the grid fits under half the height: tokens_turn, tokens_total, record.
    expect(find.byKey(const Key('panel-record')), findsNothing);
    expect(find.byKey(const Key('panel-tokens_turn')), findsNothing);
    expect(find.byKey(const Key('panel-tokens_total')), findsNothing);
    expect(find.byKey(const Key('panel-show-tokens_turn')), findsOneWidget);
    expect(find.byKey(const Key('panel-server')), findsOneWidget);
    expect(find.byKey(const Key('panel-chat')), findsOneWidget);
    final server = tester.getRect(find.byKey(const Key('panel-server')));
    // The single column keeps the uniform gap / 2 outer margin (gap 8).
    expect(server.width, closeTo(360 - 8, 1));
    // The chat fills the rest below the hidden row, the remaining grid row,
    // and the reserved grid/conversation gap.
    final chat = tester.getRect(find.byKey(const Key('panel-chat')));
    expect(chat.height, closeTo((720 - 56 - 8) - (44 + 180 + 8), 1));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.uiHiddenPanels, <String>[
      'tokens_turn',
      'tokens_total',
      'record',
    ]);
    expect(runtime.appConfig.values.uiSeenPanels, contains('server'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the debug flag adds a pinned, resizable debug panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      qwenConfig: QwenConfig(workspaceId: 'ws-test'),
      qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
      qwenTransportFactory: FakeQwenServer().create,
      qwenUseWebProxy: false,
      secrets: _secrets(dashscope: true),
      recoveryKeyStore: await _seededStore(),
      httpClient: _offlineHttp(),
      platformAudioBackend: FakePlatformAudioBackend(
        captureFormat: PcmFormat(sampleRate: 16000),
        playbackFormat: PcmFormat(sampleRate: 16000),
      ),
      voiceGraphJson5: File('assets/voice_graph.json5').readAsStringSync(),
    );
    addTearDown(runtime.dispose);
    final controller = runtime.appConfig.controller!;
    await controller.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/diagnostics/model_events_log',
        valueText: 'true',
      ),
    );
    await controller.editor.applyPending();
    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('panel-debug')), findsOneWidget);
    expect(find.byKey(const Key('model-event-filter')), findsOneWidget);
    final debug = tester.getRect(find.byKey(const Key('panel-debug')));
    expect(debug.width, closeTo(1000 - 8, 1));
    expect(
      debug.top,
      lessThan(tester.getTopLeft(find.byKey(const Key('panel-record'))).dy),
    );

    await tester.drag(
      find.byKey(const Key('panel-resize-debug')),
      const Offset(0, 40),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('panel-debug'))).height,
      greaterThan(debug.height),
    );
    // A manual resize is persisted through the one AppConfig after the
    // debounced save settles.
    expect(runtime.appConfig.values.uiPanelTopHeight, isNull);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(
      runtime.appConfig.values.uiPanelTopHeight,
      greaterThan(debug.height),
    );

    await tester.tap(find.byKey(const Key('panel-hide-debug')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-debug')), findsNothing);
    expect(find.byKey(const Key('panel-show-debug')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
