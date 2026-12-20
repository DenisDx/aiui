import 'dart:convert';

import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/settings/debug_config.dart';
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
      expect(keys, <String>{
        'schema_version',
        'revision',
        'timestamp',
        ...appConfigBranches,
        ...appConfigDebugBranches,
      });
      expect(
        keys.length,
        appConfigBranches.length + appConfigDebugBranches.length + 3,
      );
    });

    test('the store/restore version fields default to zero', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      for (final path in const <String>['/revision', '/timestamp']) {
        final node = descriptor.nodeAt(path);
        expect(node, isNotNull, reason: path);
        expect(node!.type, 'int');
        expect(node.defaultValue, 0);
        expect(node.minimum, 0);
      }
      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      expect(defaults['revision'], 0);
      expect(defaults['timestamp'], 0);
      expect(
        AppConfigValues.fromRoot(const <String, Object?>{}).configRevision,
        0,
      );
      expect(
        AppConfigValues.fromRoot(const <String, Object?>{}).configTimestamp,
        0,
      );
      final configured = AppConfigValues.fromRoot(<String, Object?>{
        'revision': 3,
        'timestamp': 1700000000000,
      });
      expect(configured.configRevision, 3);
      expect(configured.configTimestamp, 1700000000000);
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

    test('application declares timezone, location and display name', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      for (final path in const <String>[
        '/application/timezone',
        '/application/location',
        '/application/name',
      ]) {
        final node = descriptor.nodeAt(path);
        expect(node, isNotNull, reason: path);
        expect(node!.type, 'string', reason: path);
      }
      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      final application = defaults['application']! as Map<String, Object?>;
      expect(application['timezone'], '');
      expect(application['location'], '');
      expect(application['name'], 'Aiui');

      final values = AppConfigValues.fromRoot(<String, Object?>{
        'schema_version': 1,
        'application': <String, Object?>{
          'name': '  ',
          'timezone': 'Europe/Moscow',
          'location': 'Moscow',
        },
      });
      expect(values.applicationName, 'Aiui');
      expect(values.timezone, 'Europe/Moscow');
      expect(values.location, 'Moscow');
    });

    test('the Qwen model is a free-text string with known ids in the hint', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final node = descriptor.nodeAt('/providers/qwen/model');
      expect(node, isNotNull);
      expect(node!.type, 'string');
      expect(node.enumValues, isNull);
      final description = node.description!.resolve(language: 'en');
      expect(description, contains(qwenDefaultModel));
      expect(description, contains(qwenLiveModel));
    });

    test('the descriptor declares the working-area width settings', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      for (final path in const <String>[
        '/ui/layout/max_width_px',
        '/ui/layout/width_percent',
      ]) {
        final node = descriptor.nodeAt(path);
        expect(node, isNotNull, reason: path);
        expect(node!.type, 'int', reason: path);
      }
      expect(descriptor.nodeAt('/ui/layout')!.children!.keys, <String>[
        'medium_min_width',
        'expanded_min_width',
        'max_width_px',
        'width_percent',
        'content_max_width',
        'conversation_max_width',
        'secondary_panel_width',
      ]);
    });

    test('the descriptor declares the panel gap spacing token', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final node = descriptor.nodeAt('/ui/spacing/panel_gap');
      expect(node, isNotNull);
      expect(node!.type, 'number');
      expect(node.defaultValue, 8);
      expect(node.minimum, 0);
      expect(node.maximum, 96);
      expect(node.apply, 'live');

      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      final spacing =
          ((defaults['ui']! as Map<String, Object?>)['spacing']!)
              as Map<String, Object?>;
      expect(spacing['panel_gap'], 8.0);
    });

    test('sync check interval defaults to one hour', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final node = descriptor.nodeAt('/sync/check_interval_ms');
      expect(node, isNotNull);
      expect(node!.type, 'int');
      expect(node.defaultValue, 3600000);
      expect(node.minimum, 0);
      expect(node.apply, 'live');

      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      final sync = defaults['sync']! as Map<String, Object?>;
      expect(sync['check_interval_ms'], 3600000);
      expect(
        AppConfigValues.fromRoot(const <String, Object?>{}).syncCheckIntervalMs,
        3600000,
      );
      expect(
        AppConfigValues.fromRoot(<String, Object?>{
          'sync': <String, Object?>{'check_interval_ms': 0},
        }).syncCheckIntervalMs,
        0,
      );
      expect(
        AppConfigValues.fromRoot(<String, Object?>{
          'sync': <String, Object?>{'check_interval_ms': -5},
        }).syncCheckIntervalMs,
        3600000,
      );
    });

    test('the model event log is a normal diagnostics setting', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      expect(
        descriptor.root.children!['diagnostics']!.children!['model_events_log'],
        isNotNull,
      );
      expect(
        descriptor.root.children!['debug']!.children!['model_events_log'],
        isNull,
      );
      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      final values = AppConfigValues.fromRoot(
        defaults,
        includeBraveTools: true,
      );
      expect(values.modelEventsLog, isFalse);
    });

    test('the server endpoint is a user-facing setting', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final node = descriptor.nodeAt('/server/endpoint');
      expect(node, isNotNull);
      expect(node!.type, 'string');
      expect(node.defaultValue, 'https://aiui.services');
      expect(node.minLength, 0);
      expect(node.apply, 'restart');
      expect(node.title!.resolve(language: 'en'), 'Server endpoint');
      expect(
        node.description!.resolve(language: 'en'),
        contains('https://aiui.services'),
      );

      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      expect(
        (defaults['server']! as Map<String, Object?>)['endpoint'],
        'https://aiui.services',
      );
      expect(
        AppConfigValues.fromRoot(
          defaults,
          includeBraveTools: true,
        ).serverEndpoint,
        'https://aiui.services',
      );
      expect(
        AppConfigValues.fromRoot(<String, Object?>{
          'server': <String, Object?>{'endpoint': ' https://example.test '},
        }, includeBraveTools: true).serverEndpoint,
        'https://example.test',
      );
      expect(
        AppConfigValues.fromRoot(<String, Object?>{
          'server': <String, Object?>{'endpoint': '   '},
        }, includeBraveTools: true).serverEndpoint,
        isNull,
      );
      expect(
        AppConfigValues.fromRoot(
          <String, Object?>{},
          includeBraveTools: true,
        ).serverEndpoint,
        'https://aiui.services',
      );
    });

    test('the nodes branch is a free-form node settings map', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final nodes = descriptor.nodeAt('/nodes');
      expect(nodes, isNotNull);
      expect(nodes!.type, 'object');

      // Common fields are typed; type-specific extras (recording, provider,
      // model) are accepted as additional children rather than rejected.
      final outcome = validateDocument(<String, Object?>{
        'schema_version': 1,
        'nodes': <String, Object?>{
          'mic1': <String, Object?>{
            'type': 'sound_device',
            'enabled': false,
            'tags': <Object?>['input'],
            'outputs': <Object?>['model1'],
            'recording': 'Built-in Microphone',
          },
          'model1': <String, Object?>{
            'type': 'qwen_live_sound_llm',
            'provider': 'Qwen Audio Live',
            'model': 'qwen-audio-4.0-realtime-preview',
            'outputs': <Object?>['mic1'],
          },
        },
      }, descriptor.root);
      expect(outcome.valid, isTrue, reason: outcome.issues.toString());

      final defaults = AppConfigSchema.defaults(includeBraveTools: true);
      expect(defaults['nodes'], isA<Map<String, Object?>>());
      expect(
        (defaults['nodes']! as Map<String, Object?>).keys,
        containsAll(<String>['aiui_graph', 'sound_device', 'screen_chat']),
      );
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

    test('declares the adaptive working-area width settings', () {
      final map = defaults();
      final ui = map['ui']! as Map<String, Object?>;
      final layout = ui['layout']! as Map<String, Object?>;
      expect(layout['max_width_px'], 600);
      expect(layout['width_percent'], 100);

      final values = AppConfigValues.fromRoot(map, includeBraveTools: true);
      expect(values.uiLayout['max_width_px'], 600);
      expect(values.uiLayout['width_percent'], 100);
    });

    test('declares panel order and visibility settings', () {
      final map = defaults();
      final ui = map['ui']! as Map<String, Object?>;
      final panels = ui['panels']! as Map<String, Object?>;
      expect(panels['order'], <Object?>[
        'record',
        'tokens_turn',
        'tokens_total',
        'server',
      ]);
      expect(panels['hidden'], isEmpty);

      final values = AppConfigValues.fromRoot(map, includeBraveTools: true);
      expect(values.uiPanelOrder, <String>[
        'record',
        'tokens_turn',
        'tokens_total',
        'server',
      ]);
      expect(values.uiHiddenPanels, isEmpty);

      final descriptor = AppConfigSchema.descriptorSource(
        includeBraveTools: true,
      );
      expect(descriptor, contains('"panels"'));
      expect(descriptor, contains('"order"'));
      expect(descriptor, contains('"hidden"'));
    });

    test('rejects barge-in with audio disabled', () {
      final map = defaults();
      (map['audio']! as Map<String, Object?>)['enabled'] = false;
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(issues.map((issue) => issue.path), contains('/barge_in/enabled'));
    });

    test('declares the diarization settings and resolves safe defaults', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      final enabled = descriptor.nodeAt('/diarization/enabled');
      expect(enabled, isNotNull);
      expect(enabled!.type, 'bool');
      expect(enabled.defaultValue, isFalse);
      expect(enabled.apply, 'live');
      for (final entry in <String, num>{
        'threshold': 0.65,
        'min_audio_seconds': 2.5,
        'max_audio_seconds': 10,
      }.entries) {
        final node = descriptor.nodeAt('/diarization/${entry.key}');
        expect(node, isNotNull, reason: entry.key);
        expect(node!.type, 'number', reason: entry.key);
        expect(node.defaultValue, entry.value, reason: entry.key);
        expect(node.apply, 'live', reason: entry.key);
        expect(node.title, isNotNull, reason: entry.key);
        expect(node.description, isNotNull, reason: entry.key);
      }

      final map = defaults();
      final section = map['diarization']! as Map<String, Object?>;
      expect(section, <String, Object?>{
        'enabled': false,
        'threshold': 0.65,
        'min_audio_seconds': 2.5,
        'max_audio_seconds': 10.0,
        'voices': <Object?>[],
      });

      final absent = AppConfigValues.fromRoot(const <String, Object?>{});
      expect(absent.diarizationEnabled, isFalse);
      expect(absent.diarizationThreshold, 0.65);
      expect(absent.diarizationMinAudioSeconds, 2.5);
      expect(absent.diarizationMaxAudioSeconds, 10);

      final configured = AppConfigValues.fromRoot(<String, Object?>{
        'diarization': <String, Object?>{
          'enabled': true,
          'threshold': 0.8,
          'min_audio_seconds': 3.5,
          'max_audio_seconds': 12.5,
        },
      });
      expect(configured.diarizationEnabled, isTrue);
      expect(configured.diarizationThreshold, 0.8);
      expect(configured.diarizationMinAudioSeconds, 3.5);
      expect(configured.diarizationMaxAudioSeconds, 12.5);

      final invalid = AppConfigValues.fromRoot(<String, Object?>{
        'diarization': <String, Object?>{
          'enabled': 'yes',
          'threshold': 1.5,
          'min_audio_seconds': 0,
          'max_audio_seconds': -1,
        },
      });
      expect(invalid.diarizationEnabled, isFalse);
      expect(invalid.diarizationThreshold, 0.65);
      expect(invalid.diarizationMinAudioSeconds, 2.5);
      expect(invalid.diarizationMaxAudioSeconds, 10);

      final nonFinite = AppConfigValues.fromRoot(<String, Object?>{
        'diarization': <String, Object?>{
          'threshold': double.nan,
          'min_audio_seconds': double.infinity,
          'max_audio_seconds': 'broken',
        },
      });
      expect(nonFinite.diarizationThreshold, 0.65);
      expect(nonFinite.diarizationMinAudioSeconds, 2.5);
      expect(nonFinite.diarizationMaxAudioSeconds, 10);
    });

    test('an enabled Realtime Qwen provider requires a workspace', () {
      final map = defaults();
      final qwen =
          ((map['providers']! as Map<String, Object?>)['qwen']!)
              as Map<String, Object?>;
      qwen['enabled'] = true;
      qwen['model'] = qwenDefaultModel;
      final issues = AppConfigSchema.validateMap(map, includeBraveTools: true);
      expect(
        issues.map((issue) => issue.path),
        contains('/providers/qwen/workspace_id'),
      );
    });

    test('rejects an enabled Live Qwen provider without a workspace', () {
      final map = defaults();
      final qwen =
          ((map['providers']! as Map<String, Object?>)['qwen']!)
              as Map<String, Object?>;
      qwen['enabled'] = true;
      qwen['model'] = qwenLiveModel;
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

  group('debug configuration', () {
    test('the descriptor declares the debug branches', () {
      final descriptor = compileDescriptor(
        AppConfigSchema.descriptorSource(includeBraveTools: true),
      );
      expect(descriptor.nodeAt('/debug/server_base_url'), isNotNull);
      expect(descriptor.nodeAt('/debug/server_api_token_ref'), isNotNull);
      // The model event log moved to the normal diagnostics branch.
      expect(
        descriptor.root.children!['debug']!.children!['model_events_log'],
        isNull,
      );
      final secrets = descriptor.nodeAt('/debug_secrets');
      expect(secrets, isNotNull);
      // The whole section is a secret subtree, so export always omits it.
      expect(secrets!.secret, isTrue);
    });

    test('debug secrets are limited to the supported names', () {
      final values = AppConfigValues.fromRoot(<String, Object?>{
        'debug_secrets': <String, Object?>{
          'DASHSCOPE_API_KEY': 'dummy-dashscope',
          'BRAVE_API_KEY': 'dummy-brave',
          'AIUI_SERVER_API_TOKEN': 'dummy-server',
          'ARBITRARY_KEY': 'ignored',
        },
      }, includeBraveTools: true);

      expect(values.debugSecrets, <String, String>{
        'DASHSCOPE_API_KEY': 'dummy-dashscope',
        'BRAVE_API_KEY': 'dummy-brave',
        'AIUI_SERVER_API_TOKEN': 'dummy-server',
      });
    });

    test('the server API token reference defaults and is configurable', () {
      const defaultName = 'AIUI_SERVER_API_TOKEN';
      final defaults = AppConfigValues.fromRoot(
        const <String, Object?>{},
        includeBraveTools: true,
      );
      expect(defaults.serverApiTokenRef, defaultName);
      expect(defaults.credentialRefs[defaultName], defaultName);

      final configured = AppConfigValues.fromRoot(<String, Object?>{
        'debug': <String, Object?>{'server_api_token_ref': 'CUSTOM_SERVER'},
      }, includeBraveTools: true);
      expect(configured.serverApiTokenRef, 'CUSTOM_SERVER');
      expect(configured.credentialRefs[defaultName], 'CUSTOM_SERVER');
    });

    test('an empty or invalid debug server URL resolves to null', () {
      String? base(Object? value) => AppConfigValues.fromRoot(<String, Object?>{
        'debug': <String, Object?>{'server_base_url': value},
      }, includeBraveTools: true).debugServerBaseUrl;

      expect(base('http://localhost:8081'), 'http://localhost:8081');
      expect(base('  '), isNull);
      expect(base(null), isNull);
      expect(parseDebugServerOrigin('http://localhost:8081')!.port, 8081);
      expect(
        parseDebugServerOrigin('https://192.168.1.5:8443')!.host,
        '192.168.1.5',
      );
      expect(parseDebugServerOrigin('http://localhost:8081/path'), isNull);
      expect(parseDebugServerOrigin('ftp://localhost:8081'), isNull);
      expect(parseDebugServerOrigin(''), isNull);
    });

    test('the model event log defaults to off and is configurable', () {
      final defaults = AppConfigValues.fromRoot(
        const <String, Object?>{},
        includeBraveTools: true,
      );
      expect(defaults.modelEventsLog, isFalse);

      final enabled = AppConfigValues.fromRoot(<String, Object?>{
        'diagnostics': <String, Object?>{'model_events_log': true},
      }, includeBraveTools: true);
      expect(enabled.modelEventsLog, isTrue);

      // A pre-move document still controls the log via the legacy location.
      final legacy = AppConfigValues.fromRoot(<String, Object?>{
        'debug': <String, Object?>{'model_events_log': true},
      }, includeBraveTools: true);
      expect(legacy.modelEventsLog, isTrue);

      // An explicit value in the new location wins over the legacy one.
      final overridden = AppConfigValues.fromRoot(<String, Object?>{
        'debug': <String, Object?>{'model_events_log': true},
        'diagnostics': <String, Object?>{'model_events_log': false},
      }, includeBraveTools: true);
      expect(overridden.modelEventsLog, isFalse);
    });
  });
}

String _toVersionTwo(String text) =>
    text.replaceFirst('"schema_version": 1', '"schema_version": 2');
