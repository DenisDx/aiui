// The voice panel: microphone state, model connection, hang-up/reconnect,
// heard transcript and the PCM-driven spectrum and waveform.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aiui/audio/live_audio_analysis.dart';
import 'package:aiui/nodes/local_sound_node.dart';
import 'package:aiui/nodes/qwen/qwen_adapter.dart';
import 'package:aiui/nodes/qwenaudio_node.dart';
import 'package:aiui/presentation/live_audio_indicators.dart';
import 'package:aiui/presentation/recording_panel.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('stays compact without overflow on a narrow layout', (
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
    expect(find.byKey(const Key('recording-spectrum')), findsOneWidget);
    expect(find.byKey(const Key('recording-waveform')), findsOneWidget);
  });

  testWidgets('model event log is hidden unless the debug flag is on', (
    tester,
  ) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    final stream = events.stream;

    Widget build(bool debug) => _host(
      RecordingPanel(
        state: LocalSoundState.listening,
        pcmStream: const Stream<CaptureAudioFrame>.empty(),
        debugModelEvents: debug,
        modelEvents: stream,
        onToggle: () {},
      ),
    );

    await tester.pumpWidget(build(false));
    events.add(
      const QwenServerEvent(
        type: 'session.output_transcript.delta',
        summary: '{"delta":"hidden"}',
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('model-event-log')), findsNothing);
    expect(find.byKey(const Key('model-event-log-title')), findsNothing);
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsNothing,
    );

    await tester.pumpWidget(build(true));
    await tester.pump();
    events.add(
      const QwenServerEvent(
        type: 'session.output_audio.delta',
        summary: '{"delta":"<audio 1280 base64 chars>"}',
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('model-event-log')), findsOneWidget);
    expect(find.text('Model events'), findsOneWidget);
    expect(find.textContaining('session.output_audio.delta'), findsOneWidget);
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsNothing,
    );
  });

  testWidgets('320 px stacks the panel vertically without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    final transcripts = StreamController<String>.broadcast(sync: true);
    addTearDown(transcripts.close);
    final usage = StreamController<QwenUsageTotals>.broadcast(sync: true);
    addTearDown(usage.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.connected,
          inputTranscripts: transcripts.stream,
          usageChanges: usage.stream,
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () {},
        ),
      ),
    );
    transcripts.add('a rather long heard utterance that must not overflow');
    usage.add(const QwenUsageTotals(<String, num>{'seconds': 12}));
    events.add(
      const QwenServerEvent(
        type: 'session.output_transcript.delta',
        summary: '{"delta":"a long enough payload to wrap"}',
      ),
    );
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
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.connected,
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
          onHangUp: () {},
          onReconnect: () {},
        ),
      ),
    );
    events.add(
      const QwenServerEvent(type: 'session.output_audio.delta', summary: '{}'),
    );
    await tester.pump();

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

  testWidgets('log entries are selectable and copy all uses the clipboard', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
        ),
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.output_transcript.delta',
        summary: '{"n":1}',
      ),
    );
    events.add(
      const QwenServerEvent(type: 'session.usage.updated', summary: '{"n":2}'),
    );
    await tester.pump();

    expect(
      find.ancestor(
        of: find.byKey(const Key('model-event-log')),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('model-event-copy-all')));
    await tester.pump();

    expect(calls, hasLength(1));
    final arguments = calls.single.arguments as Map<Object?, Object?>;
    expect(
      arguments['text'],
      'session.output_transcript.delta {"n":1}\n'
      'session.usage.updated {"n":2}',
    );
  });

  testWidgets('the log viewport follows the drag handle', (tester) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
        ),
      ),
    );
    events.add(
      const QwenServerEvent(type: 'session.output_audio.delta', summary: '{}'),
    );
    await tester.pump();

    final viewport = find.byKey(const Key('model-event-log-viewport'));
    final handle = find.byKey(const Key('model-event-log-resize'));
    double handleTop() => tester.getRect(handle).top;

    final initial = tester.getRect(viewport);
    // The handle sits on the log's bottom edge, not above the log.
    expect(handleTop(), closeTo(initial.bottom, 0.5));

    // Dragging the bottom-edge handle down grows the log.
    await tester.drag(handle, const Offset(0, 60));
    await tester.pump();
    final grown = tester.getRect(viewport);
    expect(grown.height, greaterThan(initial.height));
    // The handle travels with the log's bottom edge as it moves.
    expect(handleTop(), closeTo(grown.bottom, 0.5));
    expect(grown.bottom, greaterThan(initial.bottom));

    // Dragging it up shrinks the log down to the minimum height.
    await tester.drag(handle, const Offset(0, -400));
    await tester.pump();
    final shrunk = tester.getRect(viewport);
    expect(shrunk.height, 60);
    expect(handleTop(), closeTo(shrunk.bottom, 0.5));
    expect(shrunk.bottom, lessThan(initial.bottom));
  });

  testWidgets('usage readout shows accumulated session seconds', (
    tester,
  ) async {
    final usage = StreamController<QwenUsageTotals>.broadcast(sync: true);
    addTearDown(usage.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          usageChanges: usage.stream,
          onToggle: () {},
        ),
      ),
    );

    expect(find.byKey(const Key('voice-usage')), findsNothing);
    usage.add(const QwenUsageTotals(<String, num>{'seconds': 12}));
    await tester.pump();

    expect(find.byKey(const Key('voice-usage')), findsOneWidget);
    expect(find.text('Model usage: 12 s'), findsOneWidget);
  });

  test('filter parser keeps quoted spaces and applies prefixes', () {
    expect(ModelEventFilter.parse('').isEmpty, isTrue);
    final parsed = ModelEventFilter.parse(
      'alpha +beta -gamma "two words" -\'three words\'',
    );
    expect(parsed.includes, <String>['alpha', 'beta', 'two words']);
    expect(parsed.excludes, <String>['gamma', 'three words']);
    // A quoted leading sign is part of the token, not a prefix.
    final quotedSign = ModelEventFilter.parse('"-gamma"');
    expect(quotedSign.includes, <String>['-gamma']);
    expect(quotedSign.excludes, isEmpty);
    // Empty tokens are ignored rather than matching everything.
    expect(ModelEventFilter.parse('- "" +').isEmpty, isTrue);

    final filter = ModelEventFilter.parse('Hello -world');
    expect(filter.matches('session.output_transcript HELLO'), isTrue);
    expect(filter.matches('hello world'), isFalse);
    expect(ModelEventFilter.empty.matches('anything'), isTrue);
  });

  testWidgets('the log filter applies include/exclude tokens live', (
    tester,
  ) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
        ),
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.output_transcript.delta',
        summary: '{"delta":"Hello World"}',
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.usage.updated',
        summary: '{"seconds":5}',
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.event',
        summary: '{"type":"function_call"}',
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.output_audio.delta',
        summary: '{"delta":"<audio 1280 base64 chars>"}',
      ),
    );
    await tester.pump();

    Future<void> enter(String value) async {
      await tester.enterText(
        find.byKey(const Key('model-event-filter')),
        value,
      );
      await tester.pump();
    }

    await enter('hello');
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsOneWidget,
    );
    expect(find.textContaining('session.usage.updated'), findsNothing);

    await enter('-audio');
    expect(find.textContaining('session.output_audio.delta'), findsNothing);
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsOneWidget,
    );

    await enter('"hello world"');
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsOneWidget,
    );
    expect(find.textContaining('session.usage.updated'), findsNothing);

    await enter('+USAGE function');
    expect(find.textContaining('session.usage.updated'), findsOneWidget);
    expect(find.textContaining('session.event '), findsOneWidget);
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsNothing,
    );

    await enter('missing');
    expect(find.byKey(const Key('model-event-log-empty')), findsOneWidget);
    expect(find.byKey(const Key('model-event-log')), findsNothing);
  });

  testWidgets('word wrap toggles between wrapping and a single line', (
    tester,
  ) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
        ),
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.output_transcript.delta',
        summary: '{"delta":"a deliberately long line that must wrap"}',
      ),
    );
    await tester.pump();

    Text entry() => tester.widget<Text>(
      find.byKey(const Key('model-event-0')),
    );
    expect(entry().maxLines, isNull);
    expect(entry().softWrap, isTrue);

    await tester.tap(find.byKey(const Key('model-event-word-wrap')));
    await tester.pump();
    expect(entry().maxLines, 1);
    expect(entry().softWrap, isFalse);
  });

  testWidgets('truncation toggles the full summary but audio stays elided', (
    tester,
  ) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          debugModelEvents: true,
          modelEvents: events.stream,
          onToggle: () {},
        ),
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.output_transcript.delta',
        summary: '{"delta":"trimmed…"}',
        fullSummary: '{"delta":"the complete untruncated body"}',
      ),
    );
    events.add(
      const QwenServerEvent(
        type: 'session.output_audio.delta',
        summary: '{"delta":"<audio 1280 base64 chars>"}',
      ),
    );
    await tester.pump();

    expect(find.textContaining('the complete untruncated body'), findsNothing);
    await tester.tap(find.byKey(const Key('model-event-truncate')));
    await tester.pump();
    expect(
      find.textContaining('the complete untruncated body'),
      findsOneWidget,
    );
    // The audio marker remains, and no raw base64 can appear.
    expect(find.textContaining('<audio 1280 base64 chars>'), findsOneWidget);
  });

  testWidgets('panel controls expose localized tooltips', (tester) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    final usage = StreamController<QwenUsageTotals>.broadcast(sync: true);
    addTearDown(usage.close);
    await tester.pumpWidget(
      _host(
        RecordingPanel(
          state: LocalSoundState.listening,
          pcmStream: const Stream<CaptureAudioFrame>.empty(),
          connectionState: QwenConnectionState.disconnected,
          debugModelEvents: true,
          modelEvents: events.stream,
          usageChanges: usage.stream,
          onToggle: () {},
          onReconnect: () {},
        ),
      ),
    );
    usage.add(const QwenUsageTotals(<String, num>{'seconds': 1}));
    await tester.pump();

    expect(
      find.byTooltip('Live audio spectrum'),
      findsOneWidget,
    );
    expect(
      find.byTooltip('Live microphone waveform'),
      findsOneWidget,
    );
    expect(
      find.byTooltip('Model connection: Model disconnected'),
      findsOneWidget,
    );
    expect(
      find.byTooltip('Cumulative model usage for this session'),
      findsOneWidget,
    );
    expect(find.byTooltip('Wrap long log lines inside the row'), findsOneWidget);
    expect(
      find.byTooltip(
        'Shorten long payloads in the log. Audio is always elided.',
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Drag to resize the log'), findsOneWidget);
    expect(
      find.byTooltip(
        'Space-separated tokens. word or +word includes entries containing '
        'it; -word excludes them. Quotes keep spaces; matching ignores case.',
      ),
      findsOneWidget,
    );
  });
}
