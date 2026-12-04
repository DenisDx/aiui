/// The application shell: the prepared chat demo plus the main menu.
///
/// The menu provides the required §10.3 configuration actions and the MCP
/// approval screen, and it lists plugin-contributed menu items/screens
/// (SPEC §11.9). Save/load dialogs are thin over [AppConfigController]; the
/// configuration layer performs every validation, diff and commit.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../app/bootstrap.dart';
import '../settings/app_config_runtime.dart';
import 'chat_demo.dart';
import 'mcp_servers_page.dart';
import 'settings_page.dart';

/// The application shell widget.
class AiuiShell extends StatefulWidget {
  /// Creates the shell over [runtime]; `null` renders the standalone demo.
  const AiuiShell({super.key, this.runtime});

  /// The assembled application runtime.
  final AiuiRuntime? runtime;

  @override
  State<AiuiShell> createState() => _AiuiShellState();
}

class _AiuiShellState extends State<AiuiShell> {
  AiuiRuntime? get _runtime => widget.runtime;

  List<Widget> _appBarActions() {
    final runtime = _runtime;
    if (runtime == null) return const <Widget>[];
    return <Widget>[
      PopupMenuButton<String>(
        key: const Key('aiui-menu'),
        icon: const Icon(Icons.menu),
        onSelected: _onMenuSelected,
        itemBuilder: (context) => <PopupMenuEntry<String>>[
          const PopupMenuItem<String>(
            key: Key('aiui-menu-settings'),
            value: 'settings',
            child: Text('Settings…'),
          ),
          const PopupMenuItem<String>(
            key: Key('aiui-menu-save'),
            value: 'save',
            child: Text('Save configuration…'),
          ),
          const PopupMenuItem<String>(
            key: Key('aiui-menu-load'),
            value: 'load',
            child: Text('Load configuration…'),
          ),
          const PopupMenuItem<String>(
            key: Key('aiui-menu-mcp'),
            value: 'mcp',
            child: Text('MCP servers…'),
          ),
          if (runtime.registry.menuItems.isNotEmpty) const PopupMenuDivider(),
          for (final item in runtime.registry.menuItems)
            PopupMenuItem<String>(
              key: Key('aiui-menu-${item.id}'),
              value: 'route:${item.route}',
              child: Text(item.labelKey),
            ),
        ],
      ),
    ];
  }

  Future<void> _onMenuSelected(String value) async {
    final runtime = _runtime;
    if (runtime == null || !mounted) return;
    if (value == 'settings') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => SettingsScreen(
            appConfig: runtime.appConfig,
            registry: runtime.registry,
            filePicker: runtime.configFilePicker,
          ),
        ),
      );
      if (mounted) setState(() {});
      return;
    }
    if (value == 'mcp') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => McpServersScreen(appConfig: runtime.appConfig),
        ),
      );
      return;
    }
    if (value == 'save') {
      await _saveConfiguration(runtime);
      return;
    }
    if (value == 'load') {
      await _loadConfiguration(runtime);
      return;
    }
    if (value.startsWith('route:')) {
      await _openPluginScreen(runtime, value.substring('route:'.length));
    }
  }

  Future<void> _saveConfiguration(AiuiRuntime runtime) async {
    final controller = runtime.appConfig.controller;
    if (controller == null) {
      await _showMessage(
        'Configuration unavailable',
        runtime.appConfig.failureMessage ??
            'The stored configuration is not usable; save is disabled.',
      );
      return;
    }
    final revision = controller.revision;
    final export = await controller.exportTo(runtime.configFilePicker);
    if (!mounted) return;
    if (!export.exported) {
      await _showMessage(
        'Configuration not exported',
        export.failureMessage ?? 'The configuration could not be exported.',
      );
      return;
    }
    final lines = <String>[
      export.label,
      switch (export.saveOutcome) {
        AppConfigSaveOutcome.saved => 'Saved through the platform dialog.',
        AppConfigSaveOutcome.cancelled =>
          'The save dialog was cancelled; nothing changed.',
        AppConfigSaveOutcome.failed =>
          export.saveFailureMessage ?? 'The platform save dialog failed.',
        AppConfigSaveOutcome.notRequested => 'No save dialog was requested.',
      },
      'Stored configuration: ${export.saveOutcome == AppConfigSaveOutcome.saved ? 'saved file only; the document was not changed' : 'unchanged'}.',
      'Applied settings: unchanged. Saving does not apply or activate settings.',
      if (revision.isNotEmpty) 'Document revision: $revision',
    ];
    await _showMessage(
      export.saved ? 'Configuration saved' : 'Configuration export',
      lines.join('\n'),
    );
  }

  Future<void> _loadConfiguration(AiuiRuntime runtime) async {
    final controller = runtime.appConfig.controller;
    if (controller == null) {
      await _showMessage(
        'Configuration unavailable',
        runtime.appConfig.failureMessage ??
            'The stored configuration is not usable; repair it from '
                'Settings.',
      );
      return;
    }
    final file = await runtime.configFilePicker.openConfig(
      maxBytes: controller.values.maxImportBytes,
    );
    if (file == null || !mounted) return;
    if (file.oversized) {
      await _showMessage(
        'Import refused',
        'The selected file exceeds the configured import size limit. Nothing '
            'changed.',
      );
      return;
    }
    final preview = await controller.previewPicked(file);
    if (!mounted) return;
    if (!preview.ready) {
      await _showImportRefusal(preview);
      return;
    }
    final confirmed = await _showImportReview(file.name, preview);
    if (confirmed != true || !mounted) return;
    final result = await controller.commit(preview);
    if (!mounted) return;
    await _showImportResult(result);
  }

  Future<void> _showImportRefusal(AppConfigImportPreview preview) async {
    final lines = <String>[
      preview.failureMessage ?? 'The candidate was refused.',
      'Nothing changed: the stored document and the active settings were not '
          'modified.',
      for (final issue in preview.issues)
        '${issue.path.isEmpty ? '/' : issue.path}: ${issue.message}',
      for (final issue in preview.validationIssues)
        '${issue.path.isEmpty ? '/' : issue.path}: ${issue.message}',
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('load-refused-dialog'),
        title: const Text('Import refused'),
        content: SingleChildScrollView(child: Text(lines.join('\n\n'))),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showImportReview(
    String fileName,
    AppConfigImportPreview preview,
  ) {
    final diff = preview.diff!;
    final lines = <String>[
      'File: $fileName',
      'Whole-document import: this replaces the entire configuration.',
      if (preview.migrated) 'The source was migrated to the current version.',
      '',
      'Changes (paths only; values are never shown):',
      if (diff.added.isNotEmpty) 'Added: ${diff.added.join(', ')}',
      if (diff.changed.isNotEmpty) 'Changed: ${diff.changed.join(', ')}',
      if (diff.removed.isNotEmpty) 'Removed: ${diff.removed.join(', ')}',
      if (diff.isEmpty) 'No effective value changes.',
      if (preview.keptPointers.isNotEmpty)
        'Preserved inert extensions (kept, never executed): '
            '${preview.keptPointers.join(', ')}',
      '',
      'MCP servers introduced by this import stay unapproved and are not '
          'connected until you approve them.',
      '',
      'The apply policy reported by the library is advisory for a '
          'whole-document import: a reload or restart may be required even '
          'when the library reports that the configuration was applied.',
    ];
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        key: const Key('load-review-dialog'),
        title: const Text('Review configuration import'),
        content: SingleChildScrollView(child: Text(lines.join('\n'))),
        actions: <Widget>[
          TextButton(
            key: const Key('load-review-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('load-review-commit'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Replace configuration'),
          ),
        ],
      ),
    );
  }

  Future<void> _showImportResult(AppConfigImportResult result) async {
    final lines = <String>[];
    if (!result.stored) {
      lines
        ..add(result.failureMessage ?? 'The configuration was not stored.')
        ..add(
          'Nothing changed: the stored document and the active settings '
          'were not modified.',
        );
    } else {
      lines.add('Stored: yes.');
      lines.add(
        result.applyFailed
            ? 'Applied: the host application handler failed after the write.'
            : 'Applied: the library reports '
                  '${result.applicationState?.label ?? 'an unknown state'}; '
                  'for a whole-document import this report is advisory and a '
                  'reload or restart may still be required.',
      );
      if (result.refreshFailed) {
        lines.add(
          result.refreshFailureMessage ??
              'Stored, but the editor could not re-read the document.',
        );
      }
      if (result.keptPointers.isNotEmpty) {
        lines.add(
          'Preserved inert extensions: ${result.keptPointers.join(', ')}',
        );
      }
    }
    await _showMessage(
      result.stored ? 'Configuration import stored' : 'Import refused',
      lines.join('\n'),
    );
  }

  Future<void> _openPluginScreen(AiuiRuntime runtime, String route) async {
    ScreenRegistration? registration;
    for (final screen in runtime.registry.screens) {
      if (screen.route == route) {
        registration = screen;
        break;
      }
    }
    if (registration == null) {
      await _showMessage(
        'Screen unavailable',
        'No screen is registered for route "$route".',
      );
      return;
    }
    final content = registration.builder(ScreenContext(route: route));
    if (content is! Widget) {
      await _showMessage(
        'Screen unavailable',
        'The screen builder for "$route" did not return a Flutter widget.',
      );
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(route)),
          body: content,
        ),
      ),
    );
  }

  Future<void> _showMessage(String title, String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('aiui-status-dialog'),
      title: Text(title),
      content: SingleChildScrollView(child: Text(message)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final runtime = _runtime;
    if (runtime == null) return const ChatPreparedDemoPage();
    return ChatPreparedDemoPage(
      filePicker: runtime.chatFilePicker,
      usePreparedFilePicker: false,
      actions: _appBarActions(),
    );
  }
}
