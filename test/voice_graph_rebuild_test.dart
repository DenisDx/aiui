/// Settings-driven voice-graph rebuild.
///
/// Closing Settings after a graph-relevant edit (the `nodes` branch or the Qwen
/// provider) must swap a freshly built graph into the shell; an unchanged visit
/// must keep the live session. The workspace follows a graph becoming
/// unavailable and available again.
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/main.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/presentation/panel_workspace.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/presentation/voice_chat_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart' show FakePlatformAudioBackend;

final String _assetGraph = File('assets/voice_graph.json5').readAsStringSync();

const String _qwenConfiguration = '''
{ schema_version: 1,
  server: { endpoint: "" },
  providers: { qwen: {
    enabled: true,
    credential_ref: "DASHSCOPE_API_KEY",
    workspace_id: "ws-test",
    region: "ap-southeast-1",
    model: "qwen3.8-omni-flash-realtime"
  } } }
''';

const String _emptyConfiguration = '''
{ schema_version: 1, server: { endpoint: "" } }
''';

Future<AiuiRuntime> _bootstrap({
  required String initialText,
  String? voiceGraphJson5,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  return bootstrapAiui(
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    braveToolsEnabled: false,
    appConfigOptions: AppConfigBootstrapOptions.memory(memoryStorage: storage),
    secrets: MapSecretsProvider(const <String, String>{}),
    platformAudioBackend: FakePlatformAudioBackend(),
    voiceGraphJson5: voiceGraphJson5,
  );
}

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('aiui-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('aiui-menu-settings')));
  await tester.pumpAndSettle();
  expect(find.byType(SettingsScreen), findsOneWidget);
}

Future<void> _setValue(
  WidgetTester tester,
  AiuiRuntime runtime,
  String path,
  Object? value,
) async {
  final editor = runtime.appConfig.controller!.editor;
  await editor.stageOperations(<AisetOperation>[
    AisetOperation(
      kind: AisetOperationKind.set,
      path: path,
      valueText: jsonEncode(value),
    ),
  ]);
  final outcome = await editor.applyPending();
  expect(outcome.status, AisetApplyStatus.applied);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('closing Settings rebuilds the graph after a model change', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      initialText: _qwenConfiguration,
      voiceGraphJson5: _assetGraph,
    );
    _disposeAfterTest(tester, runtime);

    final before = runtime.voiceGraph;
    expect(before, isNotNull);
    expect(before!.model!.config.model, qwenDefaultModel);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    expect(find.byType(VoiceChatPage), findsOneWidget);

    await _openSettings(tester);
    // The Settings screen writes through the same shared configuration
    // pipeline the model editor uses.
    await _setValue(tester, runtime, '/providers/qwen/model', qwenLiveModel);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final after = runtime.voiceGraph;
    expect(after, isNotNull);
    expect(identical(after, before), isFalse, reason: 'a fresh graph');
    expect(after!.model!.config.model, qwenLiveModel);
    // The old node was discarded, not mutated in place.
    expect(before.model!.config.model, qwenDefaultModel);
    expect(find.byType(VoiceChatPage), findsOneWidget);
  });

  testWidgets('an unchanged Settings visit does not rebuild the graph', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      initialText: _qwenConfiguration,
      voiceGraphJson5: _assetGraph,
    );
    _disposeAfterTest(tester, runtime);

    final before = runtime.voiceGraph;
    expect(before, isNotNull);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();

    await _openSettings(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(identical(runtime.voiceGraph, before), isTrue);
  });

  testWidgets('the workspace switches when the graph disappears and returns', (
    tester,
  ) async {
    final runtime = await _bootstrap(initialText: _emptyConfiguration);
    _disposeAfterTest(tester, runtime);

    expect(runtime.voiceGraph, isNull);
    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    expect(find.byType(PanelWorkspacePage), findsOneWidget);
    expect(find.byType(VoiceChatPage), findsNothing);

    await _setValue(tester, runtime, '/nodes', <String, Object?>{
      'sound_device': <String, Object?>{
        'outputs': <String>['screen_chat'],
      },
      'screen_chat': <String, Object?>{},
    });
    await runtime.rebuildVoiceGraph();
    await tester.pumpAndSettle();
    expect(runtime.voiceGraph, isNotNull);
    expect(find.byType(VoiceChatPage), findsOneWidget);
    expect(find.byType(PanelWorkspacePage), findsNothing);

    await _setValue(tester, runtime, '/nodes', <String, Object?>{});
    await runtime.rebuildVoiceGraph();
    await tester.pumpAndSettle();
    expect(runtime.voiceGraph, isNull);
    expect(find.byType(PanelWorkspacePage), findsOneWidget);
    expect(find.byType(VoiceChatPage), findsNothing);
  });
}
