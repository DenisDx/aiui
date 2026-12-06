import 'dart:convert';
import 'dart:io';

import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/settings/settings_file_picker.dart';
import 'package:aiui/settings/settings_file_picker_io.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppConfigRuntime> _openMemory({bool includeBraveTools = true}) =>
    AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(includeBraveTools: includeBraveTools),
    );

void main() {
  test(
    'opens exactly one in-memory AppConfig with the Stage 1 branches',
    () async {
      final runtime = await _openMemory();
      addTearDown(runtime.dispose);

      expect(
        runtime.available,
        isTrue,
        reason: '${runtime.failureCode}: ${runtime.failureMessage}',
      );
      expect(runtime.documentId, appConfigDocumentId);
      expect(runtime.storageLabel, 'memory');
      expect(runtime.branch.path, appConfigDocumentId);
      expect(runtime.branch.available, isTrue);

      final values = runtime.values;
      expect(values.schemaVersion, appConfigSchemaVersion);
      expect(values.root.keys, containsAll(appConfigBranches));
      expect(values.builtinEnabled['memory_read'], isTrue);
      expect(runtime.controller!.revision, isNotEmpty);
    },
  );

  test('native platform storage seeds and reads an app-private file', () async {
    final directory = Directory(
      'build/app_config_test_${DateTime.now().microsecondsSinceEpoch}',
    );
    final file = File(
      '${directory.path}${Platform.pathSeparator}settings.json5',
    );
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.platform(filePath: file.path),
      resolver: const Resolver(),
    );
    addTearDown(() async {
      await runtime.dispose();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.storageLabel, 'native_file');
    // A confirmed first run stores containers only; built-in default values
    // are not materialized into it.
    expect(file.existsSync(), isTrue);
    final seeded = file.readAsStringSync();
    expect(seeded, contains('"application"'));
    expect(seeded, isNot(contains('"language"')));

    await runtime.controller!.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/application/language',
        valueText: '"ru"',
      ),
    );
    final applied = await runtime.controller!.editor.applyPending();
    expect(applied.status, AisetApplyStatus.applied);
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), contains('"ru"'));
  });

  test(
    'a stored contradictory configuration is reported, not applied',
    () async {
      final directory = Directory(
        'build/app_config_invalid_${DateTime.now().microsecondsSinceEpoch}',
      )..createSync(recursive: true);
      final file =
          File('${directory.path}${Platform.pathSeparator}settings.json5')
            ..writeAsStringSync(
              '{ schema_version: 1, ui: { layout: { medium_min_width: 2000, '
              'expanded_min_width: 1200 } } }',
            );
      final original = file.readAsStringSync();
      final runtime = await AppConfigRuntime.open(
        AppConfigBootstrapOptions.platform(filePath: file.path),
        resolver: const Resolver(),
      );
      addTearDown(() async {
        await runtime.dispose();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });

      expect(runtime.available, isFalse);
      expect(runtime.failureCode, 'invalid_setting_config');
      expect(file.readAsStringSync(), original);
    },
  );

  test('the Web descriptor omits Brave settings from the document', () async {
    final runtime = await _openMemory(includeBraveTools: false);
    addTearDown(runtime.dispose);

    expect(runtime.values.builtinEnabled, isNot(contains('web_search')));
    final export = await runtime.controller!.export();
    expect(export.sourceText, isNot(contains('web_search')));
    expect(export.sourceText, isNot(contains('BRAVE_API_KEY')));
  });

  test(
    'export preserves the source and does not change the revision',
    () async {
      final runtime = await _openMemory();
      addTearDown(runtime.dispose);
      final controller = runtime.controller!;
      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/application/language',
          valueText: '"ru"',
        ),
      );
      final applied = await controller.editor.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      final before = controller.revision;

      final export = await controller.export();
      expect(export.exported, isTrue);
      expect(export.secretStripped, isFalse);
      expect(export.sourceText, contains('ru'));
      expect(controller.revision, before);
    },
  );

  test('explicit secret export is refused while the policy is off', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);

    final export = await runtime.controller!.export(includeSecrets: true);
    expect(export.exported, isFalse);
    expect(export.failureCode, 'export_secrets_disabled');
  });

  test('a saved file loads back to identical effective settings', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;
    await controller.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/ui/theme_mode',
        valueText: '"dark"',
      ),
    );
    expect(
      (await controller.editor.applyPending()).status,
      AisetApplyStatus.applied,
    );
    final before = controller.values.root;
    final revisionBefore = controller.revision;

    final export = await controller.export();
    final bytes = Uint8List.fromList(utf8.encode(export.sourceText!));
    final preview = await controller.previewBytes(bytes);
    expect(preview.ready, isTrue, reason: preview.failureMessage);
    expect(preview.diff!.isEmpty, isTrue);

    final commit = await controller.commit(preview);
    expect(commit.stored, isTrue, reason: commit.failureMessage);
    expect(controller.revision, revisionBefore);
    expect(controller.values.root, before);
  });

  test('invalid semantic input changes nothing', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;
    final before = controller.revision;

    const invalid = '''
{
  schema_version: 1,
  ui: { layout: { medium_min_width: 2000, expanded_min_width: 1200 } },
}
''';
    final preview = await controller.previewText(invalid);
    expect(preview.ready, isFalse);
    expect(
      preview.issues.map((issue) => issue.code),
      contains('invalid_setting'),
    );
    final commit = await controller.commit(preview);
    expect(commit.stored, isFalse);
    expect(controller.revision, before);
  });

  test('an unsupported schema version is refused', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);

    final preview = await runtime.controller!.previewText(
      '{ schema_version: 2 }',
    );
    expect(preview.ready, isFalse);
    expect(preview.failureCode, 'unsupported_schema_version');
  });

  test('bad UTF-8 and oversized imports are refused before parsing', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;

    final badEncoding = await controller.previewBytes(
      Uint8List.fromList(const <int>[0xff, 0xfe, 0xfd]),
    );
    expect(badEncoding.failureCode, 'invalid_encoding');

    final oversized = await controller.previewBytes(
      Uint8List(controller.values.maxImportBytes + 1),
    );
    expect(oversized.failureCode, 'payload_too_large');
  });

  test('a stale review is refused and the working config survives', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;
    await controller.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/ui/density',
        valueText: '"compact"',
      ),
    );
    expect(
      (await controller.editor.applyPending()).status,
      AisetApplyStatus.applied,
    );
    final export = await controller.export();
    final preview = await controller.previewText(export.sourceText!);
    expect(preview.ready, isTrue, reason: preview.failureMessage);

    await controller.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/application/language',
        valueText: '"ru"',
      ),
    );
    final applied = await controller.editor.applyPending();
    expect(applied.status, AisetApplyStatus.applied);
    final afterEdit = controller.values.root;

    final commit = await controller.commit(preview);
    expect(commit.stored, isFalse);
    expect(commit.failureCode, 'REVISION_CONFLICT');
    expect(controller.values.root, afterEdit);
  });

  test('a cancelled save picker changes nothing', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;
    final before = controller.revision;
    final picker = _RecordingPicker(saveResult: false);

    final export = await controller.exportTo(picker);
    expect(export.exported, isTrue);
    expect(export.saveOutcome, AppConfigSaveOutcome.cancelled);
    expect(export.saveCancelled, isTrue);
    expect(export.failureCode, isNull);
    expect(picker.lastText, isNotNull);
    expect(controller.revision, before);
  });

  test('a selected file is read through the injectable picker', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final picker = _RecordingPicker(
      openResult: PickedConfigFile(
        name: 'config.json5',
        bytes: utf8.encode('{ schema_version: 1 }'),
      ),
    );

    final picked = await picker.openConfig(
      maxBytes: runtime.values.maxImportBytes,
    );
    expect(picker.lastMaxBytes, runtime.values.maxImportBytes);
    final preview = await runtime.controller!.previewPicked(picked!);
    expect(preview.ready, isTrue);
  });

  test('plugin defaults are an inherited layer, user values win', () async {
    const contribution = AppConfigPluginContribution(
      pluginId: 'demo',
      path: 'plugins.demo.settings',
      fragments: <AppConfigPluginFragment>[
        AppConfigPluginFragment(
          source: "{ root: { type: 'string', title: 'Greeting' } }",
          mount: '/root/children/plugins/children/demo/children/settings/children/greeting',
        ),
      ],
      defaults: <String, Object?>{
        'ui': <String, Object?>{'theme_mode': 'dark'},
        'plugins': <String, Object?>{
          'demo': <String, Object?>{
            'settings': <String, Object?>{'greeting': 'plugin-value'},
          },
        },
      },
    );
    final runtime = await AppConfigRuntime.open(
      const AppConfigBootstrapOptions.memory(
        pluginContributions: <AppConfigPluginContribution>[contribution],
      ),
    );
    addTearDown(runtime.dispose);
    expect(runtime.available, isTrue, reason: runtime.failureMessage);

    Map<String, Object?> pluginSettings() =>
        ((runtime.values.root['plugins']! as Map<String, Object?>)['demo']!
                as Map<String, Object?>)['settings']!
            as Map<String, Object?>;
    expect(pluginSettings()['greeting'], 'plugin-value');
    final inheritedUi = runtime.values.root['ui']! as Map<String, Object?>;
    expect(inheritedUi['theme_mode'], 'dark'); // built-in default is `system`

    // The inherited value is not materialized into the exported source.
    final beforeEdit = await runtime.controller!.export();
    expect(beforeEdit.sourceText ?? '', isNot(contains('plugin-value')));

    await runtime.controller!.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/plugins/demo/settings/greeting',
        valueText: '"user-value"',
      ),
    );
    final applied = await runtime.controller!.editor.applyPending();
    expect(applied.status, AisetApplyStatus.applied);
    expect(pluginSettings()['greeting'], 'user-value');
    final exported = await runtime.controller!.export();
    expect(exported.sourceText, contains('user-value'));
    expect(exported.sourceText, isNot(contains('plugin-value')));

    // A fresh runtime with the same registered plugin keeps the user override,
    // then an import that removes it falls back to the plugin layer.
    final fresh = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        pluginContributions: const <AppConfigPluginContribution>[contribution],
        memoryStorage: AisetMemoryStorage(initialText: exported.sourceText!),
      ),
    );
    addTearDown(fresh.dispose);
    expect(fresh.available, isTrue, reason: fresh.failureMessage);
    final freshSettings =
        ((fresh.values.root['plugins']! as Map<String, Object?>)['demo']!
                as Map<String, Object?>)['settings']!
            as Map<String, Object?>;
    expect(freshSettings['greeting'], 'user-value');

    final preview = await fresh.controller!.previewText(
      '{ schema_version: 1 }',
    );
    expect(preview.ready, isTrue, reason: preview.failureMessage);
    final commit = await fresh.controller!.commit(preview);
    expect(commit.stored, isTrue, reason: commit.failureMessage);
    final afterImport =
        ((fresh.values.root['plugins']! as Map<String, Object?>)['demo']!
                as Map<String, Object?>)['settings']!
            as Map<String, Object?>;
    expect(afterImport['greeting'], 'plugin-value');
    final importedUi = fresh.values.root['ui']! as Map<String, Object?>;
    expect(importedUi['theme_mode'], 'dark');
  });

  test('the editor probe rejects a cross-field-contradicting draft', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;
    final before = controller.revision;
    final previous = controller.values.budgetFor('any').maxDurationMs;

    await controller.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/tools/budgets/defaults/max_duration_ms',
        valueText: '1000',
      ),
    );
    final applied = await controller.editor.applyPending();
    expect(applied.status, AisetApplyStatus.refused);
    expect(controller.revision, before);
    expect(controller.values.budgetFor('any').maxDurationMs, previous);
  });

  test('preview validates the effective candidate, not the raw tree', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;

    // A descriptor default supplies credential_ref, so this is valid.
    final qwen = await controller.previewText('''
{ schema_version: 1,
  providers: { qwen: { enabled: true, workspace_id: 'ws-1' } } }
''');
    expect(qwen.ready, isTrue, reason: qwen.failureMessage);

    // The default per-call timeout (30 s) contradicts a 1 s session budget
    // even though the draft itself names only max_duration_ms.
    final budget = await controller.previewText('''
{ schema_version: 1,
  tools: { budgets: { defaults: { max_duration_ms: 1000 } } } }
''');
    expect(budget.ready, isFalse);
    expect(
      budget.issues.map((issue) => issue.code),
      contains('invalid_setting'),
    );
  });

  test(
    'kept inert extensions survive review, commit and later edits',
    () async {
      final runtime = await _openMemory();
      addTearDown(runtime.dispose);
      final controller = runtime.controller!;

      const source = '''
{ schema_version: 1,
  future_branch: { answer: 42 },
  ui: { theme_mode: 'dark' } }
''';
      final preview = await controller.previewText(source);
      expect(preview.ready, isTrue, reason: preview.failureMessage);
      expect(preview.keptPointers, contains('/future_branch'));

      final commit = await controller.commit(preview);
      expect(commit.stored, isTrue, reason: commit.failureMessage);
      expect(commit.keptPointers, contains('/future_branch'));
      final exported = await controller.export();
      expect(exported.sourceText, contains('future_branch'));

      // A later ordinary load of the stored document accepts the kept node.
      final reloaded = await AppConfigRuntime.open(
        AppConfigBootstrapOptions.memory(
          memoryStorage: AisetMemoryStorage(initialText: exported.sourceText!),
        ),
      );
      addTearDown(reloaded.dispose);
      expect(reloaded.available, isTrue, reason: reloaded.failureMessage);
      expect((reloaded.values.root['future_branch']! as Map)['answer'], 42);

      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/theme_mode',
          valueText: '"light"',
        ),
      );
      final applied = await controller.editor.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      final future = controller.values.root['future_branch']! as Map;
      expect(future['answer'], 42);
    },
  );

  test(
    'an oversized picked file is refused before its payload is read',
    () async {
      final runtime = await _openMemory();
      addTearDown(runtime.dispose);
      final picker = _RecordingPicker(
        openResult: const PickedConfigFile(
          name: 'huge.json5',
          bytes: <int>[],
          oversized: true,
        ),
      );

      final picked = await picker.openConfig(
        maxBytes: runtime.values.maxImportBytes,
      );
      expect(picker.lastMaxBytes, runtime.values.maxImportBytes);
      final preview = await runtime.controller!.previewPicked(picked!);
      expect(preview.ready, isFalse);
      expect(preview.failureCode, 'payload_too_large');
    },
  );

  test('the native picker preflights File.length before reading', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('aiui/file_picker');
    final directory = Directory(
      'build/app_config_picker_${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    final file = File('${directory.path}${Platform.pathSeparator}big.json5')
      ..writeAsStringSync('0123456789');
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'openConfig') return file.path;
          return null;
        });

    const picker = NativeAppConfigFilePicker();
    final picked = await picker.openConfig(maxBytes: 4);
    expect(picked, isNotNull);
    expect(picked!.oversized, isTrue);
    expect(picked.bytes, isEmpty);
  });

  test('a plugin migration step participates in the version gate', () async {
    final storage = AisetMemoryStorage(
      initialText: '{ schema_version: 0, future_branch: { answer: 7 } }',
    );
    const contribution = AppConfigPluginContribution(
      pluginId: 'demo',
      path: 'plugins.demo.settings',
      migrations: <AppConfigPluginMigration>[
        AppConfigPluginMigration(fromVersion: 0, step: _bumpToVersionOne),
      ],
    );
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        pluginContributions: <AppConfigPluginContribution>[contribution],
        memoryStorage: storage,
      ),
      backupBeforeMigration: () async {},
    );
    addTearDown(runtime.dispose);
    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(storage.text, contains('schema_version: 1'));
    expect((runtime.values.root['future_branch']! as Map)['answer'], 7);
  });

  test('a stored older schema is migrated only after a backup', () async {
    final directory = Directory(
      'build/app_config_migration_${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    final file =
        File('${directory.path}${Platform.pathSeparator}settings.json5')
          ..writeAsStringSync(
            '{ schema_version: 0, application: { language: "en" } }',
          );
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.platform(filePath: file.path),
      resolver: const Resolver(),
      migrator: const AppConfigMigrator(
        steps: <int, AppConfigMigrationStep>{0: _bumpToVersionOne},
      ),
    );
    addTearDown(runtime.dispose);
    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(file.readAsStringSync(), contains('schema_version: 1'));
    final backups = directory
        .listSync()
        .whereType<File>()
        .where((entry) => entry.path.contains('.pre-migration-'))
        .toList();
    expect(backups, hasLength(1));
    expect(backups.single.readAsStringSync(), contains('schema_version: 0'));
  });

  test('a backend without a backup refuses to migrate', () async {
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(initialText: '{ schema_version: 0 }'),
      ),
      migrator: const AppConfigMigrator(
        steps: <int, AppConfigMigrationStep>{0: _bumpToVersionOne},
      ),
    );
    addTearDown(runtime.dispose);
    expect(runtime.available, isFalse);
    expect(runtime.failureCode, 'migration_backup_unavailable');
  });

  test(
    'a missing or throwing migration step is a value, not a throw',
    () async {
      Future<AppConfigRuntime> open({
        required AppConfigMigrator migrator,
        Future<void> Function()? backup,
      }) => AppConfigRuntime.open(
        AppConfigBootstrapOptions.memory(
          memoryStorage: AisetMemoryStorage(
            initialText: '{ schema_version: 0 }',
          ),
        ),
        migrator: migrator,
        backupBeforeMigration: backup,
      );

      final missing = await open(
        migrator: const AppConfigMigrator(),
        backup: () async {},
      );
      addTearDown(missing.dispose);
      expect(missing.available, isFalse);
      expect(missing.failureCode, 'migration_unavailable');

      final throwing = await open(
        migrator: const AppConfigMigrator(
          steps: <int, AppConfigMigrationStep>{0: _throwingStep},
        ),
        backup: () async {},
      );
      addTearDown(throwing.dispose);
      expect(throwing.available, isFalse);
      expect(throwing.failureCode, 'migration_failed');

      final failedBackup = await open(
        migrator: const AppConfigMigrator(
          steps: <int, AppConfigMigrationStep>{0: _bumpToVersionOne},
        ),
        backup: () async => throw StateError('backup failed'),
      );
      addTearDown(failedBackup.dispose);
      expect(failedBackup.available, isFalse);
      expect(failedBackup.failureCode, 'migration_backup_failed');
    },
  );

  test('a post-commit reread failure is reported, not hidden', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final base = runtime.controller!;
    final controller = AppConfigController(
      service: base.service,
      documentId: base.documentId,
      principal: base.principal,
      editor: base.editor,
      includeBraveTools: true,
      effectiveValidator: base.effectiveValidator,
      reloadEditor: () async => throw StateError('reread failed'),
    );
    final preview = await controller.previewText('{ schema_version: 1 }');
    expect(preview.ready, isTrue, reason: preview.failureMessage);
    final commit = await controller.commit(preview);
    expect(commit.stored, isTrue);
    expect(commit.refreshed, isFalse);
    expect(commit.refreshFailed, isTrue);
    expect(commit.refreshFailureCode, 'reload_failed');
  });

  test(
    'a missing platform save handler is a failed save, not a crash',
    () async {
      final runtime = await _openMemory();
      addTearDown(runtime.dispose);
      final before = runtime.controller!.revision;
      final result = await runtime.controller!.exportTo(
        const UnavailableAppConfigFilePicker(),
      );
      expect(result.exported, isTrue);
      expect(result.saveFailed, isTrue);
      expect(result.failureCode, 'picker_unavailable');
      expect(runtime.controller!.revision, before);
    },
  );

  test('a modified document round-trips into a fresh runtime', () async {
    const source = '''
// user comment survives
{
  schema_version: 1,
  application: { language: 'ru' },
  // credential reference, never the value
  providers: {
    qwen: {
      enabled: true,
      credential_ref: 'TEAM_DASHSCOPE',
      workspace_id: 'ws-team',
    },
  },
  ui: { theme_mode: 'dark' },
}
''';
    final first = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(initialText: source),
      ),
    );
    addTearDown(first.dispose);
    expect(first.available, isTrue, reason: first.failureMessage);
    final exported = await first.controller!.export();
    expect(exported.sourceText, contains('// user comment survives'));
    expect(exported.sourceText, contains('TEAM_DASHSCOPE'));

    final second = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(initialText: exported.sourceText!),
      ),
    );
    addTearDown(second.dispose);
    expect(second.available, isTrue, reason: second.failureMessage);
    expect(second.values.qwen.credentialRef, 'TEAM_DASHSCOPE');
    expect(second.values.qwen.workspaceId, 'ws-team');
    final ui = second.values.root['ui']! as Map<String, Object?>;
    expect(ui['theme_mode'], 'dark');
  });

  test('a secret-stripped export is labelled as such', () async {
    const descriptor = '''
{
  descriptor_version: '1.0',
  project: 'aiui',
  config_version: '1',
  root: {
    type: 'object',
    children: {
      schema_version: { type: 'int', default: 1 },
      api_key: { type: 'string', secret: true },
    },
  },
}
''';
    final storage = AisetMemoryStorage(
      initialText: '{ schema_version: 1, api_key: "dummy-secret" }',
    );
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: appConfigDocumentId,
      principal: Principal.demo(id: 'aiui-local-host'),
      descriptorSource: descriptor,
    ).run();
    final session = result.session!;
    final editor = AisetEditorController.fromBootstrap(session);
    final controller = AppConfigController(
      service: session.service,
      documentId: appConfigDocumentId,
      principal: session.principal,
      editor: editor,
      includeBraveTools: true,
    );
    addTearDown(controller.editor.dispose);

    final export = await controller.export();
    expect(export.exported, isTrue);
    expect(export.secretStripped, isTrue);
    expect(export.label, contains('Secret-stripped'));
    expect(export.sourceText, isNot(contains('dummy-secret')));
  });

  test('debug_secrets are stripped from every export', () async {
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(
          initialText:
              '{ schema_version: 1, policies: { export_secrets: true }, '
              'debug_secrets: { BRAVE_API_KEY: "dummy-debug-value" } }',
        ),
      ),
    );
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;

    final stripped = await controller.export();
    expect(stripped.exported, isTrue);
    expect(stripped.secretStripped, isTrue);
    expect(stripped.sourceText, isNot(contains('dummy-debug-value')));
    expect(stripped.sourceText, isNot(contains('debug_secrets')));

    // Even the explicit secret export must never emit the raw debug section.
    final explicit = await controller.export(includeSecrets: true);
    expect(explicit.exported, isTrue);
    expect(explicit.secretStripped, isTrue);
    expect(explicit.sourceText, isNot(contains('dummy-debug-value')));
    expect(explicit.sourceText, isNot(contains('debug_secrets')));
  });

  test('a debug import keeps debug_secrets for seeding', () async {
    final runtime = await _openMemory();
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;

    final preview = await controller.previewText(
      '{ schema_version: 1, '
      'debug_secrets: { BRAVE_API_KEY: "dummy-debug-value" } }',
    );
    expect(preview.ready, isTrue, reason: preview.failureMessage);
    final commit = await controller.commit(preview);
    expect(commit.stored, isTrue, reason: commit.failureMessage);
    expect(runtime.values.debugSecrets['BRAVE_API_KEY'], 'dummy-debug-value');
  });

  test('a release import strips debug_secrets', () async {
    final runtime = await AppConfigRuntime.open(
      const AppConfigBootstrapOptions.memory(debugMode: false),
    );
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;

    final preview = await controller.previewText(
      '{ schema_version: 1, '
      'debug_secrets: { BRAVE_API_KEY: "dummy-debug-value" } }',
    );
    expect(preview.ready, isTrue, reason: preview.failureMessage);
    final commit = await controller.commit(preview);
    expect(commit.stored, isTrue, reason: commit.failureMessage);
    expect(runtime.values.root.containsKey('debug_secrets'), isFalse);
    expect(
      jsonEncode(runtime.values.root),
      isNot(contains('dummy-debug-value')),
    );
  });
}

String _bumpToVersionOne(String source) =>
    source.replaceFirst(RegExp(r'schema_version:\s*0'), 'schema_version: 1');

String _throwingStep(String source) => throw StateError('step failed');

final class _RecordingPicker implements AppConfigFilePicker {
  _RecordingPicker({this.saveResult = true, this.openResult});

  final bool saveResult;
  final PickedConfigFile? openResult;
  String? lastText;
  String? lastName;

  @override
  bool get available => true;

  int? lastMaxBytes;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) async {
    lastMaxBytes = maxBytes;
    return openResult;
  }

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async {
    lastName = suggestedName;
    lastText = text;
    return saveResult;
  }
}
