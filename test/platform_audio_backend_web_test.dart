/// Structural guards for the browser audio capture path.
///
/// `lib/audio/platform_audio_backend_web.dart` imports `dart:js_interop` and
/// cannot run in the VM test runner. These checks assert the properties that
/// keep capture off the main thread and fail closed:
///
/// * capture starts through `AudioWorkletNode` with an in-memory module URL;
/// * the processor posts input samples from its `port`;
/// * an unavailable worklet falls back to `ScriptProcessorNode`;
/// * releasing the graph closes the worklet port.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String source() =>
      File('lib/audio/platform_audio_backend_web.dart').readAsStringSync();

  test('capture uses an AudioWorklet with an inline module URL', () {
    final text = source();

    expect(
      text,
      contains('addModule'),
      reason: 'the worklet module must be registered through addModule',
    );
    expect(
      text,
      contains('AudioWorkletNode'),
      reason: 'capture must use AudioWorkletNode',
    );
    expect(
      text,
      contains('createObjectURL'),
      reason: 'the processor module must be an inline Blob URL, not an asset',
    );
    expect(
      text,
      contains('application/javascript'),
      reason: 'the Blob must declare the JavaScript module type',
    );
    expect(
      text,
      contains('AudioWorkletProcessor'),
      reason: 'the module must define an AudioWorkletProcessor',
    );
    expect(
      text,
      contains('registerProcessor'),
      reason: 'the processor must be registered by name',
    );
    expect(
      text,
      contains('port.postMessage'),
      reason: 'the processor must post captured samples to the main thread',
    );
  });

  test('an unavailable worklet falls back to ScriptProcessorNode', () {
    final text = source();
    expect(
      text,
      contains('createScriptProcessor'),
      reason: 'older engines without AudioWorklet must still capture',
    );
    expect(
      text,
      contains('capture_setup_failed'),
      reason: 'a failed fallback must fail closed instead of staying silent',
    );
  });

  test('releasing the graph closes the worklet port', () {
    final text = source();
    expect(
      text,
      contains('port.onmessage = null'),
      reason: 'the message handler must be detached on release',
    );
    expect(
      text,
      contains('port.close()'),
      reason: 'the worklet port must be closed on release',
    );
  });

  test('capture failures are classified by DOMException name', () {
    final text = source();
    expect(text, contains('NotAllowedError'));
    expect(text, contains('NotFoundError'));
    expect(text, contains('NotSupportedError'));
    expect(text, contains('AudioCaptureFailure.insecureContext'));
    expect(text, contains('AudioCaptureFailure.permissionDenied'));
    expect(text, contains('AudioCaptureFailure.noDevice'));
  });
}
