import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/settings/app_config_tools.dart';
import 'package:aiui/tools/mcp/mcp_config.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

const String _invalidLayout =
    '{ schema_version: 1, ui: { layout: { medium_min_width: 2000, '
    'expanded_min_width: 1200 } } }';

void main() {
  test(
    'F-1: an unusable document exposes its rules and can be repaired',
    () async {
      final storage = AisetMemoryStorage(initialText: _invalidLayout);
      final runtime = await AppConfigRuntime.open(
        AppConfigBootstrapOptions.memory(memoryStorage: storage),
      );
      addTearDown(runtime.dispose);

      expect(runtime.available, isFalse);
      expect(runtime.failureCode, 'invalid_setting_config');
      expect(runtime.issues, isNotEmpty);
      expect(runtime.issues.map((issue) => issue.path), contains('/ui/layout'));

      final repair = await runtime.repairText('{ schema_version: 1 }');
      expect(repair.stored, isTrue, reason: repair.failureMessage);
      expect(repair.repaired, isTrue, reason: repair.failureMessage);
      expect(runtime.available, isTrue);
      expect(runtime.values.root, contains('ui'));
    },
  );

  test('F-1: a descriptor-invalid document is repairable too', () async {
    final storage = AisetMemoryStorage(
      initialText: '{ schema_version: 1, application: "not an object" }',
    );
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(memoryStorage: storage),
    );
    addTearDown(runtime.dispose);

    expect(runtime.available, isFalse);
    expect(runtime.canRepair, isTrue);

    final repair = await runtime.repairText('{ schema_version: 1 }');
    expect(repair.stored, isTrue, reason: repair.failureMessage);
    expect(repair.repaired, isTrue, reason: repair.failureMessage);
    expect(runtime.available, isTrue);
  });

  test('an invalid repair candidate changes nothing', () async {
    final storage = AisetMemoryStorage(initialText: _invalidLayout);
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(memoryStorage: storage),
    );
    addTearDown(runtime.dispose);
    final before = storage.text;

    final repair = await runtime.repairText(_invalidLayout);
    expect(repair.stored, isFalse);
    expect(repair.repaired, isFalse);
    expect(repair.issues, isNotEmpty);
    expect(storage.text, before);
    expect(runtime.available, isFalse);
  });

  test('imported MCP servers are unapproved and approvals persist', () async {
    final runtime = await AppConfigRuntime.open(
      const AppConfigBootstrapOptions.memory(),
    );
    addTearDown(runtime.dispose);
    final controller = runtime.controller!;

    final preview = await controller.previewText('''
{ schema_version: 1,
  tools: { mcp: { servers: [
    { id: 'remote', host: 'example.test', approved: true }
  ] } } }
''');
    expect(preview.ready, isTrue, reason: preview.failureMessage);
    // The import-safety rewrite removed the incoming approval.
    final committed = await controller.commit(preview);
    expect(committed.stored, isTrue, reason: committed.failureMessage);
    expect(runtime.values.mcpServers.single.approved, isFalse);
    expect(
      mcpServersFrom(runtime.values).single.approval,
      McpApprovalState.unapproved,
    );

    await controller.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/tools/mcp/servers/0/approved',
        valueText: 'true',
      ),
    );
    final applied = await controller.editor.applyPending();
    expect(applied.status, AisetApplyStatus.applied);
    expect(runtime.values.mcpServers.single.approved, isTrue);
    expect(
      mcpServersFrom(runtime.values).single.approval,
      McpApprovalState.approved,
    );

    // The approval is in the one AppConfig document and survives a restart.
    final exported = await controller.export();
    final reopened = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(initialText: exported.sourceText!),
      ),
    );
    addTearDown(reopened.dispose);
    expect(reopened.values.mcpServers.single.approved, isTrue);
  });

  test('F-4: withPlugins merges host contributions and tool names', () {
    const host = AppConfigPluginContribution(
      pluginId: 'host',
      path: 'plugins.host.settings',
      defaults: <String, Object?>{
        'ui': <String, Object?>{'density': 'compact'},
      },
    );
    const derived = AppConfigPluginContribution(
      pluginId: 'derived',
      path: 'plugins.derived.settings',
    );
    const options = AppConfigBootstrapOptions.memory(
      pluginContributions: <AppConfigPluginContribution>[host],
      toolNames: <String>['host_tool'],
    );

    final merged = options.withPlugins(
      contributions: const <AppConfigPluginContribution>[derived],
      registeredToolNames: const <String>['derived_tool'],
    );
    expect(
      merged.pluginContributions.map((entry) => entry.pluginId),
      containsAll(<String>['host', 'derived']),
    );
    expect(
      merged.toolNames,
      containsAll(<String>['host_tool', 'derived_tool']),
    );
  });

  test('F-3: an unavailable runtime still shows plugin mount-layer values', () {
    const contribution = AppConfigPluginContribution(
      pluginId: 'demo',
      path: 'plugins.demo.settings',
      defaults: <String, Object?>{
        'ui': <String, Object?>{'density': 'compact'},
      },
    );
    final runtime = AppConfigRuntime.unavailable(
      options: const AppConfigBootstrapOptions.memory(
        pluginContributions: <AppConfigPluginContribution>[contribution],
      ),
      documentId: appConfigDocumentId,
      descriptorSource: AppConfigSchema.descriptorSource(
        includeBraveTools: true,
      ),
      storageLabel: 'unavailable',
      failureCode: 'test',
      failureMessage: 'test',
    );

    final ui = runtime.values.root['ui']! as Map<String, Object?>;
    expect(ui['density'], 'compact');
  });
}
