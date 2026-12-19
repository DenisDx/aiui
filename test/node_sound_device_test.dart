/// Tests of the `sound_device` node with a fake backend and scripted VAD.
library;

import 'dart:typed_data';

import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/audio/vad.dart';
import 'package:aiui/diarization/speaker_recognizer.dart';
import 'package:aiui/diarization/speaker_embedding_service.dart';
import 'package:aiui/nodes/node_sound_device.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart';

const LocalSoundConfig _config = LocalSoundConfig(
  captureSampleRate: 16000,
  captureFrameMs: 20,
  minSpeech: Duration(milliseconds: 40),
  minSilence: Duration(milliseconds: 40),
  maxPlaybackBufferMs: 2000,
);

AudioDescriptor _ttsDescriptor({
  String streamId = 'tts1',
  int sampleRate = 16000,
}) => AudioDescriptor(
  streamId: streamId,
  role: 'tts',
  codec: 'pcm_s16le',
  sampleRate: sampleRate,
  channels: 1,
  frameMs: 20,
  framing: 'raw',
);

AudioPacket _audioStart({
  String streamId = 'tts1',
  int sampleRate = 16000,
  int epoch = 0,
}) => AudioPacket(
  sid: 's1',
  ttl: 8,
  epoch: epoch,
  seq: 1,
  ts: 1,
  src: 'tts',
  kind: 'start',
  streamId: streamId,
  frameTs: 0,
  descriptor: _ttsDescriptor(streamId: streamId, sampleRate: sampleRate),
);

AudioPacket _audioData({
  String streamId = 'tts1',
  int epoch = 0,
  int frameTs = 0,
  int sampleCount = 320,
  bool? finalValue,
}) => AudioPacket(
  sid: 's1',
  ttl: 8,
  epoch: epoch,
  seq: 2,
  ts: 1,
  src: 'tts',
  kind: 'data',
  streamId: streamId,
  frameTs: frameTs,
  data: pcm16Tone(sampleCount: sampleCount),
  finalValue: finalValue,
);

AudioPacket _audioEnd({
  String streamId = 'tts1',
  int epoch = 0,
  int frameTs = 20,
}) => AudioPacket(
  sid: 's1',
  ttl: 8,
  epoch: epoch,
  seq: 3,
  ts: 1,
  src: 'tts',
  kind: 'end',
  streamId: streamId,
  frameTs: frameTs,
  finalValue: true,
);

final class _Fixture {
  _Fixture({
    required this.node,
    required this.backend,
    required this.host,
    required this.session,
    required this.vad,
  });

  final NodeSoundDevice node;
  final FakePlatformAudioBackend backend;
  final RecordingLocalSoundHost host;
  final FakeLocalSoundSession session;
  final ScriptedVad vad;

  Future<void> dispose() async {
    await node.dispose();
    await backend.dispose();
  }
}

Future<_Fixture> _start({
  FakePlatformAudioBackend? backend,
  LocalSoundConfig config = _config,
  List<VadDecision> script = const <VadDecision>[],
  SpeakerRecognizer? speakerRecognizer,
}) async {
  final audioBackend = backend ?? FakePlatformAudioBackend();
  final vad = ScriptedVad()..decisions.addAll(script);
  final host = RecordingLocalSoundHost();
  final session = FakeLocalSoundSession('s1');
  final node = NodeSoundDevice(
    id: 'snd',
    backend: audioBackend,
    config: config,
    vad: vad,
    clock: () => 1000,
    speakerRecognizer: speakerRecognizer,
  );
  node.bindHost(host);
  await node.start(session);
  return _Fixture(
    node: node,
    backend: audioBackend,
    host: host,
    session: session,
    vad: vad,
  );
}

void main() {
  group('capture and VAD', () {
    test('forwards mic audio and emits speech edges', () async {
      final fixture = await _start(
        script: <VadDecision>[
          const VadDecision(speech: false),
          const VadDecision(speech: true, started: true),
          const VadDecision(speech: true),
          const VadDecision(speech: false, stopped: true),
        ],
      );
      addTearDown(fixture.dispose);

      expect(fixture.node.state, LocalSoundState.listening);
      for (var index = 0; index < 4; index++) {
        fixture.backend.captureTone(
          sampleCount: 320,
          sampleOffset: index * 320,
          timestampMs: index * 20,
        );
      }

      expect(fixture.host.ofKind(EventKinds.speechStarted), hasLength(1));
      expect(fixture.host.ofKind(EventKinds.speechStopped), hasLength(1));

      final start = fixture.host.audioOfKind('start').single;
      final descriptor = start.descriptor!;
      expect(descriptor.streamId, 'snd_mic');
      expect(descriptor.role, 'mic');
      expect(descriptor.codec, 'pcm_s16le');
      expect(descriptor.sampleRate, 16000);
      expect(descriptor.channels, 1);
      expect(descriptor.extraFields['audio_variant'], 'aec_ns');

      final data = fixture.host.audioOfKind('data');
      expect(data, hasLength(4));
      expect(data.map((packet) => packet.frameTs), <int>[0, 20, 40, 60]);
      expect(data.map((packet) => packet.speech), <bool>[
        false,
        true,
        true,
        false,
      ]);
      expect(fixture.node.metrics.forwardedFrames, 4);
    });

    test('capture continues while playback is active (full duplex)', () async {
      final fixture = await _start(
        script: <VadDecision>[const VadDecision(speech: false)],
      );
      addTearDown(fixture.dispose);

      await fixture.node.onPacket(_audioStart(), fixture.session);
      await fixture.node.onPacket(_audioData(), fixture.session);
      await fixture.node.onPacket(_audioEnd(), fixture.session);
      // Wait for the end marker to be handed to the backend too, so the reported
      // progress is evaluated with nothing pending.
      await pumpUntil(
        () => fixture.backend.played.any((chunk) => chunk.sampleCount == 0),
      );
      await Future<void>.delayed(Duration.zero);

      expect(fixture.node.state, LocalSoundState.active);
      fixture.backend.captureTone(sampleCount: 320);

      final data = fixture.host.audioOfKind('data');
      expect(data, hasLength(1));
      expect(data.single.speech, isFalse);
      expect(fixture.node.state, LocalSoundState.active);

      // The whole scheduled stream is voiced: playback finishes and the node
      // returns to plain listening.
      fixture.backend.reportProgress(
        streamId: 'tts1',
        epoch: 0,
        playedSamples: 320,
      );
      await pumpUntil(() => fixture.node.state == LocalSoundState.listening);
      final progress = fixture.host.ofKind(EventKinds.playbackProgress).last;
      expect(progress.finalValue, isTrue);
      expect(progress.payload!['played_samples'], 320);
    });
  });

  group('barge-in', () {
    test(
      'confirmed speech cancels playback and clears the epoch buffer',
      () async {
        final fixture = await _start(
          script: <VadDecision>[const VadDecision(speech: true, started: true)],
        );
        addTearDown(fixture.dispose);
        fixture.host.onPacket = (packet) {
          if (packet is EventPacket && packet.kind == EventKinds.cancel) {
            // The real router advances the epoch synchronously on cancel.
            fixture.session.epoch++;
          }
        };

        await fixture.node.onPacket(_audioStart(), fixture.session);
        await fixture.node.onPacket(_audioData(), fixture.session);
        await fixture.node.onPacket(_audioEnd(), fixture.session);
        await pumpUntil(() => fixture.backend.played.isNotEmpty);
        fixture.backend.reportProgress(
          streamId: 'tts1',
          epoch: 0,
          playedSamples: 100,
        );
        expect(fixture.node.state, LocalSoundState.active);

        fixture.backend.captureTone(sampleCount: 320);

        expect(fixture.host.ofKind(EventKinds.cancel), hasLength(1));
        final cancel = fixture.host.lastOfKind(EventKinds.cancel);
        expect(cancel.payload!['reason'], 'barge_in');
        expect(cancel.payload!['epoch'], 0);

        await pumpUntil(
          () => fixture.host
              .ofKind(EventKinds.playbackProgress)
              .any((event) => event.finalValue == true),
        );
        final progress = fixture.host.ofKind(EventKinds.playbackProgress).last;
        expect(progress.payload!['epoch'], 0);
        expect(progress.payload!['stream_id'], 'tts1');
        expect(progress.payload!['played_samples'], 100);
        expect(progress.payload!['played_ms'], 6);
        expect(progress.finalValue, isTrue);
        // Reported in the new epoch so the router does not drop it as stale.
        expect(progress.epoch, 1);

        expect(fixture.backend.stopPlaybackCalls, 1);
        expect(fixture.node.state, LocalSoundState.listening);
        expect(fixture.node.metrics.bargeIns, 1);
        final playedBefore = fixture.backend.played.length;

        // A queued frame of the cancelled generation must not be played.
        await fixture.node.onPacket(_audioData(epoch: 0), fixture.session);
        await Future<void>.delayed(Duration.zero);
        expect(fixture.backend.played.length, playedBefore);
        expect(fixture.node.metrics.droppedStaleInputFrames, 1);
      },
    );

    test('speech without playback only reports the edge', () async {
      final fixture = await _start(
        script: <VadDecision>[const VadDecision(speech: true, started: true)],
      );
      addTearDown(fixture.dispose);

      fixture.backend.captureTone(sampleCount: 320);
      expect(fixture.host.ofKind(EventKinds.speechStarted), hasLength(1));
      expect(fixture.host.ofKind(EventKinds.cancel), isEmpty);
      expect(fixture.node.metrics.bargeIns, 0);
    });
  });

  group('playback accounting', () {
    test('reports monotonic actual progress per epoch and stream', () async {
      final fixture = await _start();
      addTearDown(fixture.dispose);

      await fixture.node.onPacket(_audioStart(), fixture.session);
      await fixture.node.onPacket(_audioData(), fixture.session);
      await fixture.node.onPacket(_audioEnd(), fixture.session);
      await pumpUntil(() => fixture.backend.played.isNotEmpty);

      fixture.backend.reportProgress(
        streamId: 'tts1',
        epoch: 0,
        playedSamples: 100,
      );
      fixture.backend.reportProgress(
        streamId: 'tts1',
        epoch: 0,
        playedSamples: 200,
      );
      // A late, lower value must not move progress backwards.
      fixture.backend.reportProgress(
        streamId: 'tts1',
        epoch: 0,
        playedSamples: 150,
      );

      final progress = fixture.host.ofKind(EventKinds.playbackProgress);
      expect(progress.map((event) => event.payload!['played_samples']), <int>[
        100,
        200,
      ]);
      expect(progress.every((event) => event.payload!['epoch'] == 0), isTrue);
    });

    test('resamples input to the backend playback format', () async {
      final backend = FakePlatformAudioBackend(
        playbackFormat: PcmFormat(sampleRate: 48000),
      );
      final fixture = await _start(backend: backend);
      addTearDown(fixture.dispose);

      await fixture.node.onPacket(
        _audioStart(sampleRate: 24000),
        fixture.session,
      );
      await fixture.node.onPacket(
        _audioData(sampleCount: 240),
        fixture.session,
      );
      await fixture.node.onPacket(_audioEnd(), fixture.session);
      await pumpUntil(
        () =>
            fixture.backend.played.fold<int>(
              0,
              (sum, chunk) => sum + chunk.sampleCount,
            ) >=
            480,
      );

      final total = fixture.backend.played.fold<int>(
        0,
        (sum, chunk) => sum + chunk.sampleCount,
      );
      expect(total, 480);
      expect(
        fixture.backend.played.every(
          (chunk) => chunk.format.sampleRate == 48000,
        ),
        isTrue,
      );
    });

    test('a producer burst keeps scheduled audio bounded', () async {
      // R7B2-06: pending plus backend scheduled-unplayed audio stays bounded.
      const config = LocalSoundConfig(
        captureSampleRate: 16000,
        maxPlaybackBufferMs: 100,
      );
      final backend = FakePlatformAudioBackend(accumulateScheduled: true);
      final fixture = await _start(backend: backend, config: config);
      addTearDown(fixture.dispose);

      await fixture.node.onPacket(_audioStart(), fixture.session);
      for (var index = 0; index < 20; index++) {
        await fixture.node.onPacket(
          _audioData(frameTs: index * 20, sampleCount: 320),
          fixture.session,
        );
      }
      for (var index = 0; index < 20; index++) {
        await Future<void>.delayed(Duration.zero);
      }

      final accepted = backend.played.fold<int>(
        0,
        (sum, chunk) => sum + chunk.sampleCount,
      );
      // 100 ms at 16 kHz is 1600 samples; a burst of 20 x 320 must not exceed it.
      expect(accepted, lessThanOrEqualTo(1600));
      expect(fixture.node.metrics.playbackOverruns, greaterThan(0));
      expect(fixture.node.metrics.droppedPlaybackChunks, greaterThan(0));
      expect(fixture.host.ofKind(EventKinds.audioGap), isNotEmpty);
    });

    test(
      'an empty end packet still hands a final marker to the backend',
      () async {
        // N7B2-01: Qwen sends an empty `end`; identity conversion flushes no
        // tail, so the node must still emit an explicit finalization marker.
        final fixture = await _start();
        addTearDown(fixture.dispose);

        await fixture.node.onPacket(_audioStart(), fixture.session);
        await fixture.node.onPacket(_audioData(), fixture.session);
        await fixture.node.onPacket(_audioEnd(), fixture.session);
        await pumpUntil(
          () => fixture.backend.played.any(
            (chunk) => chunk.finalChunk && chunk.sampleCount == 0,
          ),
        );

        final marker = fixture.backend.played.last;
        expect(marker.sampleCount, 0);
        expect(marker.finalChunk, isTrue);
        expect(marker.streamId, 'tts1');
      },
    );

    test(
      'a final tail dropped at the bound still finalizes the stream',
      () async {
        // N7B2-01: overflow can remove the data chunk that carried finalChunk;
        // the zero-sample marker is never dropped at the bound.
        const config = LocalSoundConfig(
          captureSampleRate: 16000,
          maxPlaybackBufferMs: 100,
        );
        final fixture = await _start(config: config);
        addTearDown(fixture.dispose);
        fixture.backend.fixedScheduledUnplayed = 1600;

        await fixture.node.onPacket(_audioStart(), fixture.session);
        await fixture.node.onPacket(
          _audioData(sampleCount: 320, finalValue: true),
          fixture.session,
        );
        await pumpUntil(
          () => fixture.backend.played.any(
            (chunk) => chunk.finalChunk && chunk.sampleCount == 0,
          ),
        );

        expect(
          fixture.backend.played.where((chunk) => chunk.sampleCount > 0),
          isEmpty,
        );
        expect(fixture.node.metrics.droppedPlaybackChunks, greaterThan(0));
        final marker = fixture.backend.played.last;
        expect(marker.sampleCount, 0);
        expect(marker.finalChunk, isTrue);
      },
    );

    test(
      'drops an over-large chunk at the buffer bound and reports a gap',
      () async {
        const config = LocalSoundConfig(
          captureSampleRate: 16000,
          maxPlaybackBufferMs: 20,
        );
        final fixture = await _start(config: config);
        addTearDown(fixture.dispose);

        await fixture.node.onPacket(_audioStart(), fixture.session);
        // 60 ms at 16 kHz exceeds the 20 ms bound in one chunk.
        await fixture.node.onPacket(
          _audioData(sampleCount: 960),
          fixture.session,
        );
        await Future<void>.delayed(Duration.zero);

        expect(fixture.backend.played, isEmpty);
        expect(fixture.node.metrics.playbackOverruns, 1);
        expect(fixture.node.metrics.droppedPlaybackChunks, 1);
        final gap = fixture.host.lastOfKind(EventKinds.audioGap);
        expect(gap.payload!['reason'], 'playback_overrun');
        expect(gap.payload!['dropped_samples'], 960);
      },
    );
  });

  group('capture ownership', () {
    test('audio_in playback never opens capture; start() opens it', () async {
      final backend = FakePlatformAudioBackend();
      final host = RecordingLocalSoundHost();
      final session = FakeLocalSoundSession('s1');
      final node = NodeSoundDevice(
        id: 'snd',
        backend: backend,
        clock: () => 1000,
      );
      node.bindHost(host);
      addTearDown(() async {
        await node.dispose();
        await backend.dispose();
      });

      // Playback delivered through the composition seam must not request the
      // microphone; only the explicit talk control opens capture.
      await node.onPacket(_audioStart(), session);
      await node.onPacket(_audioData(), session);
      await node.onPacket(_audioEnd(), session);
      await pumpUntil(() => backend.played.isNotEmpty);

      expect(backend.startCaptureCalls, 0);
      expect(backend.captureStarted, isFalse);
      expect(backend.played, isNotEmpty);
      expect(node.state, LocalSoundState.idle);

      await node.start(session);
      expect(backend.startCaptureCalls, 1);
      expect(backend.captureStarted, isTrue);
      expect(node.state, LocalSoundState.listening);
    });
  });

  group('device state and processing', () {
    test(
      'suspension and device loss are honest, never false listening',
      () async {
        final fixture = await _start();
        addTearDown(fixture.dispose);

        fixture.backend.setState(AudioBackendState.suspended);
        await pumpUntil(() => fixture.node.state == LocalSoundState.suspended);
        expect(
          fixture.host
              .ofKind(EventKinds.sessionError)
              .map((event) => event.payload!['code']),
          contains('audio_suspended'),
        );

        fixture.backend.captureTone(sampleCount: 320);
        expect(fixture.node.metrics.droppedCaptureFrames, 1);
        expect(fixture.host.audioOfKind('data'), isEmpty);

        fixture.backend.setState(AudioBackendState.ready);
        await pumpUntil(() => fixture.node.state == LocalSoundState.listening);
        expect(fixture.vad.resets, greaterThan(0));

        fixture.backend.setState(AudioBackendState.deviceUnavailable);
        await pumpUntil(
          () => fixture.node.state == LocalSoundState.deviceUnavailable,
        );
        expect(
          fixture.host
              .ofKind(EventKinds.sessionError)
              .map((event) => event.payload!['code']),
          contains('audio_device_unavailable'),
        );
      },
    );

    test(
      'classified capture-open failures set honest state and error code',
      () async {
        final cases = <(AudioCaptureFailure, LocalSoundState, String)>[
          (
            AudioCaptureFailure.permissionDenied,
            LocalSoundState.permissionDenied,
            'audio_permission_denied',
          ),
          (
            AudioCaptureFailure.insecureContext,
            LocalSoundState.secureContextRequired,
            'audio_secure_context_required',
          ),
          (
            AudioCaptureFailure.noDevice,
            LocalSoundState.deviceUnavailable,
            'audio_no_input_device',
          ),
          (
            AudioCaptureFailure.unknown,
            LocalSoundState.deviceUnavailable,
            'audio_start_failed',
          ),
        ];
        for (final (failure, state, code) in cases) {
          final backend = FakePlatformAudioBackend()
            ..startError = AudioCaptureException(failure, 'detail');
          final fixture = await _start(backend: backend);
          addTearDown(fixture.dispose);

          expect(fixture.node.state, state, reason: failure.name);
          expect(
            fixture.host.ofKind(EventKinds.sessionError).last.payload!['code'],
            code,
            reason: failure.name,
          );
        }
      },
    );

    test('declares requested vs effective AEC and never labels raw when '
        'processed', () async {
      final processed = FakePlatformAudioBackend(
        processing: const AudioProcessingInfo(
          requested: AudioProcessingSettings(
            echoCancellation: true,
            noiseSuppression: true,
          ),
          effective: AudioProcessingSettings(
            echoCancellation: true,
            noiseSuppression: true,
          ),
          source: 'fake',
        ),
      );
      final processedFixture = await _start(backend: processed);
      addTearDown(processedFixture.dispose);

      expect(
        processedFixture.node.effectiveProcessing!.echoCancellation,
        isTrue,
      );
      expect(processedFixture.node.captureIsRaw, isFalse);
      expect(processedFixture.node.audioVariant, 'aec_ns');
      processedFixture.backend.captureTone(sampleCount: 320);
      final descriptor = processedFixture.host
          .audioOfKind('start')
          .single
          .descriptor!;
      expect(descriptor.extraFields['audio_variant'], 'aec_ns');

      final raw = FakePlatformAudioBackend(
        processing: const AudioProcessingInfo(
          requested: AudioProcessingSettings(echoCancellation: true),
          effective: AudioProcessingSettings(),
          source: 'fake',
        ),
      );
      final rawFixture = await _start(backend: raw);
      addTearDown(rawFixture.dispose);

      expect(rawFixture.node.effectiveProcessing!.echoCancellation, isFalse);
      expect(rawFixture.node.captureIsRaw, isTrue);
      expect(rawFixture.node.audioVariant, 'raw');
      expect(
        rawFixture.host
            .ofKind(EventKinds.sessionError)
            .map((event) => event.payload!['code']),
        contains('audio_processing_not_effective'),
      );
    });

    test('inferred processing is never labelled raw', () async {
      // AEC was requested but the browser cannot observe it: every effective
      // flag is false and the description is inferred. The signal is not raw.
      final inferred = FakePlatformAudioBackend(
        processing: const AudioProcessingInfo(
          requested: AudioProcessingSettings(echoCancellation: true),
          effective: AudioProcessingSettings(),
          source: 'browser_media_capture',
          effectiveInferred: true,
        ),
      );
      final inferredFixture = await _start(backend: inferred);
      addTearDown(inferredFixture.dispose);

      expect(inferredFixture.node.captureIsRaw, isFalse);
      expect(inferredFixture.node.audioVariant, 'inferred');
      inferredFixture.backend.captureTone(sampleCount: 320);
      final inferredStart = inferredFixture.host.audioOfKind('start').single;
      expect(
        inferredStart.descriptor!.extraFields['audio_variant'],
        'inferred',
      );
      final inferredData = inferredFixture.host.audioOfKind('data').single;
      expect(inferredData.extraFields['audio_variant'], 'inferred');

      // Nothing requested and nothing inferred is genuinely raw.
      final unprocessed = FakePlatformAudioBackend(
        processing: const AudioProcessingInfo(
          requested: AudioProcessingSettings(),
          effective: AudioProcessingSettings(),
          source: 'fake',
        ),
      );
      final unprocessedFixture = await _start(backend: unprocessed);
      addTearDown(unprocessedFixture.dispose);

      expect(unprocessedFixture.node.captureIsRaw, isTrue);
      expect(unprocessedFixture.node.audioVariant, 'raw');
      unprocessedFixture.backend.captureTone(sampleCount: 320);
      final unprocessedStart = unprocessedFixture.host
          .audioOfKind('start')
          .single;
      expect(unprocessedStart.descriptor!.extraFields['audio_variant'], 'raw');
    });

    test('inferred processing emits the not-effective diagnostic', () async {
      // R7B2-05: NS is reported as requested and inferred; inferred effective
      // flags are not verified satisfaction, so the node warns.
      final inferred = FakePlatformAudioBackend(
        processing: const AudioProcessingInfo(
          requested: AudioProcessingSettings(noiseSuppression: true),
          effective: AudioProcessingSettings(noiseSuppression: true),
          source: 'browser_media_capture',
          effectiveInferred: true,
        ),
      );
      final fixture = await _start(backend: inferred);
      addTearDown(fixture.dispose);

      expect(inferred.processing.requestSatisfied, isFalse);
      expect(
        fixture.host
            .ofKind(EventKinds.sessionError)
            .map((event) => event.payload!['code']),
        contains('audio_processing_not_effective'),
      );
    });

    test('backend capture gaps become audio.gap events', () async {
      final fixture = await _start();
      addTearDown(fixture.dispose);

      fixture.backend.reportGap(
        droppedSamples: 320,
        reason: 'capture_overrun',
        streamId: 'snd_mic',
      );
      final gap = fixture.host.lastOfKind(EventKinds.audioGap);
      expect(gap.payload!['reason'], 'capture_overrun');
      expect(gap.payload!['dropped_samples'], 320);
      expect(gap.payload!['dropped_ms'], 20);
      expect(fixture.node.metrics.gaps, 1);
    });
  });

  group('device selection', () {
    test(
      'passes the configured capture and playback ids to the backend',
      () async {
        final fixture = await _start(
          config: const LocalSoundConfig(
            captureDeviceId: 'mic-1',
            playbackDeviceId: 'spk-1',
          ),
        );
        addTearDown(fixture.dispose);

        expect(fixture.backend.request?.deviceId, 'mic-1');
        expect(fixture.backend.playbackDeviceId, 'spk-1');
      },
    );

    test('an empty selection uses the default devices', () async {
      final fixture = await _start();
      addTearDown(fixture.dispose);

      expect(fixture.backend.request?.deviceId, isNull);
      expect(fixture.backend.playbackDeviceId, isNull);
    });
  });

  group('local speaker recognition', () {
    test('attaches speaker after the first utterance and not before', () async {
      final service = _FakeNodeEmbeddingService(matchResult: 'Alice');
      final recognizer = SpeakerRecognizer(
        enabled: true,
        minAudioSeconds: 0.04,
        maxAudioSeconds: 10,
        voices: <String, List<Float32List>>{
          'Alice': <Float32List>[Float32List(192)],
        },
        serviceLoader: () async => service,
      );
      final fixture = await _start(
        speakerRecognizer: recognizer,
        script: <VadDecision>[
          const VadDecision(speech: false),
          const VadDecision(speech: true, started: true),
          const VadDecision(speech: true),
          const VadDecision(speech: false, stopped: true),
          const VadDecision(speech: false),
          const VadDecision(speech: false),
        ],
      );
      addTearDown(fixture.dispose);

      for (var index = 0; index < 4; index++) {
        fixture.backend.captureTone(
          sampleCount: 320,
          sampleOffset: index * 320,
          timestampMs: index * 20,
        );
      }
      // Let the asynchronous endUtterance complete before later frames.
      for (var index = 0; index < 5; index++) {
        await Future<void>.delayed(Duration.zero);
      }
      fixture.backend.captureTone(
        sampleCount: 320,
        sampleOffset: 4 * 320,
        timestampMs: 80,
      );
      fixture.backend.captureTone(
        sampleCount: 320,
        sampleOffset: 5 * 320,
        timestampMs: 100,
      );

      final data = fixture.host.audioOfKind('data');
      expect(data, hasLength(6));
      for (final packet in data.take(4)) {
        expect(packet.extraFields.containsKey('speaker'), isFalse);
      }
      expect(data[4].extraFields['speaker'], <String, Object?>{
        'name': 'Alice',
        'status': 'recognized',
      });
      expect(data[5].extraFields['speaker'], <String, Object?>{
        'name': 'Alice',
        'status': 'recognized',
      });
      expect(service.extractCalls, 1);
    });

    test('disabled recognizer leaves every packet without a speaker', () async {
      final service = _FakeNodeEmbeddingService(matchResult: 'Alice');
      final recognizer = SpeakerRecognizer(
        enabled: false,
        minAudioSeconds: 0.04,
        serviceLoader: () async => service,
      );
      final fixture = await _start(
        speakerRecognizer: recognizer,
        script: <VadDecision>[
          const VadDecision(speech: true, started: true),
          const VadDecision(speech: true),
          const VadDecision(speech: false, stopped: true),
          const VadDecision(speech: false),
        ],
      );
      addTearDown(fixture.dispose);

      for (var index = 0; index < 4; index++) {
        fixture.backend.captureTone(
          sampleCount: 320,
          sampleOffset: index * 320,
          timestampMs: index * 20,
        );
      }
      for (var index = 0; index < 5; index++) {
        await Future<void>.delayed(Duration.zero);
      }

      for (final packet in fixture.host.audioOfKind('data')) {
        expect(packet.extraFields.containsKey('speaker'), isFalse);
      }
      expect(service.extractCalls, 0);
    });
  });

  group('EnergyVad', () {
    VadFrame frame(double amplitude) => VadFrame(
      pcm: pcm16Tone(sampleCount: 320, amplitude: amplitude),
      format: PcmFormat(sampleRate: 16000),
      duration: const Duration(milliseconds: 20),
    );

    test('confirms start and stop over the configured durations', () {
      final vad = EnergyVad(
        const VadConfig(
          threshold: 0.3,
          minSpeech: Duration(milliseconds: 40),
          minSilence: Duration(milliseconds: 40),
        ),
      );

      expect(vad.update(frame(0.01)).started, isFalse);
      expect(vad.update(frame(0.8)).started, isFalse);
      final started = vad.update(frame(0.8));
      expect(started.started, isTrue);
      expect(started.speech, isTrue);

      expect(vad.update(frame(0.01)).stopped, isFalse);
      final stopped = vad.update(frame(0.01));
      expect(stopped.stopped, isTrue);
      expect(stopped.speech, isFalse);

      vad.reset();
      expect(vad.update(frame(0.8)).started, isFalse);
    });
  });
}

final class _FakeNodeEmbeddingService extends SpeakerEmbeddingService {
  _FakeNodeEmbeddingService({this.matchResult});

  final String? matchResult;
  int extractCalls = 0;

  @override
  Float32List extract(Float32List pcm16le16khz) {
    extractCalls++;
    return Float32List(SpeakerEmbeddingService.embeddingDim);
  }

  @override
  String? match(
    Float32List embedding,
    Map<String, List<Float32List>> voices,
    double threshold,
  ) => matchResult;
}
