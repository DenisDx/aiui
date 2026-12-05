/// The demo codices screen opened from the plugin menu item (SPEC §12.3).
///
/// The screen edits the `plugins.demo.settings` branch through
/// [PluginSettingsAccess]: add, edit and delete codices and choose the active
/// one (an array index, `-1` = default). Every change is applied atomically
/// through the one `AppConfig` pipeline, so it is validated, saved, exported and
/// imported with the rest of the configuration.
library;

// aiui keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_sdk/aiui_sdk.dart' show PluginSettingsAccess;

import 'demo_l10n.dart';
import 'demo_settings.dart';

/// The codices editor of the demo plugin.
class DemoCodicesScreen extends StatefulWidget {
  /// Creates the screen over the host settings access.
  const DemoCodicesScreen({super.key, required this.access});

  /// Host access to the plugin settings branch; `null` disables editing.
  final PluginSettingsAccess? access;

  @override
  State<DemoCodicesScreen> createState() => _DemoCodicesScreenState();
}

class _DemoCodicesScreenState extends State<DemoCodicesScreen> {
  List<String> _codices = <String>[];
  int _selected = -1;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final branch = widget.access?.readBranch(demoBranchPath);
    if (branch == null) return;
    final codices = branch['codices'];
    final selected = branch['selected'];
    _codices = <String>[
      if (codices is List)
        for (final item in codices)
          if (item is String) item,
    ];
    _selected = selected is int ? selected : -1;
    if (_selected >= _codices.length) _selected = -1;
  }

  Future<void> _persist(List<String> codices, int selected) async {
    final access = widget.access;
    if (access == null) {
      setState(() => _message = demoText(context, 'unavailable'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = await access.writeBranch(demoBranchPath, <String, Object?>{
      'codices': codices,
      'selected': selected,
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.applied) {
        _codices = List<String>.of(codices);
        _selected = selected;
        _message = demoText(context, 'applied');
      } else {
        _message = result.message ?? demoText(context, 'writeFailed');
      }
    });
  }

  Future<String?> _promptCodex({required String title, String initial = ''}) =>
      showDialog<String>(
        context: context,
        builder: (context) => _CodexPromptDialog(
          title: title,
          hint: demoText(context, 'codexHint'),
          initial: initial,
          cancelLabel: demoText(context, 'cancel'),
          saveLabel: demoText(context, 'save'),
        ),
      );

  Future<void> _add() async {
    final value = await _promptCodex(
      title: demoText(context, 'dialogAddTitle'),
    );
    if (!mounted || value == null || value.trim().isEmpty) return;
    await _persist(<String>[..._codices, value], _selected);
  }

  Future<void> _edit(int index) async {
    final value = await _promptCodex(
      title: demoText(context, 'dialogEditTitle'),
      initial: _codices[index],
    );
    if (!mounted || value == null || value.trim().isEmpty) return;
    final next = List<String>.of(_codices)..[index] = value;
    await _persist(next, _selected);
  }

  Future<void> _delete(int index) async {
    final next = List<String>.of(_codices)..removeAt(index);
    var selected = _selected;
    if (selected == index) {
      selected = -1;
    } else if (selected > index) {
      selected -= 1;
    }
    await _persist(next, selected);
  }

  Future<void> _select(int index) => _persist(_codices, index);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            demoText(context, 'screenTitle'),
            key: const Key('demo-screen-title'),
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('demo-add-codex'),
            onPressed: _busy ? null : _add,
            icon: const Icon(Icons.add),
            label: Text(demoText(context, 'addCodex')),
          ),
          if (_message != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_message!, key: const Key('demo-screen-message')),
          ],
          const SizedBox(height: 12),
          ListTile(
            key: const Key('demo-select-default'),
            leading: Icon(
              _selected == -1
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            title: Text(demoText(context, 'defaultCodex')),
            onTap: _busy ? null : () => _select(-1),
          ),
          if (_codices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                demoText(context, 'emptyState'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          for (var index = 0; index < _codices.length; index += 1)
            Card(
              key: Key('demo-codex-$index'),
              child: ListTile(
                leading: IconButton(
                  key: Key('demo-select-$index'),
                  tooltip: demoText(context, 'activeCodex'),
                  icon: Icon(
                    _selected == index
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  onPressed: _busy ? null : () => _select(index),
                ),
                title: Text(
                  _preview(_codices[index]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  index == _selected
                      ? demoText(context, 'activeCodex')
                      : '${index + 1}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      key: Key('demo-edit-$index'),
                      tooltip: demoText(context, 'editCodex'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: _busy ? null : () => _edit(index),
                    ),
                    IconButton(
                      key: Key('demo-delete-$index'),
                      tooltip: demoText(context, 'deleteCodex'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _busy ? null : () => _delete(index),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _preview(String text) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return normalized.isEmpty ? '…' : normalized;
  }
}

/// A dialog that owns its text controller for the route's whole lifetime.
class _CodexPromptDialog extends StatefulWidget {
  const _CodexPromptDialog({
    required this.title,
    required this.hint,
    required this.initial,
    required this.cancelLabel,
    required this.saveLabel,
  });

  final String title;
  final String hint;
  final String initial;
  final String cancelLabel;
  final String saveLabel;

  @override
  State<_CodexPromptDialog> createState() => _CodexPromptDialogState();
}

class _CodexPromptDialogState extends State<_CodexPromptDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: const Key('demo-codex-field'),
      controller: _controller,
      minLines: 4,
      maxLines: 10,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        hintText: widget.hint,
        border: const OutlineInputBorder(),
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(widget.cancelLabel),
      ),
      FilledButton(
        key: const Key('demo-codex-save'),
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: Text(widget.saveLabel),
      ),
    ],
  );
}
