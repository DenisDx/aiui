/// The settings screen over the generated aiset tree editor (SPEC §10, §11.8).
///
/// The screen is intentionally thin: it renders [AisetEditor] over the headless
/// controller owned by [AppConfigRuntime]. Theme tokens, adaptive layout and
/// ARB localization are step 9; Material defaults are used here.
library;

import 'dart:typed_data';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';
import '../settings/settings_file_picker.dart';

/// The routed settings screen.
///
/// [registry] resolves the `settings.page` slot so a plugin can replace or wrap
/// the core editor (SPEC §11.6/§11.8).
class SettingsScreen extends StatefulWidget {
  /// Creates the screen.
  const SettingsScreen({
    super.key,
    required this.appConfig,
    required this.registry,
    required this.filePicker,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The application registry.
  final AiuiRegistryImpl registry;

  /// The platform picker used by the repair path.
  final AppConfigFilePicker filePicker;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final content = widget.registry.slots.build(
      SlotNames.settingsPage,
      SlotBuildContext(
        slot: SlotNames.settingsPage,
        arguments: <String, Object?>{
          'appConfig': widget.appConfig,
          'filePicker': widget.filePicker,
        },
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: content is Widget
          ? content
          : SettingsEditorView(
              appConfig: widget.appConfig,
              filePicker: widget.filePicker,
            ),
    );
  }
}

/// The core `settings.page` content: the generated tree, or the repair panel.
class SettingsEditorView extends StatefulWidget {
  /// Creates the view.
  const SettingsEditorView({
    super.key,
    required this.appConfig,
    this.filePicker,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The picker used to choose a repaired document; `null` disables repair.
  final AppConfigFilePicker? filePicker;

  @override
  State<SettingsEditorView> createState() => _SettingsEditorViewState();
}

class _SettingsEditorViewState extends State<SettingsEditorView> {
  bool _repairing = false;

  Future<void> _repair() async {
    final picker = widget.filePicker;
    if (picker == null || _repairing) return;
    setState(() => _repairing = true);
    try {
      final file = await picker.openConfig(
        maxBytes: widget.appConfig.values.maxImportBytes,
      );
      if (file == null || !mounted) return;
      if (file.oversized) {
        await _showMessage(
          'The selected file is larger than the configured import limit.',
        );
        return;
      }
      final result = await widget.appConfig.repairBytes(
        Uint8List.fromList(file.bytes),
      );
      if (!mounted) return;
      if (result.repaired) {
        setState(() {});
        await _showMessage(
          'The configuration was repaired and reopened. Restart the '
          'application to apply it to running services.',
        );
      } else {
        await _showIssues(result.failureMessage, result.issues);
      }
    } finally {
      if (mounted) setState(() => _repairing = false);
    }
  }

  Future<void> _showIssues(String? message, List<AppConfigIssue> issues) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Configuration still invalid'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (message != null) Text(message),
                for (final issue in issues)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${issue.path.isEmpty ? '/' : issue.path}: '
                      '${issue.message}',
                    ),
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );

  Future<void> _showMessage(String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(message),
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
    final config = widget.appConfig;
    if (!config.available) {
      final canRepair = widget.filePicker != null && config.canRepair;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'The stored configuration is unavailable',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                config.failureMessage ?? config.failureCode ?? 'Unknown error',
              ),
              if (config.issues.isNotEmpty) ...<Widget>[
                const SizedBox(height: 16),
                Text(
                  'Validity rules violated:',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final issue in config.issues)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.error_outline),
                    title: Text(issue.path.isEmpty ? '/' : issue.path),
                    subtitle: Text(issue.message),
                  ),
              ],
              if (canRepair) ...<Widget>[
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('settings-repair'),
                  onPressed: _repairing ? null : _repair,
                  icon: const Icon(Icons.build_outlined),
                  label: const Text('Repair from file…'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final controller = config.controller!;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Storage: ${config.storageLabel}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Text(
                'Revision ${controller.revision}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: AisetEditor(
            key: const Key('settings-editor'),
            controller: controller.editor,
          ),
        ),
      ],
    );
  }
}
