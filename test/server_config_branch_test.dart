// The root `server_config` branch: descriptor shape, content round-trip and the
// runtime accessors used by the sync layer.

import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiset_core/aiset_core.dart';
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
}
