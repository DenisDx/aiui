// Sound settings VAD fields: rendering, range validation, apply pipeline and
// the sound-node parameters built by bootstrap.

import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart' show AisetMemoryStorage;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart';

Future<AiuiRuntime> _bootstrap({String? stored}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: stored == null
        ? null
        : AisetMemoryStorage(initialText: stored),
  ),
);

Future<AiuiRuntime> _bootstrapWithGraph({String? stored}) async {
  final storage = AisetMemoryStorage(
    initialText: stored ?? '{ schema_version: 1 }',
  );
  return bootstrapAiui(
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    qwenConfig: QwenConfig(workspaceId: 'ws-test'),
    qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
    secrets: MapSecretsProvider(<String, String>{
      SecretNames.dashscopeApiKey: 'test-key',
    }),
    platformAudioBackend: FakePlatformAudioBackend(),
    appConfigOptions: AppConfigBootstrapOptions.memory(memoryStorage: storage),
    voiceGraphJson5: File('assets/voice_graph.json5').readAsStringSync(),
  );
}

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

FakePlatformAudioBackend _fakeBackend() =>
    FakePlatformAudioBackend()
      ..devices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-1',
          label: 'Built-in microphone',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
        AudioDevice(
          id: 'spk-1',
          label: 'Speakers',
          kind: AudioDeviceKind.playback,
          isDefault: true,
        ),
      ];

Future<void> _pumpSettings(
  WidgetTester tester,
  AiuiRuntime runtime,
  FakePlatformAudioBackend backend, {
  SettingsMode mode = SettingsMode.advanced,
}) async {
  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        initialMode: mode,
        appConfig: runtime.appConfig,
        registry: runtime.registry,
        filePicker: runtime.configFilePicker,
        audioBackend: backend,
      ),
    ),
  );
  await tester.pumpAndSettle();
  final sound = find.text('Sound');
  await tester.ensureVisible(sound);
  await tester.pumpAndSettle();
  await tester.tap(sound);
  await tester.pumpAndSettle();
}

Future<void> _enterAndSubmit(WidgetTester tester, Key key, String text) async {
  final field = find.byKey(key);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('VAD fields are hidden in basic mode but devices stay visible', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);
    await _pumpSettings(tester, runtime, backend, mode: SettingsMode.basic);

    expect(find.byKey(const Key('sound-playback-list')), findsOneWidget);
    expect(find.byKey(const Key('sound-capture-list')), findsOneWidget);
    expect(find.byKey(const Key('settings-vad-title')), findsNothing);
    expect(find.byKey(const Key('settings-vad-help')), findsNothing);
    expect(find.byKey(const Key('settings-vad-min-speech')), findsNothing);
    expect(find.byKey(const Key('settings-vad-silence')), findsNothing);
  });

  testWidgets('the VAD section renders both fields and its help dialog', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);
    await _pumpSettings(tester, runtime, backend);

    expect(find.byKey(const Key('settings-vad-title')), findsOneWidget);
    expect(find.text('VAD'), findsOneWidget);
    expect(find.text('Minimum speech duration (ms)'), findsOneWidget);
    expect(find.text('Silence duration (ms)'), findsOneWidget);
    final minSpeech = tester.widget<TextField>(
      find.byKey(const Key('settings-vad-min-speech')),
    );
    final silence = tester.widget<TextField>(
      find.byKey(const Key('settings-vad-silence')),
    );
    expect(minSpeech.controller!.text, '200');
    expect(silence.controller!.text, '600');

    await tester.tap(find.byKey(const Key('settings-vad-help')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('help-dialog')), findsOneWidget);
    expect(find.text('About voice activity detection'), findsOneWidget);
    expect(
      find.textContaining('Minimum speech duration:'),
      findsOneWidget,
    );
    expect(find.textContaining('Silence duration:'), findsOneWidget);
    await tester.tap(find.byKey(const Key('help-dialog-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('help-dialog')), findsNothing);
  });

  testWidgets('valid values apply through the shared config pipeline', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);
    await _pumpSettings(tester, runtime, backend);

    await _enterAndSubmit(tester, const Key('settings-vad-min-speech'), '350');
    expect(runtime.appConfig.values.vadMinSpeechMs, 350);
    expect(runtime.appConfig.vadMinSpeechMs, 350);
    expect(runtime.appConfig.values.audioVad['min_speech_ms'], 350);

    await _enterAndSubmit(tester, const Key('settings-vad-silence'), '900');
    expect(runtime.appConfig.values.vadSilenceMs, 900);
    expect(runtime.appConfig.vadSilenceMs, 900);
    expect(runtime.appConfig.values.audioVad['silence_ms'], 900);
  });

  testWidgets('out-of-range values are refused and leave the value intact', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);
    await _pumpSettings(tester, runtime, backend);

    await _enterAndSubmit(tester, const Key('settings-vad-min-speech'), '19');
    expect(
      find.textContaining('The change was not stored'),
      findsOneWidget,
    );
    expect(runtime.appConfig.values.vadMinSpeechMs, 200);
    expect(runtime.appConfig.values.audioVad['min_speech_ms'], 200);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await _enterAndSubmit(tester, const Key('settings-vad-silence'), '10001');
    expect(
      find.textContaining('The change was not stored'),
      findsOneWidget,
    );
    expect(runtime.appConfig.values.vadSilenceMs, 600);
    expect(runtime.appConfig.values.audioVad['silence_ms'], 600);
  });

  test('values absent or malformed resolve to the schema defaults', () {
    final absent = AppConfigValues.fromRoot(const <String, Object?>{});
    expect(absent.vadMinSpeechMs, 200);
    expect(absent.vadSilenceMs, 600);

    final invalid = AppConfigValues.fromRoot(<String, Object?>{
      'audio': <String, Object?>{
        'vad': <String, Object?>{
          'min_speech_ms': 5,
          'silence_ms': 'broken',
        },
      },
    });
    expect(invalid.vadMinSpeechMs, 200);
    expect(invalid.vadSilenceMs, 600);
  });

  test('bootstrap builds the sound node from audio.vad with 200/600 defaults', () async {
    final defaults = await _bootstrapWithGraph();
    addTearDown(defaults.dispose);
    expect(defaults.voiceGraph, isNotNull);
    final defaultConfig = defaults.voiceGraph!.sound.config;
    expect(defaultConfig.minSpeech, const Duration(milliseconds: 200));
    expect(defaultConfig.minSilence, const Duration(milliseconds: 600));

    final configured = await _bootstrapWithGraph(
      stored: '''
{ schema_version: 1,
  audio: { vad: { min_speech_ms: 350, silence_ms: 900 } } }
''',
    );
    addTearDown(configured.dispose);
    expect(configured.voiceGraph, isNotNull);
    final config = configured.voiceGraph!.sound.config;
    expect(config.minSpeech, const Duration(milliseconds: 350));
    expect(config.minSilence, const Duration(milliseconds: 900));
  });
}
