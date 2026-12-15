// The shared sound configuration view: device enumeration, selection
// persistence, the speaker/microphone tests, and the two entry points that
// mount the same widget (recording-panel dialog and Settings "Sound" section).

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/nodes/node_sound_device.dart';
import 'package:aiui/presentation/live_audio_indicators.dart';
import 'package:aiui/presentation/recording_panel.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/presentation/sound_config_view.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: const AppConfigBootstrapOptions.memory(),
);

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
          id: 'mic-2',
          label: 'USB microphone',
          kind: AudioDeviceKind.capture,
        ),
        AudioDevice(
          id: 'spk-1',
          label: 'Speakers',
          kind: AudioDeviceKind.playback,
          isDefault: true,
        ),
      ];

Future<void> _pumpView(
  WidgetTester tester,
  AiuiRuntime runtime,
  FakePlatformAudioBackend backend,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SoundConfigView(
            backend: backend,
            appConfig: runtime.appConfig,
            onApply: (values) async {
              await applyAppConfigValues(runtime.appConfig.controller!, values);
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders both device lists and persists a selection', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);

    expect(find.text('Speakers'), findsOneWidget);
    expect(find.text('Built-in microphone'), findsOneWidget);
    // One "default" entry per list.
    expect(find.text('Default device'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('sound-capture-1')));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.audioCaptureDeviceId, 'mic-2');

    await tester.tap(find.byKey(const Key('sound-playback-0')));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.audioPlaybackDeviceId, 'spk-1');
  });

  testWidgets('test speaker plays a tone on the selected playback device', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);
    await tester.tap(find.byKey(const Key('sound-playback-0')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sound-test-speaker')));
    await tester.pumpAndSettle();

    expect(backend.playbackDeviceId, 'spk-1');
    expect(backend.played, hasLength(1));
    expect(backend.played.single.sampleCount, greaterThan(0));
  });

  testWidgets('test microphone opens capture when no source is active', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);

    await tester.tap(find.byKey(const Key('sound-test-microphone')));
    await tester.pumpAndSettle();
    expect(backend.startCaptureCalls, 1);
    expect(find.byType(LiveAudioIndicators), findsOneWidget);

    await tester.tap(find.byKey(const Key('sound-test-microphone')));
    await tester.pumpAndSettle();
    expect(backend.stopCaptureCalls, 1);
  });

  testWidgets(
    'an insecure context names the real cause instead of no devices',
    (tester) async {
      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);
      final backend = _fakeBackend()
        ..devices = const <AudioDevice>[]
        ..mediaDevicesAvailable = false;
      addTearDown(backend.dispose);

      await _pumpView(tester, runtime, backend);

      expect(
        find.text(
          'The microphone requires a secure context (HTTPS or localhost).',
        ),
        findsOneWidget,
      );
      expect(find.text('No devices found'), findsNothing);
      // An insecure context cannot prompt, so permission is never requested.
      expect(backend.requestCapturePermissionCalls, 0);
      expect(find.byKey(const Key('sound-request-permission')), findsNothing);
    },
  );

  testWidgets('unlabelled devices trigger one permission request and reload', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend()
      ..devices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-guid',
          label: '',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
      ]
      ..labelledDevices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-guid',
          label: 'Built-in microphone',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
      ];
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);

    expect(backend.requestCapturePermissionCalls, 1);
    expect(find.text('Built-in microphone'), findsOneWidget);
    expect(find.text('Unknown device'), findsNothing);
  });

  testWidgets('a denied permission keeps the unlabelled list without a loop', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend()
      ..devices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-guid',
          label: '',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
      ]
      ..capturePermissionGranted = false;
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);

    expect(backend.requestCapturePermissionCalls, 1);
    // The unlabelled device stays selectable under the placeholder label.
    expect(find.text('Unknown device'), findsOneWidget);
    expect(find.text('No devices found'), findsNothing);
    expect(
      find.text(
        'The microphone requires a secure context (HTTPS or localhost).',
      ),
      findsNothing,
    );

    // A later device change must not prompt again.
    backend.emitDeviceChange();
    await tester.pumpAndSettle();
    expect(backend.requestCapturePermissionCalls, 1);
  });

  testWidgets('a device-change notification refreshes the lists', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);
    expect(find.text('USB microphone'), findsOneWidget);

    backend.devices = <AudioDevice>[
      ...backend.devices,
      const AudioDevice(
        id: 'mic-3',
        label: 'Headset microphone',
        kind: AudioDeviceKind.capture,
      ),
    ];
    backend.emitDeviceChange();
    await tester.pumpAndSettle();

    expect(find.text('Headset microphone'), findsOneWidget);
  });

  testWidgets('many devices with the same id scroll without duplicate keys', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = FakePlatformAudioBackend()
      ..devices = <AudioDevice>[
        for (var index = 0; index < 12; index++)
          AudioDevice(
            // Browsers report empty ids before permission is granted; such
            // rows must still get distinct widget keys.
            id: '',
            label: 'Microphone $index',
            kind: AudioDeviceKind.capture,
          ),
        for (var index = 0; index < 10; index++)
          AudioDevice(
            id: '',
            label: 'Speaker $index',
            kind: AudioDeviceKind.playback,
          ),
      ];
    addTearDown(backend.dispose);
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpView(tester, runtime, backend);

    // The old id-based keys threw "Duplicate keys found" while building.
    expect(tester.takeException(), isNull);
    expect(find.text('Microphone 0'), findsOneWidget);
    expect(find.byKey(const Key('sound-capture-0')), findsOneWidget);
    expect(find.byKey(const Key('sound-capture-1')), findsOneWidget);
    expect(find.byKey(const Key('sound-playback-0')), findsOneWidget);
    // Both lists stay bounded so the buttons below them remain visible.
    expect(
      tester.getSize(find.byKey(const Key('sound-capture-list'))).height,
      lessThanOrEqualTo(240),
    );
    expect(
      tester.getSize(find.byKey(const Key('sound-playback-list'))).height,
      lessThanOrEqualTo(240),
    );
    expect(find.byKey(const Key('sound-test-microphone')), findsOneWidget);
    expect(find.byKey(const Key('sound-test-speaker')), findsOneWidget);

    // The capture list scrolls internally instead of growing the view.
    await tester.drag(
      find.byKey(const Key('sound-capture-list')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(find.text('Microphone 11'), findsOneWidget);
    expect(find.byKey(const Key('sound-capture-11')), findsOneWidget);
  });

  testWidgets('settings Sound section mounts the shared view', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          appConfig: runtime.appConfig,
          registry: runtime.registry,
          filePicker: runtime.configFilePicker,
          audioBackend: backend,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-sound')), findsOneWidget);
    await tester.tap(find.text('Sound'));
    await tester.pumpAndSettle();

    expect(find.byType(SoundConfigView), findsOneWidget);
  });

  testWidgets('recording-panel gear opens a dialog with the shared view', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend();
    addTearDown(backend.dispose);
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 160,
              child: RecordingPanel(
                state: LocalSoundState.idle,
                pcmStream: const Stream.empty(),
                onToggle: () {},
                soundSettings: SoundConfigView(
                  backend: backend,
                  appConfig: runtime.appConfig,
                  onApply: (values) async {
                    await applyAppConfigValues(
                      runtime.appConfig.controller!,
                      values,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('recording-sound-settings')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recording-sound-dialog')), findsOneWidget);
    expect(find.byType(SoundConfigView), findsOneWidget);
  });

  testWidgets('the permission button recovers a denied microphone', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend()
      ..devices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-guid',
          label: '',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
      ]
      ..labelledDevices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-guid',
          label: 'Built-in microphone',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
      ]
      ..capturePermissionGranted = false;
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);
    // The automatic request was denied; the mic stays unrecognized.
    expect(backend.requestCapturePermissionCalls, 1);
    expect(find.text('Unknown device'), findsOneWidget);
    final button = find.byKey(const Key('sound-request-permission'));
    expect(button, findsOneWidget);

    backend.capturePermissionGranted = true;
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(backend.requestCapturePermissionCalls, 2);
    expect(find.text('Built-in microphone'), findsOneWidget);
    expect(button, findsNothing);
  });

  testWidgets('a blocked permission request explains how to allow it', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend()
      ..devices = const <AudioDevice>[
        AudioDevice(
          id: 'mic-guid',
          label: '',
          kind: AudioDeviceKind.capture,
          isDefault: true,
        ),
      ]
      ..capturePermissionGranted = false;
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);
    backend.permissionError = const AudioCaptureException(
      AudioCaptureFailure.permissionDenied,
      'blocked',
    );
    final button = find.byKey(const Key('sound-request-permission'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Microphone permission was denied. Allow it in the browser: '
        'address-bar lock \u2192 Site settings \u2192 Microphone \u2192 Allow.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the microphone test names classified capture failures', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final backend = _fakeBackend()
      ..startError = const AudioCaptureException(
        AudioCaptureFailure.permissionDenied,
        'blocked',
      );
    addTearDown(backend.dispose);

    await _pumpView(tester, runtime, backend);
    await tester.ensureVisible(find.byKey(const Key('sound-test-microphone')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sound-test-microphone')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Microphone permission was denied. Allow it in the browser: '
        'address-bar lock \u2192 Site settings \u2192 Microphone \u2192 Allow.',
      ),
      findsOneWidget,
    );

    // Unknown failures keep the generic fallback.
    backend.startError = StateError('boom');
    await tester.tap(find.byKey(const Key('sound-test-microphone')));
    await tester.pumpAndSettle();
    expect(find.text('Microphone unavailable'), findsOneWidget);
  });
}
