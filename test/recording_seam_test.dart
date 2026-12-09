// The recording seam: live RMS levels, raw PCM frames and the explicit
// start/stop control.

import 'package:aiui/nodes/node_sound_device.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart';

void main() {
  test(
    'captureLevel emits RMS and stopCapture closes and allows restart',
    () async {
      final backend = FakePlatformAudioBackend();
      final node = NodeSoundDevice(
        id: 'snd',
        backend: backend,
        vad: ScriptedVad(),
        clock: () => 0,
      );
      addTearDown(() async {
        await node.dispose();
        await backend.dispose();
      });
      final levels = <double>[];
      final subscription = node.captureLevel.listen(levels.add);
      addTearDown(subscription.cancel);

      final session = FakeLocalSoundSession('s1');
      await node.start(session);
      expect(node.state, LocalSoundState.listening);
      expect(backend.captureStarted, isTrue);

      backend.captureTone(sampleCount: 320, amplitude: 0.5);
      await pumpUntil(() => levels.isNotEmpty);
      expect(levels.last, closeTo(0.5, 1e-6));

      await node.stopCapture();
      expect(node.state, LocalSoundState.idle);
      expect(backend.captureStarted, isFalse);
      expect(backend.stopCaptureCalls, 1);

      await node.start(session);
      expect(node.state, LocalSoundState.listening);
      expect(backend.captureStarted, isTrue);
      expect(backend.startCaptureCalls, 2);
    },
  );

  test(
    'captureFrames publishes the same normalized PCM as the level',
    () async {
      final backend = FakePlatformAudioBackend();
      final node = NodeSoundDevice(
        id: 'snd',
        backend: backend,
        vad: ScriptedVad(),
        clock: () => 0,
      );
      addTearDown(() async {
        await node.dispose();
        await backend.dispose();
      });
      final frames = <double>[];
      final levelSubscription = node.captureLevel.listen(
        (level) => frames.add(-level),
      );
      final frameSubscription = node.captureFrames.listen(
        (frame) => frames.add(frame.samples.first),
      );
      addTearDown(levelSubscription.cancel);
      addTearDown(frameSubscription.cancel);

      await node.start(FakeLocalSoundSession('s1'));
      backend.captureTone(sampleCount: 320, amplitude: 0.5);
      await pumpUntil(() => frames.length >= 2);

      // One RMS value and one sample from the same frame; the sample is the
      // normalized tone value and the RMS is its absolute magnitude.
      expect(frames[0], closeTo(-0.5, 1e-6));
      expect(frames[1], closeTo(0.5, 1e-6));
    },
  );

  test('stopCapture is safe before any start', () async {
    final backend = FakePlatformAudioBackend();
    final node = NodeSoundDevice(
      id: 'snd',
      backend: backend,
      vad: ScriptedVad(),
    );
    addTearDown(() async {
      await node.dispose();
      await backend.dispose();
    });

    await node.stopCapture();
    expect(node.state, LocalSoundState.idle);
    expect(backend.stopCaptureCalls, 1);
  });
}
