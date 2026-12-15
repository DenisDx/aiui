// The recording standard panel: microphone state, model connection,
// hang-up/reconnect, the heard transcript and the PCM-driven spectrum and
// waveform.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aiui/audio/live_audio_analysis.dart';
import 'package:aiui/nodes/node_sound_device.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/presentation/live_audio_indicators.dart';
import 'package:aiui/presentation/recording_panel.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

CaptureAudioFrame _toneFrame({
  int sampleCount = 320,
  double amplitude = 0.5,
  int sampleRate = 16000,
  int sampleOffset = 0,
}) {
  final samples = Float32List(sampleCount);
  for (var index = 0; index < sampleCount; index++) {
    samples[index] =
        amplitude * math.sin(2 * math.pi * 1000 * index / sampleRate);
  }
  return CaptureAudioFrame(
    samples: samples,
    sampleRate: sampleRate,
    sampleOffset: sampleOffset,
  );
}

void main() {
  testWidgets('shows the model connection state and offers hang-up', (
    tester,
  ) async {
    var hangUps = 0;
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.connected,
          onToggle: () {},
          onHangUp: () => hangUps++,
          onReconnect: () {},
        ),
      ),
    );

    expect(find.text('Model connected'), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-hang-up')));
    expect(hangUps, 1);
  });

  testWidgets('disconnected and error states offer reconnect', (tester) async {
    var reconnects = 0;
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.idle,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.disconnected,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () => reconnects++,
        ),
      ),
    );

    expect(find.text('Model disconnected'), findsOneWidget);
    expect(find.byKey(const Key('voice-hang-up')), findsNothing);
    await tester.tap(find.byKey(const Key('voice-reconnect')));
    expect(reconnects, 1);

    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.idle,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.error,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () {},
        ),
      ),
    );
    expect(find.text('Model connection failed'), findsOneWidget);
    expect(find.byKey(const Key('voice-reconnect')), findsOneWidget);
  });

  testWidgets('connection transitions arrive from the stream', (tester) async {
    final connections = StreamController<QwenConnectionState>.broadcast(
      sync: true,
    );
    addTearDown(connections.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.disconnected,
          connectionChanges: connections.stream,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () {},
        ),
      ),
    );

    expect(find.text('Model disconnected'), findsOneWidget);
    connections.add(QwenConnectionState.connecting);
    await tester.pump();
    expect(find.text('Connecting to model…'), findsOneWidget);
    connections.add(QwenConnectionState.connected);
    await tester.pump();
    expect(find.text('Model connected'), findsOneWidget);
  });

  testWidgets('idle state labels the microphone off and toggles on tap', (
    tester,
  ) async {
    var toggles = 0;
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.idle,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          onToggle: () => toggles++,
        ),
      ),
    );

    expect(find.text('Microphone off'), findsOneWidget);
    // Rendering the panel never starts capture by itself.
    expect(toggles, 0);
    await tester.tap(find.byKey(const Key('chat-start-voice')));
    expect(toggles, 1);
  });

  testWidgets('the toggle is disabled while capture is starting', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.starting,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          onToggle: () {},
        ),
      ),
    );

    expect(find.text('Starting microphone…'), findsOneWidget);
    final button = tester.widget<IconButton>(
      find.byKey(const Key('chat-start-voice')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('an unavailable device is reported distinctly', (tester) async {
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.deviceUnavailable,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          onToggle: () {},
        ),
      ),
    );
    expect(find.text('Microphone unavailable'), findsOneWidget);
  });

  testWidgets('blocked permission and insecure context state their cause', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.permissionDenied,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          onToggle: () {},
        ),
      ),
    );
    expect(
      find.text(
        'Microphone permission was denied. Allow it in the browser: '
        'address-bar lock \u2192 Site settings \u2192 Microphone \u2192 Allow.',
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.secureContextRequired,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          onToggle: () {},
        ),
      ),
    );
    expect(
      find.text(
        'The microphone requires a secure context (HTTPS or localhost).',
      ),
      findsOneWidget,
    );
  });

  testWidgets('PCM frames drive the spectrum and the waveform', (tester) async {
    final frames = StreamController<CaptureAudioFrame>.broadcast(sync: true);
    addTearDown(frames.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: frames.stream,
          onToggle: () {},
        ),
      ),
    );

    frames.add(_toneFrame());
    await tester.pump();

    final spectrum = tester.widget<CustomPaint>(
      find.byKey(const Key('recording-spectrum')),
    );
    final spectrumPainter = spectrum.painter! as SpectrumPainter;
    expect(spectrumPainter.bands, hasLength(liveSpectrumBands));
    expect(spectrumPainter.bands.any((band) => band > 0.3), isTrue);

    final waveform = tester.widget<CustomPaint>(
      find.byKey(const Key('recording-waveform')),
    );
    final waveformPainter = waveform.painter! as WaveformPainter;
    expect(waveformPainter.columns, hasLength(liveWaveformColumns));
    expect(waveformPainter.columns.any((column) => column.max > 0.1), isTrue);
    expect(waveformPainter.columns.any((column) => column.min < -0.1), isTrue);

    // A stop clears the retained history, so the visuals go quiet.
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.idle,
          pcmStream: frames.stream,
          onToggle: () {},
        ),
      ),
    );
    final cleared = tester.widget<CustomPaint>(
      find.byKey(const Key('recording-waveform')),
    );
    final clearedPainter = cleared.painter! as WaveformPainter;
    expect(clearedPainter.columns.every((column) => column.isSilent), isTrue);
  });

  testWidgets('the latest heard utterance is shown in the panel', (
    tester,
  ) async {
    final transcripts = StreamController<String>.broadcast(sync: true);
    addTearDown(transcripts.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          inputTranscripts: transcripts.stream,
          onToggle: () {},
        ),
      ),
    );

    expect(find.byKey(const Key('voice-heard')), findsNothing);
    transcripts.add('hello');
    await tester.pump();
    expect(find.text('Heard: hello'), findsOneWidget);

    transcripts.add('hello world');
    await tester.pump();
    expect(find.text('Heard: hello world'), findsOneWidget);
  });

  testWidgets('the panel fits the standard height without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transcripts = StreamController<String>.broadcast(sync: true);
    addTearDown(transcripts.close);
    await tester.pumpWidget(
      _host(
        Center(
          child: SizedBox(
            width: 330,
            height: 146,
            child: RecordingPanel(
              state: LocalSoundState.listening,
              pcmStream: const Stream<CaptureAudioFrame>.empty(),
              connectionState: QwenConnectionState.connected,
              inputTranscripts: transcripts.stream,
              onToggle: () {},
              onHangUp: () {},
              onReconnect: () {},
            ),
          ),
        ),
      ),
    );
    transcripts.add('a rather long heard utterance that must not overflow');
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('recording-spectrum')), findsOneWidget);
    expect(find.byKey(const Key('recording-waveform')), findsOneWidget);
  });

  testWidgets('320 px stacks the panel vertically without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transcripts = StreamController<String>.broadcast(sync: true);
    addTearDown(transcripts.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.connected,
          inputTranscripts: transcripts.stream,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () {},
        ),
      ),
    );
    transcripts.add('a rather long heard utterance that must not overflow');
    await tester.pump();

    expect(tester.takeException(), isNull);
    final spectrum = tester.getTopLeft(
      find.byKey(const Key('recording-spectrum')),
    );
    final waveform = tester.getTopLeft(
      find.byKey(const Key('recording-waveform')),
    );
    // Both indicators use the full width and stack by height.
    expect(waveform.dy, greaterThan(spectrum.dy));
    expect(waveform.dx, closeTo(spectrum.dx, 0.1));
    // The microphone toggle sits below the state badge.
    final labelBottom = tester
        .getBottomLeft(find.byKey(const Key('recording-state-label')))
        .dy;
    final micTop = tester
        .getTopLeft(find.byKey(const Key('chat-start-voice')))
        .dy;
    expect(micTop, greaterThanOrEqualTo(labelBottom));
  });

  testWidgets('360 px keeps the compact layout clean', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.connected,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final spectrum = tester.getTopLeft(
      find.byKey(const Key('recording-spectrum')),
    );
    final waveform = tester.getTopLeft(
      find.byKey(const Key('recording-waveform')),
    );
    expect(waveform.dy, greaterThan(spectrum.dy));
    expect(
      tester.getSize(find.byKey(const Key('recording-spectrum'))).width,
      greaterThan(300),
    );
  });

  testWidgets('wide screens keep the indicators side by side', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          onToggle: () {},
        ),
      ),
    );

    final spectrum = tester.getTopLeft(
      find.byKey(const Key('recording-spectrum')),
    );
    final waveform = tester.getTopLeft(
      find.byKey(const Key('recording-waveform')),
    );
    expect(waveform.dx, greaterThan(spectrum.dx));
    expect(waveform.dy, closeTo(spectrum.dy, 0.1));
  });

  testWidgets('panel controls expose localized tooltips', (tester) async {
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.disconnected,
          onToggle: () {},
          onReconnect: () {},
        ),
      ),
    );

    expect(find.byTooltip('Live audio spectrum'), findsOneWidget);
    expect(find.byTooltip('Live microphone waveform'), findsOneWidget);
    expect(
      find.byTooltip('Model connection: Model disconnected'),
      findsOneWidget,
    );
    expect(find.byTooltip('Stop voice input'), findsOneWidget);
  });
}
