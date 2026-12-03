import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

/// Connection proof for aiset-flutter (SPEC 10, 15 step 8 readiness).
///
/// This is not a feature: it shows that the path dependencies resolve, that
/// `aiset_core` parses JSON5 losslessly, and that an
/// [AisetEditorController] can be built over a real bootstrap session and
/// commit one edit through the pipeline.
const String _settings = '''
{
  // Comments and formatting are part of the stored source.
  player: {
    volume: 3,
    subtitle_languages: ["en", "ru"],
  },
}
''';

const String _descriptor = '''
{
  descriptor_version: "1.0",
  project: "aiui-skeleton",
  config_version: "1",
  root: {
    type: "object",
    title: "Settings",
    children: {
      player: {
        type: "object",
        title: "Player",
        children: {
          volume: {
            type: "int",
            default: 3,
            minimum: 0,
            maximum: 10,
            apply: "live",
            title: "Volume",
          },
          subtitle_languages: {
            type: "array",
            title: "Subtitle languages",
            children: { type: "string" },
          },
        },
      },
    },
  },
}
''';

void main() {
  test('aiset_core parses JSON5 losslessly', () {
    final document = parse(_settings);

    expect(document.toSource(), _settings);
    expect(document.storedValue(document.find('/player/volume')), 3);
  });

  test('aiset_flutter builds a controller over a bootstrap session', () async {
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(absent: true)),
      documentId: 'aiui.settings',
      principal: Principal.demo(),
      descriptorSource: _descriptor,
      seedText: _settings,
    ).run();

    expect(
      result.outcome,
      AisetBootstrapOutcome.seeded,
      reason: '${result.summary} ${result.failure ?? ''}',
    );
    final session = result.session;
    expect(session, isNotNull);

    final controller = AisetEditorController.fromBootstrap(session!);
    addTearDown(controller.dispose);

    expect(controller.snapshot?.effectiveAtPointer('/player/volume'), 3);

    await controller.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/player/volume',
        valueText: '7',
      ),
    );
    final outcome = await controller.applyPending();

    expect(
      outcome.status,
      AisetApplyStatus.applied,
      reason: '${outcome.failure}',
    );
    expect(controller.snapshot?.effectiveAtPointer('/player/volume'), 7);
  });
}
