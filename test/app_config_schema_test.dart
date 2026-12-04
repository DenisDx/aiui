import 'dart:convert';

import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppConfig descriptor', () {
    test('compiles and declares exactly the Stage 1 branches', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );

      expect(descriptor.project, 'aiui');
      expect(descriptor.configVersion, '$appConfigSchemaVersion');
      final keys = descriptor.root.children!.keys.toSet();
      expect(keys, <String>{'schema_version', ...appConfigBranches});
      expect(keys.length, appConfigBranches.length + 1);
    });

    test('omits Brave branches on Web', () {
      final native = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final web = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: false),
      );
      final nativeTools = native.root.children!['tools']!.children!;
      final webTools = web.root.children!['tools']!.children!;

      expect(nativeTools.keys, contains('web_search'));
      expect(nativeTools.keys, contains('web_fetch'));
      expect(webTools.keys, isNot(contains('web_search')));
      expect(webTools.keys, isNot(contains('web_fetch')));
      expect(webTools.keys, contains('mcp'));
      expect(webTools.keys, contains('budgets'));
    });

    test('the defaults validate against the descriptor', () {
      for (final includeBrave in const <bool>[true, false]) {
        final descriptor = compileDescriptor(
          AppConfigSchema.descriptorSource(includeBraveTools: includeBrave),
        );
        final defaults = AppConfigSchema.defaults(
          includeBraveTools: includeBrave,
        );
        final outcome = validateDocument(defaults, descriptor.root);
        expect(
          outcome.valid,
          isTrue,
          reason: outcome.issues.map((issue) => issue.toString()).join('\n'),
        );
        expect(
          AppConfigSchema.validateMap(
            defaults,
            includeBraveTools: includeBrave,
          ),
          isEmpty,
        );
      }
    });

    test('registered plugins extend the descriptor and tool declarations', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(
          includeBraveTools: true,
          pluginIds: const <String>['demo'],
          toolNames: const <String>['echo', 'memory_read'],
        ),
      );
      expect(descriptor.nodeAt('/plugins/demo/enabled'), isNotNull);
      expect(descriptor.nodeAt('/plugins/demo/settings'), isNotNull);
      expect(descriptor.nodeAt('/tools/echo/enabled'), isNotNull);
      expect(descriptor.nodeAt('/tools/memory_read/enabled'), isNotNull);
    });

    test('unknown extensions are preserved as inert data', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final outcome = validateDocument(<String, Object?>{
        'schema_version': 1,
        'future_branch': <String, Object?>{'answer': 42},
        'ui': <String, Object?>{'future_field': true},
      }, descriptor.root);
      expect(outcome.valid, isTrue, reason: outcome.issues.toString());
    });
  });

  group('semantic validity rules', () {
    Map<String, Object?> defaults({bool brave = true}) =>
        AppConfigSchema.defaults(includeBraveTools: brave);

    test('plugin mount layers are update and the main document wins', () {
      final layered = applyMountLayers(
        <String, Object?>{
          'ui': <String, Object?>{'theme_mode': 'dark'},
        },
        <MountLayer>[
          MountLayer(
            owner: 'demo',
            target: '',
            source: jsonEncode(<String, Object?>{
              'ui': <String, Object?>{
                'theme_mode': 'light',
                'density': 'compact',
              },
            }),
          ),
        ],
      );
      final values = AppConfigValues.fromRoot(
        layered.tree,
        includeBraveTools: true,
      );
      final ui = values.root['ui']! as Map<String, Object?>;
      expect(ui['theme_mode'], 'dark');
      expect(ui['density'], 'compact');
    });

    test('rejects contradictory layout widths', () {
      final map = defaults();
      final ui = map['ui']! as Map<String, Object?>;
      final layout = ui['layout']! as Map<String, Object?>;
      layout['medium_min_width'] = 1200;
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(issues.map((issue) => issue.code), contains('invalid_setting'));
      expect(issues.map((issue) => issue.path), contains('/ui/layout'));
    });

    test('rejects barge-in with audio disabled', () {
      final map = defaults();
      (map['audio']! as Map<String, Object?>)['enabled'] = false;
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(issues.map((issue) => issue.path), contains('/barge_in/enabled'));
    });

    test('rejects an enabled Qwen provider without a workspace', () {
      final map = defaults();
      final qwen =
          ((map['providers']! as Map<String, Object?>)['qwen']!)
              as Map<String, Object?>;
      qwen['enabled'] = true;
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(
        issues.map((issue) => issue.path),
        contains('/providers/qwen/workspace_id'),
      );
    });

    test('rejects duplicate MCP server ids', () {
      final map = defaults();
      final tools = map['tools']! as Map<String, Object?>;
      final mcp = tools['mcp']! as Map<String, Object?>;
      mcp['servers'] = <Object?>[
        <String, Object?>{'id': 'same', 'host': 'a', 'path': '/mcp'},
        <String, Object?>{'id': 'same', 'host': 'b', 'path': '/mcp'},
      ];
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(issues.map((issue) => issue.code), contains('invalid_setting'));
    });

    test('rejects a timeout larger than the duration budget', () {
      final map = defaults();
      final tools = map['tools']! as Map<String, Object?>;
      final budgets = tools['budgets']! as Map<String, Object?>;
      final perTool = budgets['per_tool']! as Map<String, Object?>;
      perTool['web_fetch'] = <String, Object?>{
        'max_duration_ms': 1000,
        'timeout_ms': 2000,
      };
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(
        issues.map((issue) => issue.path),
        contains('/tools/budgets/per_tool/web_fetch'),
      );
    });

    test('rejects Brave settings on Web', () {
      final map = defaults();
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: false);
      expect(issues.map((issue) => issue.code), contains('platform_policy'));
    });

    test('rejects reserved activation and execution modes', () {
      final map = defaults();
      (map['execution']! as Map<String, Object?>)['mode'] = 'hybrid';
      (map['activation']! as Map<String, Object?>)['mode'] = 'wake_phrase';
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(
        issues.where((issue) => issue.code == 'unsupported_capability').length,
        2,
      );
      expect(
        issues.map((issue) => issue.path),
        contains('/activation/phrases'),
      );
    });
  });

  group('schema migration', () {
    test('a newer version is refused', () async {
      const migrator = AppConfigMigrator(currentVersion: 1);
      var backedUp = false;
      await expectLater(
        migrator.migrate(
          '{}',
          fromVersion: 2,
          backup: () async => backedUp = true,
        ),
        throwsA(
          isA<AppConfigMigrationException>().having(
            (error) => error.code,
            'code',
            'unsupported_schema_version',
          ),
        ),
      );
      expect(backedUp, isFalse);
    });

    test('a backup runs once before the first step', () async {
      const migrator = AppConfigMigrator(
        currentVersion: 2,
        steps: <int, AppConfigMigrationStep>{1: _toVersionTwo},
      );
      var backups = 0;
      final result = await migrator.migrate(
        '{"schema_version": 1}',
        fromVersion: 1,
        backup: () async => backups++,
      );
      expect(backups, 1);
      expect(result, contains('"schema_version": 2'));
    });

    test('a missing step refuses after the backup', () async {
      const migrator = AppConfigMigrator(currentVersion: 2);
      var backups = 0;
      await expectLater(
        migrator.migrate('{}', fromVersion: 1, backup: () async => backups++),
        throwsA(
          isA<AppConfigMigrationException>().having(
            (error) => error.code,
            'code',
            'migration_unavailable',
          ),
        ),
      );
      expect(backups, 1);
    });
  });
}

String _toVersionTwo(String text) =>
    text.replaceFirst('"schema_version": 1', '"schema_version": 2');
