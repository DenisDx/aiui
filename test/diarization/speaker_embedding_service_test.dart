import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:aiui/diarization/speaker_embedding_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Locates the sherpa_onnx_linux native library directory for the host.
///
/// Flutter tests do not link the Flutter plugin's native library into the test
/// binary, so the binding must be initialized with an explicit path.
String? _findSherpaOnnxLibDir() {
  if (!Platform.isLinux) {
    return null;
  }
  final configFile = File('.dart_tool/package_config.json');
  if (!configFile.existsSync()) {
    return null;
  }
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  for (final package in config['packages'] as List<dynamic>) {
    if (package is Map && package['name'] == 'sherpa_onnx_linux') {
      final root = Uri.parse(package['rootUri'] as String).toFilePath();
      for (final arch in const ['x64', 'aarch64']) {
        final dir = '$root/linux/$arch';
        if (File('$dir/libsherpa-onnx-c-api.so').existsSync()) {
          return dir;
        }
      }
    }
  }
  return null;
}

/// 2 s of a 440 Hz sine followed by 1 s of silence at 16 kHz.
Float32List _syntheticAudio() {
  final samples = Float32List(16000 * 3);
  const speechEnd = 16000 * 2;
  for (var i = 0; i < speechEnd; i++) {
    final t = i / 16000;
    samples[i] = 0.3 * sin(2 * pi * 440 * t);
  }
  return samples;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final libDir = _findSherpaOnnxLibDir();
  final skipReason = libDir == null
      ? 'sherpa-onnx native library is not available on this host'
      : null;
  late SpeakerEmbeddingService service;

  setUpAll(() async {
    if (libDir != null) {
      await sherpa.initBindingsAsync(libDir);
    }
  });

  setUp(() {
    service = SpeakerEmbeddingService();
  });

  tearDown(() {
    service.dispose();
  });

  test('initialize is idempotent and extracts a 192-dim embedding', () async {
    await Future.wait([service.initialize(), service.initialize()]);
    final embedding = service.extract(_syntheticAudio());
    expect(embedding, isA<Float32List>());
    expect(embedding.length, SpeakerEmbeddingService.embeddingDim);
    expect(embedding.any((value) => value.isFinite && value != 0), isTrue);
  }, skip: skipReason);

  test(
    'match returns null with no voices and matches an identical voice',
    () async {
      await service.initialize();
      final embedding = service.extract(_syntheticAudio());
      expect(
        service.match(embedding, const <String, List<Float32List>>{}, 0.65),
        isNull,
      );
      expect(
        service.match(embedding, {'alice': <Float32List>[]}, 0.65),
        isNull,
      );
      expect(
        service.match(embedding, {
          'alice': [embedding],
        }, 0.65),
        'alice',
      );
    },
    skip: skipReason,
  );

  test('dispose releases resources and rejects later use', () async {
    await service.initialize();
    service.dispose();
    expect(() => service.extract(Float32List(1600)), throwsStateError);
    expect(
      () => service.match(
        Float32List(SpeakerEmbeddingService.embeddingDim),
        const <String, List<Float32List>>{},
        0.65,
      ),
      throwsStateError,
    );
    await expectLater(service.initialize(), throwsStateError);
  }, skip: skipReason);
}
