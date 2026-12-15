/// Tests of the pure Web-audio logic, the native stub and the bootstrap seam.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/audio/platform_audio_backend_factory.dart';
import 'package:aiui/audio/platform_audio_backend_stub.dart';
import 'package:aiui/audio/web_audio_support.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart';

const AudioProcessingSettings _aecNsAgc = AudioProcessingSettings(
  echoCancellation: true,
  noiseSuppression: true,
  autoGainControl: true,
);

AudioBackendState _state({
  WebAudioContextStatus playback = WebAudioContextStatus.running,
  WebAudioContextStatus captureContext = WebAudioContextStatus.running,
  WebAudioCaptureStatus capture = WebAudioCaptureStatus.active,
  bool deviceFailure = false,
  bool playbackActive = false,
}) => resolveWebAudioBackendState(
  playbackContext: playback,
  captureContext: captureContext,
  capture: capture,
  deviceFailure: deviceFailure,
  playbackActive: playbackActive,
);

void main() {
  group('Web backend state derivation', () {
    test('reports deviceUnavailable for failures and a missing output', () {
      expect(_state(deviceFailure: true), AudioBackendState.deviceUnavailable);
      expect(
        _state(capture: WebAudioCaptureStatus.failed),
        AudioBackendState.deviceUnavailable,
      );
      expect(
        _state(playback: WebAudioContextStatus.unavailable),
        AudioBackendState.deviceUnavailable,
      );
      expect(
        _state(playback: WebAudioContextStatus.closed),
        AudioBackendState.deviceUnavailable,
      );
      expect(
        _state(captureContext: WebAudioContextStatus.closed),
        AudioBackendState.deviceUnavailable,
      );
    });

    test('reports suspended when capture is suspended or playback is active '
        'on a suspended context', () {
      expect(
        _state(captureContext: WebAudioContextStatus.suspended),
        AudioBackendState.suspended,
      );
      expect(
        _state(
          capture: WebAudioCaptureStatus.starting,
          captureContext: WebAudioContextStatus.suspended,
        ),
        AudioBackendState.suspended,
      );
      expect(
        _state(playback: WebAudioContextStatus.suspended, playbackActive: true),
        AudioBackendState.suspended,
      );
    });

    test('an idle suspended playback context does not stop listening', () {
      expect(
        _state(playback: WebAudioContextStatus.suspended),
        AudioBackendState.ready,
      );
      expect(
        _state(
          playback: WebAudioContextStatus.suspended,
          capture: WebAudioCaptureStatus.inactive,
          captureContext: WebAudioContextStatus.closed,
        ),
        AudioBackendState.ready,
      );
    });

    test('reports ready while running and ignores an idle capture context', () {
      expect(_state(), AudioBackendState.ready);
      expect(
        _state(
          capture: WebAudioCaptureStatus.inactive,
          captureContext: WebAudioContextStatus.closed,
        ),
        AudioBackendState.ready,
      );
    });

    test('active capture with an unavailable context is not false ready', () {
      // R7B2-03: a live capture whose context vanished is a lost device.
      expect(
        _state(
          capture: WebAudioCaptureStatus.active,
          captureContext: WebAudioContextStatus.unavailable,
        ),
        AudioBackendState.deviceUnavailable,
      );
      // The pre-context `starting` case stays distinct: no context exists yet
      // during the permission prompt, which is not a device failure.
      expect(
        _state(
          capture: WebAudioCaptureStatus.starting,
          captureContext: WebAudioContextStatus.unavailable,
        ),
        AudioBackendState.ready,
      );
    });

    test('maps AudioContext.state strings', () {
      expect(webAudioContextStatus('running'), WebAudioContextStatus.running);
      expect(
        webAudioContextStatus('suspended'),
        WebAudioContextStatus.suspended,
      );
      expect(webAudioContextStatus('closed'), WebAudioContextStatus.closed);
      expect(
        webAudioContextStatus('interrupted'),
        WebAudioContextStatus.suspended,
      );
      expect(
        webAudioContextStatus('unexpected'),
        WebAudioContextStatus.unavailable,
      );
    });
  });

  group('browser capture processing', () {
    test('never asserts echo cancellation and marks processing inferred', () {
      final info = browserCaptureProcessing(_aecNsAgc);

      expect(info.requested, _aecNsAgc);
      expect(info.effective.echoCancellation, isFalse);
      expect(info.effective.noiseSuppression, isTrue);
      expect(info.effective.autoGainControl, isTrue);
      expect(info.effectiveInferred, isTrue);
      expect(info.raw, isFalse);
      expect(info.requestSatisfied, isFalse);
      expect(info.source, 'browser_media_capture');
    });

    test('an AEC-only request is processed but never labelled raw', () {
      const requested = AudioProcessingSettings(echoCancellation: true);
      final info = browserCaptureProcessing(requested);

      expect(info.effective, const AudioProcessingSettings());
      expect(info.effectiveInferred, isTrue);
      expect(info.raw, isFalse);
      expect(info.requestSatisfied, isFalse);
    });

    test('a request with no processing is reported raw', () {
      final info = browserCaptureProcessing(const AudioProcessingSettings());

      expect(info.effective, const AudioProcessingSettings());
      expect(info.effectiveInferred, isFalse);
      expect(info.raw, isTrue);
      expect(info.requestSatisfied, isTrue);
    });

    test('an inferred NS or AGC request is never verified as satisfied', () {
      // R7B2-05: the browser cannot read back effective NS/AGC, so a matching
      // inferred flag is a guess, not a verified result.
      const ns = AudioProcessingSettings(noiseSuppression: true);
      final nsInfo = browserCaptureProcessing(ns);
      expect(nsInfo.effective.noiseSuppression, isTrue);
      expect(nsInfo.effectiveInferred, isTrue);
      expect(nsInfo.requestSatisfied, isFalse);

      const agc = AudioProcessingSettings(autoGainControl: true);
      final agcInfo = browserCaptureProcessing(agc);
      expect(agcInfo.effective.autoGainControl, isTrue);
      expect(agcInfo.effectiveInferred, isTrue);
      expect(agcInfo.requestSatisfied, isFalse);
    });

    test('processing info without an inferred flag keeps the old raw rule', () {
      const info = AudioProcessingInfo(
        requested: AudioProcessingSettings(noiseSuppression: true),
        effective: AudioProcessingSettings(noiseSuppression: true),
        source: 'fake',
      );

      expect(info.effectiveInferred, isFalse);
      expect(info.raw, isFalse);
      // A verified (non-inferred) matching result is satisfied.
      expect(info.requestSatisfied, isTrue);
    });
  });

  group('capture rate mapping', () {
    test('keeps a supported requested rate and falls back to 48 kHz', () {
      expect(supportedCaptureSampleRate(8000), 8000);
      expect(supportedCaptureSampleRate(24000), 24000);
      expect(supportedCaptureSampleRate(48000), 48000);
      expect(supportedCaptureSampleRate(44100), 48000);
      expect(supportedCaptureSampleRate(0), 48000);
    });
  });

  group('BrowserCaptureFramer', () {
    test('emits fixed 20 ms frames at 48 kHz and keeps the remainder', () {
      final framer = BrowserCaptureFramer(sampleRate: 48000, frameMs: 20);
      final input = Float32List(1000);
      for (var index = 0; index < input.length; index++) {
        input[index] = 0.5;
      }

      final first = framer.add(input, timestampMs: 10);

      expect(first, hasLength(1));
      expect(first.single.format, PcmFormat(sampleRate: 48000));
      expect(first.single.sampleCount, 960);
      expect(first.single.sampleOffset, 0);
      expect(first.single.duration, const Duration(milliseconds: 20));
      expect(framer.bufferedSamples, 40);
      expect(_firstSample(first.single.pcm), (0.5 * 32767).round());

      final second = framer.add(Float32List(920), timestampMs: 30);

      expect(second, hasLength(1));
      expect(second.single.sampleOffset, 960);
      expect(framer.bufferedSamples, 0);
    });

    test('handles a 44.1 kHz device frame size', () {
      final framer = BrowserCaptureFramer(sampleRate: 44100, frameMs: 20);
      final frames = framer.add(Float32List(882), timestampMs: 0);

      expect(frames, hasLength(1));
      expect(frames.single.sampleCount, 882);
    });

    test('clamps and replaces non-finite samples', () {
      final framer = BrowserCaptureFramer(sampleRate: 3000, frameMs: 1);
      final frames = framer.add(
        Float32List.fromList(<double>[double.nan, 2.0, -2.0]),
        timestampMs: 0,
      );

      expect(frames, hasLength(1));
      final data = ByteData.sublistView(frames.single.pcm);
      expect(data.getInt16(0, Endian.little), 0);
      expect(data.getInt16(2, Endian.little), 32767);
      expect(data.getInt16(4, Endian.little), -32767);
    });

    test('rejects non-positive or too-short frames', () {
      expect(
        () => BrowserCaptureFramer(sampleRate: 0, frameMs: 20),
        throwsArgumentError,
      );
      expect(
        () => BrowserCaptureFramer(sampleRate: 48000, frameMs: 0),
        throwsArgumentError,
      );
      expect(
        () => BrowserCaptureFramer(sampleRate: 100, frameMs: 1),
        throwsArgumentError,
      );
    });
  });

  group('BrowserCapturePipeline', () {
    test('keeps sample offsets continuous across resampling callbacks', () {
      // T7B2-01: 44.1 kHz device capture resampled to the 48 kHz descriptor.
      final pipeline = BrowserCapturePipeline(
        deviceRate: 44100,
        outputRate: 48000,
        frameMs: 20,
      );

      // An incomplete first callback emits nothing and must not advance the
      // output timeline.
      expect(pipeline.add(Float32List(400), timestampMs: 0), isEmpty);

      var expectedOffset = 0;
      var totalOutput = 0;
      void absorb(List<CapturedFrame> frames) {
        for (final frame in frames) {
          expect(frame.sampleOffset, expectedOffset);
          expect(frame.format.sampleRate, 48000);
          expectedOffset += frame.sampleCount;
          totalOutput += frame.sampleCount;
        }
      }

      // Complete the first frame, then feed several more device callbacks.
      absorb(pipeline.add(Float32List(482), timestampMs: 10));
      for (var index = 0; index < 10; index++) {
        absorb(pipeline.add(Float32List(882), timestampMs: 20 + index * 20));
      }

      expect(totalOutput, greaterThan(9000));
      expect(expectedOffset, totalOutput);
    });

    test('an identity pipeline frames without resampling', () {
      final pipeline = BrowserCapturePipeline(
        deviceRate: 48000,
        outputRate: 48000,
        frameMs: 20,
      );

      final first = pipeline.add(Float32List(960), timestampMs: 0);
      expect(first.single.sampleOffset, 0);
      expect(first.single.sampleCount, 960);

      final second = pipeline.add(Float32List(960), timestampMs: 20);
      expect(second.single.sampleOffset, 960);
    });
  });

  group('WebPlaybackTimeline', () {
    test('reports only the part reached by the context clock', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      final start = timeline.schedule(
        streamId: 'tts',
        epoch: 1,
        sampleCount: 128,
        now: 0,
      );

      expect(start, 0);
      expect(timeline.hasScheduled, isTrue);
      expect(timeline.collect(0), isEmpty);

      final partial = timeline.collect(0.0625);
      expect(partial, hasLength(1));
      expect(partial.single.streamId, 'tts');
      expect(partial.single.epoch, 1);
      expect(partial.single.playedSamples, 64);

      expect(timeline.collect(0.0625), isEmpty);

      final complete = timeline.collect(0.25);
      expect(complete, hasLength(1));
      expect(complete.single.playedSamples, 128);
      expect(timeline.hasScheduled, isFalse);
      expect(timeline.isEmpty, isFalse);
    });

    test('schedules chunks back to back and tracks streams independently', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      timeline.schedule(streamId: 'a', epoch: 0, sampleCount: 128, now: 0);
      final second = timeline.schedule(
        streamId: 'b',
        epoch: 0,
        sampleCount: 128,
        now: 0,
      );

      expect(second, closeTo(0.125, 1e-9));
      final progress = timeline.collect(0.1875);
      expect(progress, hasLength(2));
      expect(progress[0].streamId, 'a');
      expect(progress[0].playedSamples, 128);
      expect(progress[1].streamId, 'b');
      expect(progress[1].playedSamples, 64);
    });

    test('two chunks in one stream account exactly at the boundary and stop', () {
      // T7B2-01: same-stream two-chunk boundary, partial second chunk and stop.
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      timeline.schedule(streamId: 'tts', epoch: 7, sampleCount: 128, now: 0);
      timeline.schedule(streamId: 'tts', epoch: 7, sampleCount: 128, now: 0);

      // Exact end of the first chunk: 128 samples, second not started.
      expect(timeline.collect(0.125).single.playedSamples, 128);
      // Partway through the second chunk.
      expect(timeline.collect(0.1875).single.playedSamples, 192);
      // Stop reports the rest and clears.
      expect(timeline.stop(0.25).single.playedSamples, 256);
      expect(timeline.hasScheduled, isFalse);
      expect(timeline.isEmpty, isTrue);
    });

    test('reports the scheduled-unplayed backlog', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      timeline.schedule(streamId: 'tts', epoch: 0, sampleCount: 128, now: 0);
      timeline.schedule(streamId: 'tts', epoch: 0, sampleCount: 128, now: 0);

      expect(timeline.scheduledUnplayed(0), 256);
      expect(timeline.scheduledUnplayed(0.0625), 192);
      expect(timeline.scheduledUnplayed(0.25), 0);
    });

    test('a final chunk releases its timeline', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      timeline.schedule(
        streamId: 'tts',
        epoch: 2,
        sampleCount: 128,
        now: 0,
        finalChunk: true,
      );

      final progress = timeline.collect(0.25);

      expect(progress.single.playedSamples, 128);
      expect(timeline.isEmpty, isTrue);
      expect(timeline.hasScheduled, isFalse);
    });

    test('stop reports the voiced part and discards pending chunks', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      timeline.schedule(streamId: 'tts', epoch: 3, sampleCount: 128, now: 0);
      expect(timeline.collect(0.0625).single.playedSamples, 64);

      final finalProgress = timeline.stop(0.09375);

      expect(finalProgress.single.playedSamples, 96);
      expect(timeline.isEmpty, isTrue);
      final restart = timeline.schedule(
        streamId: 'tts',
        epoch: 4,
        sampleCount: 128,
        now: 0.5,
      );
      expect(restart, closeTo(0.5, 1e-9));
      expect(timeline.collect(0.625).single.playedSamples, 128);
    });

    test('an explicit final marker releases a stream with no final chunk', () {
      // N7B2-01: an empty model end produces no finalChunk, and an overflowed
      // final tail loses it. The explicit marker still releases the timeline.
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      timeline.schedule(streamId: 'tts', epoch: 9, sampleCount: 128, now: 0);

      timeline.markFinal(streamId: 'tts', epoch: 9);

      expect(timeline.collect(0.25).single.playedSamples, 128);
      expect(timeline.isEmpty, isTrue);
      expect(timeline.hasScheduled, isFalse);
    });

    test('an end marker for an unknown stream is a harmless no-op', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);

      timeline.markFinal(streamId: 'tts', epoch: 0);

      expect(timeline.isEmpty, isTrue);
      expect(timeline.hasScheduled, isFalse);
    });

    test('long-session stream-id reuse does not accumulate timelines', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);

      for (var epoch = 0; epoch < 100; epoch++) {
        final now = epoch * 0.5;
        timeline.schedule(
          streamId: 'tts',
          epoch: epoch,
          sampleCount: 128,
          now: now,
        );
        timeline.markFinal(streamId: 'tts', epoch: epoch);
        expect(timeline.collect(now + 0.25), hasLength(1));
        // Only streams still playing are retained; a completed stream is freed.
        expect(timeline.isEmpty, isTrue);
      }
    });

    test('a rejected reservation leaves no backlog, progress or cursor', () {
      // N7B2-02: rollback of the exact failed reservation.
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      final start = timeline.schedule(
        streamId: 'tts',
        epoch: 0,
        sampleCount: 128,
        now: 0,
      );

      timeline.rollback(streamId: 'tts', epoch: 0, start: start);

      expect(timeline.isEmpty, isTrue);
      expect(timeline.hasScheduled, isFalse);
      expect(timeline.scheduledUnplayed(0), 0);
      expect(timeline.collect(1.0), isEmpty);

      // The cursor was restored: the next chunk starts at the current time.
      final next = timeline.schedule(
        streamId: 'tts',
        epoch: 0,
        sampleCount: 128,
        now: 0,
      );
      expect(next, 0);
    });

    test('rollback ignores a start that is not the last reservation', () {
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      final first = timeline.schedule(
        streamId: 'tts',
        epoch: 0,
        sampleCount: 128,
        now: 0,
      );
      timeline.schedule(streamId: 'tts', epoch: 0, sampleCount: 128, now: 0);

      timeline.rollback(streamId: 'tts', epoch: 0, start: first);

      expect(timeline.scheduledUnplayed(0), 256);
    });

    test('rejects invalid rates and empty chunks', () {
      expect(() => WebPlaybackTimeline(sampleRate: 0), throwsArgumentError);
      final timeline = WebPlaybackTimeline(sampleRate: 1024);
      expect(
        () => timeline.schedule(
          streamId: 'tts',
          epoch: 0,
          sampleCount: 0,
          now: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('WebAudioBackend lifecycle', () {
    test(
      'a second start supersedes a pending first start without leaking it',
      () async {
        final driver = _FakeWebAudioDriver();
        final backend = WebAudioBackend(driver: driver);
        addTearDown(backend.dispose);

        final first = backend.startCapture(
          request: _captureRequest(),
          onFrame: (_) {},
          onGap: (_) {},
          onError: (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        final second = backend.startCapture(
          request: _captureRequest(),
          onFrame: (_) {},
          onGap: (_) {},
          onError: (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        expect(driver.captureOpens, hasLength(2));

        final firstStream = _FakeCaptureStream();
        final secondStream = _FakeCaptureStream();
        driver.captureOpens.elementAt(1).complete(secondStream);
        await second;
        expect(backend.state, AudioBackendState.ready);
        expect(driver.graphs, hasLength(1));

        driver.captureOpens.elementAt(0).complete(firstStream);
        await expectLater(first, throwsA(isA<CaptureSupersededException>()));

        expect(firstStream.stopped, isTrue);
        expect(secondStream.stopped, isFalse);
        expect(driver.graphs, hasLength(1));
      },
    );

    test('stop during the permission wait aborts the late stream', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);
      addTearDown(backend.dispose);

      final start = backend.startCapture(
        request: _captureRequest(),
        onFrame: (_) {},
        onGap: (_) {},
        onError: (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      expect(driver.captureOpens, hasLength(1));

      await backend.stopCapture();

      final lateStream = _FakeCaptureStream();
      driver.captureOpens.first.complete(lateStream);
      await expectLater(start, throwsA(isA<CaptureSupersededException>()));

      expect(lateStream.stopped, isTrue);
      expect(driver.buildCalls, 0);
      expect(backend.state, AudioBackendState.ready);
    });

    test('dispose during the permission wait aborts the late stream', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);

      final start = backend.startCapture(
        request: _captureRequest(),
        onFrame: (_) {},
        onGap: (_) {},
        onError: (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      expect(driver.captureOpens, hasLength(1));

      final disposing = backend.dispose();
      final lateStream = _FakeCaptureStream();
      driver.captureOpens.first.complete(lateStream);
      await expectLater(start, throwsA(isA<CaptureSupersededException>()));
      await disposing;

      expect(lateStream.stopped, isTrue);
      expect(driver.buildCalls, 0);
    });

    test(
      'a setup failure stops the stream and reports the device unavailable',
      () async {
        // R7B2-02: any exception after acquiring the stream must fail closed.
        final driver = _FakeWebAudioDriver()
          ..buildError = StateError('graph setup failed');
        final backend = WebAudioBackend(driver: driver);
        addTearDown(backend.dispose);

        final start = backend.startCapture(
          request: _captureRequest(),
          onFrame: (_) {},
          onGap: (_) {},
          onError: (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        final stream = _FakeCaptureStream();
        driver.captureOpens.first.complete(stream);

        await expectLater(start, throwsA(isA<StateError>()));
        expect(stream.stopped, isTrue);
        expect(driver.buildCalls, 1);
        expect(backend.state, AudioBackendState.deviceUnavailable);
      },
    );

    test('a terminal playback-context close tears down playback', () async {
      // R7B2-04: external close with pending sources must cancel the timer,
      // stop sources, clear the timeline and publish deviceUnavailable.
      final driver = _FakeWebAudioDriver(
        playbackFormat: PcmFormat(
          sampleRate: 16000,
          sampleFormat: PcmSampleFormat.f32le,
        ),
      );
      final timers = <_FakeTimer>[];
      final backend = WebAudioBackend(
        driver: driver,
        timerFactory: (interval, tick) {
          final timer = _FakeTimer(tick);
          timers.add(timer);
          return timer;
        },
      );
      addTearDown(backend.dispose);
      final states = <AudioBackendState>[];
      final subscription = backend.stateChanges.listen(states.add);
      addTearDown(subscription.cancel);

      final samples = _encodeFloat32(Float32List(128));
      await backend.play(
        PlaybackChunk(
          pcm: samples,
          format: driver.playbackFormat,
          streamId: 'tts',
          epoch: 0,
          frameTs: 0,
        ),
      );
      await backend.play(
        PlaybackChunk(
          pcm: samples,
          format: driver.playbackFormat,
          streamId: 'tts',
          epoch: 0,
          frameTs: 8,
          finalChunk: true,
        ),
      );
      expect(driver.sources, hasLength(2));
      expect(timers, hasLength(1));
      expect(backend.scheduledUnplayedSamples, 256);

      driver.playbackContextStatus = WebAudioContextStatus.closed;
      await Future<void>.delayed(Duration.zero);

      expect(timers.single.cancelled, isTrue);
      expect(
        driver.sources.every((source) => source.stopped && source.disconnected),
        isTrue,
      );
      expect(backend.scheduledUnplayedSamples, 0);
      expect(backend.state, AudioBackendState.deviceUnavailable);
      expect(states, contains(AudioBackendState.deviceUnavailable));
    });

    test('a scheduling failure rolls back the reservation and admits the next '
        'chunk', () async {
      // N7B2-02: a rejected source must not leave phantom backlog that later
      // counts as played or blocks the next valid chunk.
      final driver = _FakeWebAudioDriver(
        playbackFormat: PcmFormat(
          sampleRate: 1024,
          sampleFormat: PcmSampleFormat.f32le,
        ),
      );
      final timers = <_FakeTimer>[];
      final backend = WebAudioBackend(
        driver: driver,
        timerFactory: (interval, tick) {
          final timer = _FakeTimer(tick);
          timers.add(timer);
          return timer;
        },
      );
      addTearDown(backend.dispose);
      final progress = <PlaybackProgress>[];
      backend.setPlaybackProgressCallback(progress.add);
      PlaybackChunk chunk() => PlaybackChunk(
        pcm: _encodeFloat32(Float32List(128)),
        format: driver.playbackFormat,
        streamId: 'tts',
        epoch: 0,
        frameTs: 0,
      );

      driver.scheduleError = StateError('scheduling failed');
      driver.scheduleFailures = 1;
      await expectLater(backend.play(chunk()), throwsA(isA<StateError>()));

      expect(driver.sources, isEmpty);
      expect(timers, isEmpty);
      expect(backend.scheduledUnplayedSamples, 0);
      expect(progress, isEmpty);

      await backend.play(chunk());

      expect(driver.scheduledStarts.single, 0.0);
      expect(backend.scheduledUnplayedSamples, 128);

      driver.currentTime = 0.125;
      timers.single.tick();
      expect(progress.single.playedSamples, 128);
      expect(progress.single.streamId, 'tts');
    });

    test('a stop that completes a pending open with an error surfaces '
        'superseded', () async {
      // N7B2-03: the browser error is not the result of a superseded start.
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);
      addTearDown(backend.dispose);

      final start = backend.startCapture(
        request: _captureRequest(),
        onFrame: (_) {},
        onGap: (_) {},
        onError: (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      await backend.stopCapture();
      driver.captureOpens.first.completeError(StateError('permission denied'));

      await expectLater(start, throwsA(isA<CaptureSupersededException>()));
    });

    test('a dispose that completes a pending open with an error surfaces '
        'superseded', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);

      final start = backend.startCapture(
        request: _captureRequest(),
        onFrame: (_) {},
        onGap: (_) {},
        onError: (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      final disposing = backend.dispose();
      driver.captureOpens.first.completeError(StateError('permission denied'));

      await expectLater(start, throwsA(isA<CaptureSupersededException>()));
      await disposing;
    });

    test('a genuine open failure surfaces the original error', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);
      addTearDown(backend.dispose);

      final start = backend.startCapture(
        request: _captureRequest(),
        onFrame: (_) {},
        onGap: (_) {},
        onError: (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      final error = StateError('permission denied');
      driver.captureOpens.first.completeError(error);

      await expectLater(start, throwsA(same(error)));
      expect(backend.state, AudioBackendState.deviceUnavailable);
    });

    test('a classified capture failure keeps its reason', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);
      addTearDown(backend.dispose);

      final start = backend.startCapture(
        request: _captureRequest(),
        onFrame: (_) {},
        onGap: (_) {},
        onError: (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      driver.captureOpens.first.completeError(
        const AudioCaptureException(
          AudioCaptureFailure.permissionDenied,
          'blocked',
        ),
      );

      await expectLater(
        start,
        throwsA(
          isA<AudioCaptureException>().having(
            (error) => error.reason,
            'reason',
            AudioCaptureFailure.permissionDenied,
          ),
        ),
      );
      expect(backend.state, AudioBackendState.deviceUnavailable);
    });

    test(
      'a setup failure superseded during cleanup surfaces superseded',
      () async {
        // N7B2-03 on the fail-closed path: cleanup awaiting close() lets a stop
        // win, so the caller sees supersession, not the setup error.
        final driver = _FakeWebAudioDriver();
        final stream = _FakeCaptureStream();
        late WebAudioBackend backend;
        final graph = _FakeCaptureGraph(deviceRate: 0);
        graph.onClose = () => unawaited(backend.stopCapture());
        driver.graphFactory = () => graph;
        backend = WebAudioBackend(driver: driver);
        addTearDown(backend.dispose);

        final start = backend.startCapture(
          request: _captureRequest(),
          onFrame: (_) {},
          onGap: (_) {},
          onError: (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        driver.captureOpens.first.complete(stream);

        await expectLater(start, throwsA(isA<CaptureSupersededException>()));
        expect(graph.closed, isTrue);
        expect(stream.stopped, isTrue);
      },
    );
  });

  group('device diagnostics seam', () {
    test('reports driver media-device availability and permission grants', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);
      addTearDown(backend.dispose);

      expect(backend.mediaDevicesAvailable, isTrue);
      driver.mediaDevicesAvailable = false;
      expect(backend.mediaDevicesAvailable, isFalse);
      expect(await backend.requestCapturePermission(), isFalse);
      expect(driver.permissionRequests, 0);

      driver.mediaDevicesAvailable = true;
      driver.permissionGranted = false;
      expect(await backend.requestCapturePermission(), isFalse);
      driver.permissionGranted = true;
      expect(await backend.requestCapturePermission(), isTrue);
      expect(driver.permissionRequests, 2);

      // Classified browser failures keep their reason through the backend.
      driver.permissionError = const AudioCaptureException(
        AudioCaptureFailure.permissionDenied,
        'blocked',
      );
      await expectLater(
        backend.requestCapturePermission(),
        throwsA(
          isA<AudioCaptureException>().having(
            (error) => error.reason,
            'reason',
            AudioCaptureFailure.permissionDenied,
          ),
        ),
      );
      driver.permissionError = null;
    });

    test('forwards device-change notifications from the driver', () async {
      final driver = _FakeWebAudioDriver();
      final backend = WebAudioBackend(driver: driver);
      addTearDown(backend.dispose);

      final changes = <void>[];
      final subscription = backend.deviceChanges.listen(changes.add);

      driver.emitDeviceChange();
      driver.emitDeviceChange();
      await Future<void>.delayed(Duration.zero);

      expect(changes, hasLength(2));
      await subscription.cancel();
    });

    test('a disposed backend reports no media devices', () async {
      final backend = WebAudioBackend(driver: _FakeWebAudioDriver());
      await backend.dispose();
      expect(backend.mediaDevicesAvailable, isFalse);
    });
  });

  group('native stub backend', () {
    test('is explicitly unavailable and fails capture/playback', () async {
      const backend = UnavailablePlatformAudioBackend();

      expect(backend.playbackFormat.sampleRate, 24000);
      expect(backend.state, AudioBackendState.deviceUnavailable);
      expect(backend.mediaDevicesAvailable, isTrue);
      expect(await backend.requestCapturePermission(), isFalse);
      expect(await backend.deviceChanges.toList(), isEmpty);
      expect(
        await backend.stateChanges.first,
        AudioBackendState.deviceUnavailable,
      );
      await expectLater(
        backend.startCapture(
          request: AudioCaptureRequest(format: PcmFormat(sampleRate: 16000)),
          onFrame: (_) {},
          onGap: (_) {},
          onError: (_) {},
        ),
        throwsA(isA<UnsupportedError>()),
      );
      await expectLater(
        backend.play(
          PlaybackChunk(
            pcm: Uint8List(0),
            format: PcmFormat(sampleRate: 16000),
            streamId: 'tts',
            epoch: 0,
            frameTs: 0,
          ),
        ),
        throwsA(isA<UnsupportedError>()),
      );
      await backend.stopCapture();
      await backend.stopPlayback();
      backend.setPlaybackProgressCallback((_) {});
      backend.setPlaybackProgressCallback(null);
    });
  });

  group('platform factory', () {
    test('selects the stub on a non-Web test platform', () {
      final backend = createPlatformAudioBackend();

      expect(backend, isA<UnavailablePlatformAudioBackend>());
      expect(backend.state, AudioBackendState.deviceUnavailable);
    });

    test('an injected backend wins over the platform factory', () {
      final fake = FakePlatformAudioBackend();

      expect(createPlatformAudioBackend(override: fake), same(fake));
    });
  });

  group('bootstrap composition seam', () {
    test('registers a lazy PlatformAudioBackend standard service', () async {
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
      );

      final backend = runtime.registry.services.get<PlatformAudioBackend>();
      expect(backend, isA<UnavailablePlatformAudioBackend>());
      expect(backend.state, AudioBackendState.deviceUnavailable);

      await runtime.dispose();
    });

    test('an injected backend becomes the resolved service', () async {
      final fake = FakePlatformAudioBackend();
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        platformAudioBackend: fake,
      );

      expect(runtime.registry.services.get<PlatformAudioBackend>(), same(fake));

      await runtime.dispose();
      await fake.dispose();
    });
  });
}

int _firstSample(Uint8List pcm) =>
    ByteData.sublistView(pcm).getInt16(0, Endian.little);

AudioCaptureRequest _captureRequest({int sampleRate = 16000}) =>
    AudioCaptureRequest(format: PcmFormat(sampleRate: sampleRate));

Uint8List _encodeFloat32(Float32List samples) {
  final bytes = Uint8List(samples.length * 4);
  final data = ByteData.sublistView(bytes);
  for (var index = 0; index < samples.length; index++) {
    data.setFloat32(index * 4, samples[index], Endian.little);
  }
  return bytes;
}

final class _FakeCaptureStream implements WebCaptureStream {
  bool stopped = false;

  @override
  int get trackCount => 1;

  @override
  Future<void> stop() async {
    stopped = true;
  }
}

final class _FakeCaptureGraph implements WebCaptureGraph {
  _FakeCaptureGraph({this.deviceRate = 48000});

  @override
  final int deviceRate;
  WebAudioContextStatus status = WebAudioContextStatus.running;
  bool closed = false;
  void Function()? onClose;

  @override
  WebAudioContextStatus get contextStatus => status;

  @override
  Future<void> close() async {
    closed = true;
    onClose?.call();
  }
}

final class _FakePlaybackSource implements WebPlaybackSource {
  bool stopped = false;
  bool disconnected = false;

  @override
  void stop() => stopped = true;

  @override
  void disconnect() => disconnected = true;
}

final class _FakeTimer implements WebAudioTimer {
  _FakeTimer(this.tick);

  final void Function() tick;
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;
}

final class _FakeWebAudioDriver implements WebAudioDriver {
  _FakeWebAudioDriver({
    PcmFormat? playbackFormat,
    bool outputAvailable = true,
    WebAudioContextStatus playbackStatus = WebAudioContextStatus.running,
  }) : _playbackFormat =
           playbackFormat ??
           PcmFormat(sampleRate: 16000, sampleFormat: PcmSampleFormat.f32le),
       // ignore: prefer_initializing_formals
       _outputAvailable = outputAvailable,
       // ignore: prefer_initializing_formals
       _playbackStatus = playbackStatus;

  final PcmFormat _playbackFormat;
  bool _outputAvailable;
  WebAudioContextStatus _playbackStatus;
  void Function()? _playbackChanged;

  double currentTime = 0;
  int buildCalls = 0;
  Object? buildError;
  _FakeCaptureGraph Function()? graphFactory;

  /// When set, the next [schedulePlayback] calls throw it.
  Object? scheduleError;
  int scheduleFailures = 0;

  /// Start times accepted by [schedulePlayback], in order.
  final List<double> scheduledStarts = <double>[];

  final Queue<Completer<WebCaptureStream>> captureOpens =
      Queue<Completer<WebCaptureStream>>();
  final List<_FakeCaptureGraph> graphs = <_FakeCaptureGraph>[];
  final List<void Function(Float32List, int)> _sampleSinks =
      <void Function(Float32List, int)>[];
  final List<_FakePlaybackSource> sources = <_FakePlaybackSource>[];

  @override
  PcmFormat get playbackFormat => _playbackFormat;

  @override
  bool get outputAvailable => _outputAvailable;

  set outputAvailable(bool value) => _outputAvailable = value;

  @override
  WebAudioContextStatus get playbackContextStatus => _playbackStatus;

  set playbackContextStatus(WebAudioContextStatus value) {
    _playbackStatus = value;
    _playbackChanged?.call();
  }

  @override
  double get playbackCurrentTime => currentTime;

  @override
  set onPlaybackContextChanged(void Function()? callback) {
    _playbackChanged = callback;
  }

  @override
  void resumePlayback() {}

  /// Whether `navigator.mediaDevices` is available in this context.
  @override
  bool mediaDevicesAvailable = true;

  /// Number of [requestCapturePermission] calls.
  int permissionRequests = 0;

  /// Result reported by [requestCapturePermission].
  bool permissionGranted = true;

  /// When set, [requestCapturePermission] throws it.
  Object? permissionError;

  final StreamController<void> _deviceChanges =
      StreamController<void>.broadcast();

  @override
  Stream<void> get deviceChanges => _deviceChanges.stream;

  /// Emits one device-change notification.
  void emitDeviceChange() => _deviceChanges.add(null);

  @override
  Future<bool> requestCapturePermission() async {
    permissionRequests++;
    final error = permissionError;
    if (error != null) throw error;
    return permissionGranted;
  }

  /// Devices returned by [enumerateDevices].
  List<AudioDevice> devices = const <AudioDevice>[];

  /// Last device passed to [setPlaybackDevice].
  String? playbackDeviceId;

  @override
  Future<List<AudioDevice>> enumerateDevices() async => devices;

  @override
  Future<void> setPlaybackDevice(String? deviceId) async {
    playbackDeviceId = deviceId;
  }

  @override
  WebPlaybackSource schedulePlayback(Float32List samples, double startSeconds) {
    if (scheduleFailures > 0) {
      scheduleFailures--;
      throw scheduleError ?? StateError('playback scheduling failed');
    }
    scheduledStarts.add(startSeconds);
    final source = _FakePlaybackSource();
    sources.add(source);
    return source;
  }

  @override
  Future<void> closePlayback() async {
    _outputAvailable = false;
  }

  @override
  Future<WebCaptureStream> openCapture(AudioCaptureRequest request) {
    final completer = Completer<WebCaptureStream>();
    captureOpens.add(completer);
    return completer.future;
  }

  @override
  WebCaptureGraph buildCapture({
    required WebCaptureStream stream,
    required AudioCaptureRequest request,
    required void Function(Float32List samples, int timestampMs) onSamples,
    required void Function(String code) onLost,
    required void Function() onContextChanged,
  }) {
    buildCalls++;
    final error = buildError;
    if (error != null) throw error;
    final graph = graphFactory?.call() ?? _FakeCaptureGraph();
    graphs.add(graph);
    _sampleSinks.add(onSamples);
    return graph;
  }
}
