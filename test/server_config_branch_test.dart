// The root `server_config` branch: descriptor shape, content round-trip and the
// runtime accessors used by the sync layer.

import 'dart:convert';

import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
import 'package:flutter_test/flutter_test.dart';

const String _storedDocument = '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 123,
    dirty: true,
    nodes: {
      sound_device: { type: 'sound_device', provider: 'test' },
    },
    codices: { default_id: 'default' },
    selection: { codex: 'default' },
    future_key: { nested: true },
  },
}
''';

void main() {
  test('the descriptor declares the metadata and free-form content', () {
    final descriptor = compileDescriptor(
      AppConfigSchema.descriptorSource(includeBraveTools: false),
    );
    final node = descriptor.root.children!['server_config']!;

    expect(node.type, 'object');
    expect(node.children!.keys, containsAll(<String>['revision', 'saved_at']));
    expect(node.children!['revision']!.type, 'string');
    expect(node.children!['saved_at']!.type, 'int');
    expect(node.additionalChildren?.type, 'any');

    // The server graph nodes are typed so the full-mode tree editor exposes
    // the model settings (provider, model, voice) as titled fields.
    final nodes = node.children!['nodes']!;
    expect(nodes.type, 'object');
    expect(nodes.keyPattern, '^[a-zA-Z][a-zA-Z0-9_-]{0,99}\$');
    final nodeSettings = nodes.additionalChildren!;
    expect(nodeSettings.type, 'object');
    for (final field in const <String>['provider', 'model', 'voice']) {
      final child = nodeSettings.children![field];
      expect(child, isNotNull, reason: field);
      expect(child!.type, 'string', reason: field);
      expect(child.title, isNotNull, reason: field);
    }
    expect(nodeSettings.additionalChildren?.type, 'any');
  });

  test('a server node with voice and extra fields is valid', () {
    final descriptor = compileDescriptor(
      AppConfigSchema.descriptorSource(includeBraveTools: false),
    );
    final outcome = validateDocument(<String, Object?>{
      'schema_version': 1,
      'server_config': <String, Object?>{
        'nodes': <String, Object?>{
          'qwen_live_sound_llm': <String, Object?>{
            'type': 'qwen_live_sound_llm',
            'provider': 'qwen',
            'model': 'qwen3.8-omni-flash-realtime',
            'voice': 'Chelsie',
            'outputs': <Object?>['sound_device'],
            'custom': <String, Object?>{'kept': true},
          },
          'aiui_graph': <String, Object?>{'outputs': <Object?>['sound_device']},
        },
        'future_key': <String, Object?>{'nested': true},
      },
    }, descriptor.root);
    expect(outcome.valid, isTrue, reason: outcome.issues.toString());
  });

  test(
    'the branch round-trips and the runtime exposes content + revision',
    () async {
      final runtime = await AppConfigRuntime.open(
        AppConfigBootstrapOptions.memory(
          includeBraveTools: false,
          memoryStorage: AisetMemoryStorage(initialText: _storedDocument),
        ),
      );
      addTearDown(runtime.dispose);

      expect(runtime.available, isTrue, reason: runtime.failureMessage);
      expect(runtime.serverConfigRevision, 'rev-1');
      expect(runtime.serverConfigSavedAt, 123);
      expect(runtime.serverConfigDirty, isTrue);
      expect(runtime.serverConfigContent, <String, Object?>{
        'nodes': <String, Object?>{
          'sound_device': <String, Object?>{
            'type': 'sound_device',
            'provider': 'test',
          },
        },
        'codices': <String, Object?>{'default_id': 'default'},
        'selection': <String, Object?>{'codex': 'default'},
        'future_key': <String, Object?>{'nested': true},
      });

      final written = await runtime.serverConfigStore.write(
        const ServerConfigLocalState(
          content: <String, Object?>{
            'nodes': <String, Object?>{
              'screen_chat': <String, Object?>{'type': 'screen_chat'},
            },
            'later_key': 'kept',
          },
          revision: 'rev-2',
          savedAt: 456,
          dirty: false,
        ),
      );

      expect(written, isTrue);
      expect(runtime.serverConfigRevision, 'rev-2');
      expect(runtime.serverConfigSavedAt, 456);
      expect(runtime.serverConfigDirty, isFalse);
      expect(runtime.serverConfigContent, <String, Object?>{
        'nodes': <String, Object?>{
          'screen_chat': <String, Object?>{'type': 'screen_chat'},
        },
        'later_key': 'kept',
      });
    },
  );

  test('creates the branch on a document written before it existed', () async {
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        includeBraveTools: false,
        memoryStorage: AisetMemoryStorage(initialText: '{ schema_version: 1 }'),
      ),
    );
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.serverConfig, isEmpty);

    final written = await runtime.serverConfigStore.write(
      const ServerConfigLocalState(
        content: <String, Object?>{'nodes': <String, Object?>{}},
        revision: 'rev-1',
        savedAt: 1,
      ),
    );

    expect(written, isTrue);
    expect(runtime.serverConfigRevision, 'rev-1');
    expect(runtime.serverConfigDirty, isFalse);
  });

  test('a server node voice is editable and omitted when empty', () async {
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        includeBraveTools: false,
        memoryStorage: AisetMemoryStorage(
          initialText: '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    nodes: {
      qwen_live_sound_llm: {
        type: 'qwen_live_sound_llm',
        model: 'qwen3.8-omni-flash-realtime',
        outputs: ['sound_device'],
      },
    },
  },
}
''',
        ),
      ),
    );
    addTearDown(runtime.dispose);
    expect(runtime.available, isTrue, reason: runtime.failureMessage);

    final editor = runtime.controller!.editor;
    await editor.stageOperation(
      AisetOperation(
        kind: AisetOperationKind.set,
        path: '/server_config/nodes/qwen_live_sound_llm/voice',
        valueText: jsonEncode('  Tina  '),
      ),
    );
    expect((await editor.applyPending()).status, AisetApplyStatus.applied);

    Map<String, Object?> node() =>
        ((runtime.serverConfigContent['nodes']! as Map)['qwen_live_sound_llm']!
                as Map)
            .cast<String, Object?>();
    expect(node()['voice'], 'Tina');
    expect(node()['model'], 'qwen3.8-omni-flash-realtime');
    expect(node()['outputs'], <Object?>['sound_device']);

    await editor.stageOperation(
      AisetOperation(
        kind: AisetOperationKind.set,
        path: '/server_config/nodes/qwen_live_sound_llm/voice',
        valueText: jsonEncode('   '),
      ),
    );
    expect((await editor.applyPending()).status, AisetApplyStatus.applied);
    expect(node().containsKey('voice'), isFalse);
  });
}
