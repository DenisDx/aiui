/// The shell switches to the live voice page only when the production graph was
/// built, and the microphone starts only from the explicit control.
library;

import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/main.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/presentation/chat_demo.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'local_sound_fakes.dart' show FakePlatformAudioBackend;
import 'qwen_fakes.dart' show FakeQwenServer;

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
      // connection begins with the first captured frame.
      expect(find.text('Model disconnected'), findsOneWidget);

      // The same toggle stops capture through the node's stop seam. The stop
      // chain crosses a stream-subscription cancel, so pump until it settles.
      await tester.tap(find.byKey(const Key('chat-start-voice')));
      for (var attempt = 0; attempt < 20 && audio.captureStarted; attempt++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(audio.captureStarted, isFalse);
      expect(audio.stopCaptureCalls, greaterThan(0));
    },
  );

  testWidgets('the shell keeps the prepared demo without a voice graph', (
    tester,
  ) async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
    );
    addTearDown(runtime.dispose);

    expect(runtime.voiceGraph, isNull);
    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPreparedDemoPage), findsOneWidget);
    expect(find.byKey(const Key('chat-start-voice')), findsNothing);
  });
}
