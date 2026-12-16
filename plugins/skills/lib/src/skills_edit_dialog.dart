/// Markdown editor dialog for one skill (proposal_skills_plugin stage 1).
///
/// Mirrors the codex editor: id + description + markdown body with toolbar,
/// preview, copy/paste and an optional from-file picker. Skills have no
/// `enabled`/default fields.
library;

import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown_toolbar/markdown_toolbar.dart';

import 'skills_client.dart';
import 'skills_l10n.dart';

/// Picks a file and returns its raw bytes, or `null` when cancelled.
typedef SkillsFilePicker = Future<Uint8List?> Function();

/// Result returned by [SkillsEditDialog] on save.
final class SkillEditResult {
  /// Creates an edit result.
  const SkillEditResult({
    required this.id,
    required this.description,
    required this.text,
  });

  /// Skill id.
  final String id;

  /// Non-empty one-line description.
  final String description;

  /// Markdown/instruction body.
  final String text;
}

/// Modal editor for a new or existing skill.
class SkillsEditDialog extends StatefulWidget {
  /// Creates the dialog.
  const SkillsEditDialog({
    super.key,
    required this.title,
    this.initial,
    required this.existingIds,
    this.filePicker,
  });

  /// Dialog title.
  final String title;

  /// Existing skill when editing; `null` creates a new skill.
  final SkillDetail? initial;

  /// Other ids already present (the edited id is excluded).
  final Set<String> existingIds;

  /// Optional body-file picker.
  final SkillsFilePicker? filePicker;

  @override
  State<SkillsEditDialog> createState() => _SkillsEditDialogState();
}

class _SkillsEditDialogState extends State<SkillsEditDialog> {
  late final TextEditingController _id = TextEditingController(
    text: widget.initial?.id ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.initial?.description ?? '',
  );
  late final TextEditingController _body = TextEditingController(
    text: widget.initial?.text ?? '',
  );
  final FocusNode _bodyFocus = FocusNode();
  bool _preview = false;
  String? _idError;
  String? _descriptionError;

  bool get _isNew => widget.initial == null;

  @override
  void dispose() {
    _id.dispose();
    _description.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _save() {
    final id = _isNew ? _id.text.trim() : widget.initial!.id;
    if (_isNew) {
      if (id.isEmpty) {
        setState(() => _idError = skillsText(context, 'idRequired'));
        return;
      }
      if (!isValidSkillId(id)) {
        setState(() => _idError = skillsText(context, 'invalidId'));
        return;
      }
      if (widget.existingIds.contains(id)) {
        setState(() => _idError = skillsText(context, 'duplicateId'));
        return;
      }
    }
    final description = _description.text.trim();
    if (description.isEmpty) {
      setState(() {
        _idError = null;
        _descriptionError = skillsText(context, 'descriptionRequired');
      });
      return;
    }
    Navigator.of(context).pop(
      SkillEditResult(id: id, description: description, text: _body.text),
    );
  }

  Future<void> _fromFile() async {
    final picker = widget.filePicker;
    if (picker == null) return;
    final bytes = await picker();
    if (bytes == null || !mounted) return;
    setState(() {
      _body.text = utf8.decode(bytes, allowMalformed: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.85;
    final l10nTitle = widget.title;
    return Dialog(
      key: const Key('skills-edit-dialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10nTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('skills-edit-close'),
                      tooltip: skillsText(context, 'close'),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('skills-edit-id'),
                  controller: _id,
                  readOnly: !_isNew,
                  decoration: InputDecoration(
                    labelText: skillsText(context, 'idLabel'),
                    hintText: _isNew ? skillsText(context, 'idHint') : null,
                    errorText: _idError,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('skills-edit-description'),
                  controller: _description,
                  decoration: InputDecoration(
                    labelText: skillsText(context, 'descriptionLabel'),
                    hintText: skillsText(context, 'descriptionHint'),
                    errorText: _descriptionError,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        skillsText(context, 'bodyLabel'),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('skills-copy'),
                      tooltip: skillsText(context, 'copy'),
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: _body.text)),
                    ),
                    IconButton(
                      key: const Key('skills-paste'),
                      tooltip: skillsText(context, 'paste'),
                      icon: const Icon(Icons.paste_outlined),
                      onPressed: () async {
                        final data = await Clipboard.getData(
                          Clipboard.kTextPlain,
                        );
                        if (data?.text != null && mounted) {
                          setState(() => _body.text = data!.text!);
                        }
                      },
                    ),
                    IconButton(
                      key: const Key('skills-from-file'),
                      tooltip: skillsText(context, 'fromFile'),
                      icon: const Icon(Icons.file_open_outlined),
                      onPressed: widget.filePicker == null
                          ? null
                          : () => unawaited(_fromFile()),
                    ),
                    IconButton(
                      key: const Key('skills-preview-toggle'),
                      tooltip: skillsText(
                        context,
                        _preview ? 'source' : 'preview',
                      ),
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
                    backgroundColor: tokens.surfaceContainerHighest,
                    iconColor: tokens.onSurfaceVariant,
                    dropdownTextColor: tokens.primary,
                  ),
                Expanded(
                  child: _preview
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(8),
                          child: MarkdownBody(
                            key: const Key('skills-preview'),
                            data: _body.text,
                          ),
                        )
                      : TextField(
                          key: const Key('skills-edit-body'),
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
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    TextButton(
                      key: const Key('skills-edit-cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(skillsText(context, 'cancel')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('skills-edit-save'),
                      onPressed: _save,
                      child: Text(skillsText(context, 'save')),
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
