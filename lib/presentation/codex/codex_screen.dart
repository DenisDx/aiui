/// Codex editor over the real local and server codex stores.
///
/// Local codexes live in `codices` of the one client `AppConfig`; server
/// codexes live in the synced `server_config` branch (`codices.<id>` and
/// `selection.codex_id`). The screen defaults to the store that matches the
/// active working mode and re-reads the server copy when it opens in Server
/// mode.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown_toolbar/markdown_toolbar.dart';

import '../../auth/account_session.dart';
import '../../server/server_config_sync.dart';
import '../../settings/app_config_runtime.dart';
import '../account/help_button.dart';
import '../chat_backend.dart' show ChatFilePicker;
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';

/// Fixed id of the server's always-valid default codex.
const String serverDefaultCodexId = 'assistant_default';

/// One codex as edited by the screen.
final class CodexEntry {
  /// Creates a codex entry.
  const CodexEntry({
    required this.id,
    required this.description,
    required this.instructions,
    this.enabled = true,
    this.version = 1,
  });

  /// Codex id (map key on the server, array id locally).
  final String id;

  /// Short user-facing description.
  final String description;

  /// Markdown body sent to the model.
  final String instructions;

  /// Whether a local codex is enabled.
  final bool enabled;

  /// Server codex version, preserved on edit.
  final int version;

  /// Returns a copy with the given fields replaced.
  CodexEntry copyWith({
    String? id,
    String? description,
    String? instructions,
    bool? enabled,
    int? version,
  }) => CodexEntry(
    id: id ?? this.id,
    description: description ?? this.description,
    instructions: instructions ?? this.instructions,
    enabled: enabled ?? this.enabled,
    version: version ?? this.version,
  );
}

/// Compares codex ids numerically when both are integers, else textually.
int compareCodexIds(String a, String b) {
  final left = int.tryParse(a);
  final right = int.tryParse(b);
  if (left != null && right != null) return left.compareTo(right);
  return a.compareTo(b);
}

/// Next numeric codex id (largest numeric + 1, minimum 1).
String nextCodexId(Iterable<String> ids) {
  var largest = 0;
  for (final id in ids) {
    final value = int.tryParse(id);
    if (value != null && value > largest) largest = value;
  }
  return '${largest + 1}';
}

/// Reads the local codex definitions from [appConfig]'s `codices` branch.
///
/// A pre-rework document stored `title`; it is read as the description.
/// Entries are sorted by [compareCodexIds].
List<CodexEntry> localCodexEntries(AppConfigRuntime appConfig) {
  final codices = appConfig.values.root['codices'];
  if (codices is! Map) return const <CodexEntry>[];
  final definitions = codices['definitions'];
  if (definitions is! List) return const <CodexEntry>[];
  final entries = <CodexEntry>[];
  for (final raw in definitions) {
    if (raw is! Map) continue;
    final id = _text(raw['id']);
    if (id == null || id.isEmpty) continue;
    entries.add(
      CodexEntry(
        id: id,
        // A pre-rework document stored `title`; it is the description.
        description: _text(raw['description']) ?? _text(raw['title']) ?? '',
        instructions: _text(raw['instructions']) ?? '',
        enabled: raw['enabled'] != false,
      ),
    );
  }
  entries.sort((a, b) => compareCodexIds(a.id, b.id));
  return entries;
}

/// Reads the server codexes from the synced `server_config` content.
///
/// Entries are sorted by [compareCodexIds].
List<CodexEntry> serverCodexEntries(Map<String, Object?> serverConfigContent) {
  final codices = serverConfigContent['codices'];
  if (codices is! Map) return const <CodexEntry>[];
  final entries = <CodexEntry>[];
  for (final entry in codices.entries) {
    final raw = entry.value;
    if (raw is! Map) continue;
    entries.add(
      CodexEntry(
        id: '${entry.key}',
        description: _text(raw['description']) ?? '',
        instructions: _text(raw['system_instructions']) ?? '',
        version: _int(raw['version']) ?? 1,
      ),
    );
  }
  entries.sort((a, b) => compareCodexIds(a.id, b.id));
  return entries;
}

/// The codex editor screen.
class CodexScreen extends StatefulWidget {
  /// Creates the screen.
  const CodexScreen({
    super.key,
    required this.appConfig,
    this.serverConfigSync,
    this.accountSession,
    this.serverGraphMode = false,
    this.filePicker,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The account sync used by Server mode.
  final ServerConfigSync? serverConfigSync;

  /// The account session; a token is required for Server mode.
  final AccountSession? accountSession;

  /// Whether the active graph runs on the server (defaults to Server mode).
  final bool serverGraphMode;

  /// Optional body-file picker (copy "from file...").
  final ChatFilePicker? filePicker;

  @override
  State<CodexScreen> createState() => _CodexScreenState();
}

class _CodexScreenState extends State<CodexScreen> {
  late bool _serverMode = widget.serverGraphMode;
  bool _busy = false;
  bool _syncing = false;

  AppConfigController? get _controller => widget.appConfig.controller;

  bool get _serverConnected =>
      widget.serverConfigSync != null &&
      widget.accountSession?.apiToken != null;

  @override
  void initState() {
    super.initState();
    if (_serverMode) unawaited(_refreshServer());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final local = _localEntries();
    final server = _serverEntries();
    final entries = _serverMode ? server : local;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.codexTitle),
        actions: <Widget>[
          HelpButton(title: l10n.codexHelpTitle, body: l10n.codexHelpBody),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.medium,
              tokens.spacing.small,
              tokens.spacing.medium,
              0,
            ),
            child: SegmentedButton<bool>(
              key: const Key('codex-mode'),
              segments: <ButtonSegment<bool>>[
                ButtonSegment<bool>(value: false, label: Text(l10n.codexLocal)),
                ButtonSegment<bool>(value: true, label: Text(l10n.codexServer)),
              ],
              selected: <bool>{_serverMode},
              onSelectionChanged: (selection) {
                final next = selection.first;
                if (next == _serverMode) return;
                setState(() => _serverMode = next);
                if (next) unawaited(_refreshServer());
              },
            ),
          ),
          if (_serverMode && !_serverConnected)
            Padding(
              padding: EdgeInsets.all(tokens.spacing.medium),
              child: Text(
                l10n.codexServerUnavailable,
                key: const Key('codex-server-unavailable'),
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: tokens.palette.onSurfaceVariant),
              ),
            )
          else ...<Widget>[
            _defaultSelector(context, entries),
            Expanded(
              child: _syncing
                  ? const Center(child: CircularProgressIndicator())
                  : entries.isEmpty
                  ? Center(
                      child: Text(
                        l10n.codexEmpty,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    )
                  : ListView.separated(
                      key: const Key('codex-list'),
                      padding: EdgeInsets.symmetric(
                        horizontal: tokens.spacing.medium,
                      ),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: tokens.palette.outline),
                      itemBuilder: (context, index) =>
                          _row(context, entries[index]),
                    ),
            ),
            Padding(
              padding: EdgeInsets.all(tokens.spacing.medium),
              child: FilledButton.icon(
                key: const Key('codex-add'),
                onPressed: _busy ? null : () => unawaited(_add()),
                icon: const Icon(Icons.add),
                label: Text(l10n.codexAdd),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _defaultSelector(BuildContext context, List<CodexEntry> entries) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final ids = entries.map((entry) => entry.id).toList()
      ..sort(compareCodexIds);
    if (_serverMode) {
      final selection = _serverCodexId();
      if (!ids.contains(selection)) ids.insert(0, selection);
      if (!ids.contains(serverDefaultCodexId)) {
        ids.insert(0, serverDefaultCodexId);
      }
      return Padding(
        padding: EdgeInsets.fromLTRB(
          tokens.spacing.medium,
          tokens.spacing.medium,
          tokens.spacing.medium,
          0,
        ),
        child: KeyedSubtree(
          key: ValueKey<String>('server-$selection'),
          child: DropdownButtonFormField<String>(
            key: const Key('codex-default'),
            initialValue: selection,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: l10n.codexDefault,
              isDense: true,
            ),
            items: <DropdownMenuItem<String>>[
              for (final id in ids)
                DropdownMenuItem<String>(
                  value: id,
                  child: Text(
                    _dropdownLabel(id, entries, l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy || !_serverConnected
                ? null
                : (value) {
                    if (value != null) unawaited(_setServerDefault(value));
                  },
          ),
        ),
      );
    }
    final defaultId = _localDefaultId();
    if (defaultId.isNotEmpty && !ids.contains(defaultId)) {
      ids.insert(0, defaultId);
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.medium,
        tokens.spacing.medium,
        0,
      ),
      child: KeyedSubtree(
        key: ValueKey<String>('local-$defaultId'),
        child: DropdownButtonFormField<String>(
          key: const Key('codex-default'),
          initialValue: defaultId.isEmpty ? null : defaultId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: l10n.codexDefault,
            isDense: true,
          ),
          items: <DropdownMenuItem<String>>[
            for (final id in ids)
              DropdownMenuItem<String>(
                value: id,
                child: Text(
                  _dropdownLabel(id, entries, l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value != null) unawaited(_setLocalDefault(value));
                },
        ),
      ),
    );
  }

  String _dropdownLabel(
    String id,
    List<CodexEntry> entries,
    AppLocalizations l10n,
  ) {
    if (id == serverDefaultCodexId) {
      return '${l10n.codexServerDefault} — $id';
    }
    final entry = entries.where((item) => item.id == id).firstOrNull;
    final description = entry?.description ?? '';
    return description.isEmpty ? id : '$id — $description';
  }

  Widget _row(BuildContext context, CodexEntry entry) {
    final l10n = aiuiL10n(context);
    return ListTile(
      key: Key('codex-row-${entry.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text(entry.id, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: entry.description.isEmpty
          ? null
          : Text(
              entry.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: _busy ? null : () => unawaited(_edit(entry)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (!_serverMode)
            Switch(
              key: Key('codex-enabled-${entry.id}'),
              value: entry.enabled,
              onChanged: _busy
                  ? null
                  : (value) => unawaited(_toggleLocal(entry, value)),
            ),
          IconButton(
            key: Key('codex-edit-${entry.id}'),
            tooltip: l10n.codexEdit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: _busy ? null : () => unawaited(_edit(entry)),
          ),
          IconButton(
            key: Key('codex-delete-${entry.id}'),
            tooltip: l10n.codexDelete,
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy ? null : () => unawaited(_delete(entry)),
          ),
        ],
      ),
    );
  }

  /// Re-reads the server config when Server mode opens.
  Future<void> _refreshServer() async {
    final sync = widget.serverConfigSync;
    if (!_serverConnected || sync == null) return;
    setState(() => _syncing = true);
    try {
      final result = await sync.sync();
      if (!mounted) return;
      if (result is ServerConfigSyncFailed) {
        _message(aiuiL10n(context).codexServerSyncFailed);
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  List<CodexEntry> _localEntries() => localCodexEntries(widget.appConfig);

  String _localDefaultId() {
    final codices = widget.appConfig.values.root['codices'];
    if (codices is! Map) return '';
    return _text(codices['default_id']) ?? '';
  }

  Map<String, Object?> _serverCodexMap() {
    final content = widget.appConfig.serverConfigContent;
    final codices = content['codices'];
    if (codices is! Map) return <String, Object?>{};
    return <String, Object?>{
      for (final entry in codices.entries) '${entry.key}': entry.value,
    };
  }

  List<CodexEntry> _serverEntries() =>
      serverCodexEntries(widget.appConfig.serverConfigContent);

  String _serverCodexId() {
    final content = widget.appConfig.serverConfigContent;
    final selection = content['selection'];
    if (selection is Map) {
      return _text(selection['codex_id']) ?? serverDefaultCodexId;
    }
    return serverDefaultCodexId;
  }

  Future<void> _setLocalDefault(String id) async {
    final saved = aiuiL10n(context).codexSaved;
    final ok = await _applyLocal(defaultId: id);
    if (!ok) return;
    _message(saved);
  }

  Future<void> _setServerDefault(String id) async {
    final saved = aiuiL10n(context).codexSaved;
    final ok = await _applyServer(selectionCodexId: id);
    if (ok) _message(saved);
  }

  Future<void> _toggleLocal(CodexEntry entry, bool enabled) async {
    final entries = _localEntries();
    final index = entries.indexWhere((item) => item.id == entry.id);
    if (index < 0) return;
    entries[index] = entry.copyWith(enabled: enabled);
    await _applyLocal(entries: entries);
  }

  Future<void> _add() async {
    final entries = _serverMode ? _serverEntries() : _localEntries();
    final result = await showDialog<CodexEntry>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => CodexEditDialog(
        title: aiuiL10n(dialogContext).codexAdd,
        initial: CodexEntry(
          id: nextCodexId(entries.map((entry) => entry.id)),
          description: '',
          instructions: '',
        ),
        existingIds: entries.map((entry) => entry.id).toSet(),
        filePicker: widget.filePicker,
      ),
    );
    if (result == null || !mounted) return;
    await _storeEntry(null, result);
  }

  Future<void> _edit(CodexEntry entry) async {
    final entries = _serverMode ? _serverEntries() : _localEntries();
    final result = await showDialog<CodexEntry>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => CodexEditDialog(
        title: aiuiL10n(dialogContext).codexEdit,
        initial: entry,
        existingIds: <String>{
          for (final item in entries)
            if (item.id != entry.id) item.id,
        },
        filePicker: widget.filePicker,
      ),
    );
    if (result == null || !mounted) return;
    await _storeEntry(entry.id, result);
  }

  Future<void> _storeEntry(String? previousId, CodexEntry entry) async {
    final saved = aiuiL10n(context).codexSaved;
    if (_serverMode) {
      final map = _serverCodexMap();
      final version = map[previousId] is Map
          ? _int((map[previousId]! as Map)['version']) ?? 1
          : 1;
      if (previousId != null && previousId != entry.id) map.remove(previousId);
      map[entry.id] = <String, Object?>{
        'version': version,
        'description': entry.description,
        'system_instructions': entry.instructions,
      };
      final selection =
          previousId != null &&
              previousId != entry.id &&
              _serverCodexId() == previousId
          ? entry.id
          : null;
      final ok = await _applyServer(codices: map, selectionCodexId: selection);
      if (ok) _message(saved);
      return;
    }
    final entries = _localEntries();
    final index = previousId == null
        ? -1
        : entries.indexWhere((item) => item.id == previousId);
    final stored = entry.copyWith(
      enabled: index >= 0 ? entries[index].enabled : entry.enabled,
    );
    if (index >= 0) {
      entries[index] = stored;
    } else {
      entries.add(stored);
    }
    entries.sort((a, b) => compareCodexIds(a.id, b.id));
    final selection =
        previousId != null &&
            previousId != entry.id &&
            _localDefaultId() == previousId
        ? entry.id
        : null;
    final ok = await _applyLocal(entries: entries, defaultId: selection);
    if (ok) _message(saved);
  }

  Future<void> _delete(CodexEntry entry) async {
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('codex-delete-confirm'),
        title: Text(l10n.codexDeleteTitle),
        content: Text(l10n.codexDeleteBody(entry.id)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('codex-delete-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.codexDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_serverMode) {
      final map = _serverCodexMap()..remove(entry.id);
      final selection = _serverCodexId() == entry.id
          ? serverDefaultCodexId
          : null;
      final ok = await _applyServer(codices: map, selectionCodexId: selection);
      if (ok) _message(l10n.codexSaved);
      return;
    }
    final entries = _localEntries()..removeWhere((item) => item.id == entry.id);
    final selection = _localDefaultId() == entry.id
        ? (entries.isEmpty ? '' : entries.first.id)
        : null;
    final ok = await _applyLocal(entries: entries, defaultId: selection);
    if (ok) _message(l10n.codexSaved);
  }

  Future<bool> _applyLocal({
    List<CodexEntry>? entries,
    String? defaultId,
  }) async {
    final controller = _controller;
    if (controller == null || _busy) return false;
    final l10n = aiuiL10n(context);
    setState(() => _busy = true);
    try {
      final operations = <AisetOperation>[];
      final stored = controller.editor.snapshot?.storedTree;
      if (stored is! Map || stored['codices'] is! Map) {
        operations.add(
          const AisetOperation(
            kind: AisetOperationKind.set,
            path: '/codices',
            valueText: '{}',
          ),
        );
      }
      if (entries != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/codices/definitions',
            valueText: jsonEncode(<Object?>[
              for (final entry in entries)
                <String, Object?>{
                  'id': entry.id,
                  'description': entry.description,
                  'instructions': entry.instructions,
                  'enabled': entry.enabled,
                },
            ]),
          ),
        );
      }
      if (defaultId != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/codices/default_id',
            valueText: jsonEncode(defaultId),
          ),
        );
      }
      await controller.editor.stageOperations(operations);
      final outcome = await controller.editor.applyPending();
      if (!mounted) return false;
      if (outcome.status != AisetApplyStatus.applied) {
        _message(
          l10n.settingsChangeNotStored(
            outcome.failure?.message ?? '${outcome.status}',
          ),
        );
        return false;
      }
      setState(() {});
      return true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _applyServer({
    Map<String, Object?>? codices,
    String? selectionCodexId,
  }) async {
    final sync = widget.serverConfigSync;
    if (sync == null || !_serverConnected || _busy) return false;
    final l10n = aiuiL10n(context);
    setState(() => _busy = true);
    try {
      final content = Map<String, Object?>.from(
        widget.appConfig.serverConfigContent,
      );
      if (codices != null) content['codices'] = codices;
      if (selectionCodexId != null) {
        final selection = <String, Object?>{
          ...?((content['selection'] is Map)
              ? <String, Object?>{
                  for (final entry in (content['selection']! as Map).entries)
                    '${entry.key}': entry.value,
                }
              : null),
          'codex_id': selectionCodexId,
        };
        content['selection'] = selection;
      }
      final result = await sync.saveAndRefresh(content);
      if (!mounted) return false;
      if (result is ServerConfigSyncAdopted) {
        setState(() {});
        return true;
      }
      if (result is ServerConfigSyncFailed) {
        _message(
          l10n.settingsChangeNotStored(result.error?.message ?? result.message),
        );
      }
      // A conflict is presented by the shell's existing conflict dialog.
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    if (!mounted) return;
    final tokens = AiuiTokens.of(context);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        // Lift the toast above the fixed "Add codex" button (padding + button
        // height + padding) so it never covers the screen's only action.
        margin: EdgeInsets.fromLTRB(
          tokens.spacing.medium,
          0,
          tokens.spacing.medium,
          tokens.spacing.medium * 2 + 48,
        ),
      ),
    );
  }
}

/// Editor dialog for one codex.
class CodexEditDialog extends StatefulWidget {
  /// Creates the dialog.
  const CodexEditDialog({
    super.key,
    required this.title,
    required this.initial,
    required this.existingIds,
    this.filePicker,
  });

  /// Dialog title.
  final String title;

  /// Initial values.
  final CodexEntry initial;

  /// Other ids already in the store (the edited id is excluded).
  final Set<String> existingIds;

  /// Optional body-file picker.
  final ChatFilePicker? filePicker;

  @override
  State<CodexEditDialog> createState() => _CodexEditDialogState();
}

class _CodexEditDialogState extends State<CodexEditDialog> {
  late final TextEditingController _id = TextEditingController(
    text: widget.initial.id,
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.initial.description,
  );
  late final TextEditingController _body = TextEditingController(
    text: widget.initial.instructions,
  );
  final FocusNode _bodyFocus = FocusNode();
  bool _preview = false;
  String? _idError;

  @override
  void dispose() {
    _id.dispose();
    _description.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = aiuiL10n(context);
    final id = _id.text.trim();
    if (id.isEmpty) {
      setState(() => _idError = l10n.codexIdRequired);
      return;
    }
    if (widget.existingIds.contains(id)) {
      setState(() => _idError = l10n.codexDuplicateId);
      return;
    }
    Navigator.of(context).pop(
      CodexEntry(
        id: id,
        description: _description.text.trim(),
        instructions: _body.text,
        enabled: widget.initial.enabled,
        version: widget.initial.version,
      ),
    );
  }

  Future<void> _fromFile() async {
    final picker = widget.filePicker;
    if (picker == null) return;
    final picked = await picker();
    if (picked == null || !mounted) return;
    setState(() {
      _body.text = utf8.decode(picked.bytes, allowMalformed: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final height = MediaQuery.sizeOf(context).height * 0.85;
    return Dialog(
      key: const Key('codex-edit-dialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: EdgeInsets.all(tokens.spacing.medium),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('codex-edit-close'),
                      tooltip: l10n.actionClose,
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                SizedBox(height: tokens.spacing.small),
                TextField(
                  key: const Key('codex-edit-id'),
                  controller: _id,
                  decoration: InputDecoration(
                    labelText: l10n.codexId,
                    errorText: _idError,
                    isDense: true,
                  ),
                ),
                SizedBox(height: tokens.spacing.small),
                TextField(
                  key: const Key('codex-edit-description'),
                  controller: _description,
                  decoration: InputDecoration(
                    labelText: l10n.codexDescription,
                    isDense: true,
                  ),
                ),
                SizedBox(height: tokens.spacing.small),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10n.codexBody,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('codex-copy'),
                      tooltip: l10n.codexCopy,
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: _body.text)),
                    ),
                    IconButton(
                      key: const Key('codex-paste'),
                      tooltip: l10n.codexPaste,
                      icon: const Icon(Icons.paste_outlined),
                      onPressed: () async {
                        final data = await Clipboard.getData(
                          Clipboard.kTextPlain,
                        );
                        if (data?.text != null) {
                          setState(() => _body.text = data!.text!);
                        }
                      },
                    ),
                    IconButton(
                      key: const Key('codex-from-file'),
                      tooltip: l10n.codexFromFile,
                      icon: const Icon(Icons.file_open_outlined),
                      onPressed: widget.filePicker == null
                          ? null
                          : () => unawaited(_fromFile()),
                    ),
                    IconButton(
                      key: const Key('codex-preview-toggle'),
                      tooltip: _preview ? l10n.codexSource : l10n.codexPreview,
                      icon: Icon(
                        _preview ? Icons.edit_outlined : Icons.preview_outlined,
                      ),
                      onPressed: () => setState(() => _preview = !_preview),
                    ),
                  ],
                ),
                if (!_preview)
                  MarkdownToolbar(
                    useIncludedTextField: false,
                    controller: _body,
                    focusNode: _bodyFocus,
                    width: 42,
                    height: 36,
                    backgroundColor: tokens.palette.surfaceVariant,
                    iconColor: tokens.palette.onSurfaceVariant,
                    dropdownTextColor: tokens.palette.primary,
                  ),
                Expanded(
                  child: _preview
                      ? SingleChildScrollView(
                          padding: EdgeInsets.all(tokens.spacing.small),
                          child: MarkdownBody(
                            key: const Key('codex-preview'),
                            data: _body.text,
                          ),
                        )
                      : TextField(
                          key: const Key('codex-edit-body'),
                          controller: _body,
                          focusNode: _bodyFocus,
                          expands: true,
                          maxLines: null,
                          minLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                          ),
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                ),
                SizedBox(height: tokens.spacing.small),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(l10n.actionCancel),
                    ),
                    SizedBox(width: tokens.spacing.small),
                    FilledButton(
                      key: const Key('codex-edit-save'),
                      onPressed: _save,
                      child: Text(l10n.codexSave),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String? _text(Object? value) => value is String ? value : null;

int? _int(Object? value) => value is int ? value : null;
