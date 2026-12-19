import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/main.dart';
import 'package:aiui/presentation/diarization/speaker_recognition_screen.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AiuiRuntime> _bootstrap({
  required bool enabled,
  bool serverEnabled = false,
}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  // Avoid loading the bundled graph asset through rootBundle between tests.
  voiceGraphJson5: 'not a graph',
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, diarization: { enabled: $enabled, voices: [] }, '
          'server_config: { voice_recognition: { enabled: $serverEnabled } } }',
    ),
  ),
);

void _dispose(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pumpApp(WidgetTester tester, AiuiRuntime runtime) async {
  tester.view.physicalSize = const Size(1000, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(AiuiApp(runtime: runtime));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the speaker recognition menu entry is hidden when disabled', (
    tester,
  ) async {
    final runtime = await _bootstrap(enabled: false);
    _dispose(tester, runtime);
    await _pumpApp(tester, runtime);

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aiui-menu-mcp')), findsOneWidget);
    expect(find.byKey(const Key('aiui-menu-speakers')), findsNothing);
  });

  testWidgets('the menu entry shows when the server toggle is on', (
    tester,
  ) async {
    final runtime = await _bootstrap(enabled: false, serverEnabled: true);
    _dispose(tester, runtime);
    await _pumpApp(tester, runtime);

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aiui-menu-speakers')), findsOneWidget);
  });

  testWidgets('the speaker recognition menu entry opens the screen', (
    tester,
  ) async {
    final runtime = await _bootstrap(enabled: true);
    _dispose(tester, runtime);
    await _pumpApp(tester, runtime);

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aiui-menu-speakers')), findsOneWidget);
    await tester.tap(find.byKey(const Key('aiui-menu-speakers')));
    await tester.pumpAndSettle();
    expect(find.byType(SpeakerRecognitionScreen), findsOneWidget);
  });
  testWidgets('the speakers menu entry appears after restoring a config', (
    tester,
  ) async {
    final runtime = await _bootstrap(enabled: false);
    _dispose(tester, runtime);
    await _pumpApp(tester, runtime);
    expect(runtime.appConfig.values.diarizationEnabled, isFalse);
    expect(
      runtime.appConfig.serverConfigContent['voice_recognition'],
      isNotNull,
    );

    final result = await runtime.appConfig.controller!.loadText(
      '{ schema_version: 1, diarization: { enabled: false, voices: [] }, '
      'server_config: { voice_recognition: { enabled: true } }, revision: 2 }',
    );
    expect(result.stored, isTrue);
    await tester.pumpAndSettle();
    expect(
      runtime.appConfig.serverConfigContent['voice_recognition'],
      isNotNull,
    );

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aiui-menu-speakers')), findsOneWidget);
  });
}
