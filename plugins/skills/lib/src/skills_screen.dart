/// Server skills editor screen (proposal_skills_plugin stage 1).
///
/// Content widget only: the application shell wraps it in its own `Scaffold`
/// and app bar. Server mode lists/adds/edits/deletes skills through the
/// account REST API via [SkillsClient]; Client mode is a placeholder for a
/// later stage. There is deliberately no default-skill selector.
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import 'skills_client.dart';
import 'skills_edit_dialog.dart';
import 'skills_l10n.dart';

/// Skills editor content over the host's [ServerAccess].
class SkillsScreen extends StatefulWidget {
  /// Creates the screen.
  const SkillsScreen({super.key, required this.access, this.filePicker});

  /// Host-provided authenticated server access; `null` disables Server mode.
  final ServerAccess? access;

  /// Optional body-file picker passed to the editor dialog.
  final SkillsFilePicker? filePicker;

  @override
  State<SkillsScreen> createState() => _SkillsScreenState();
}

class _SkillsScreenState extends State<SkillsScreen> {
  bool _serverMode = true;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  List<SkillSummary> _skills = <SkillSummary>[];

  bool get _connected {
    final access = widget.access;
    if (access == null) return false;
    if (access.origin == null) return false;
    final token = access.tokenProvider()?.trim();
    return token != null && token.isNotEmpty;
  }

  SkillsClient? get _client {
    final access = widget.access;
    if (access == null) return null;
    return SkillsClient(access);
  }

  @override
  void initState() {
    super.initState();
    if (_serverMode) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final client = _client;
    if (client == null || !_connected) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final skills = await client.list();
      if (!mounted) return;
      setState(() => _skills = skills);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = skillsErrorText(context, error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    if (_busy) return;
    final result = await showDialog<SkillEditResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => SkillsEditDialog(
        title: skillsText(dialogContext, 'dialogAddTitle'),
        existingIds: <String>{for (final skill in _skills) skill.id},
        filePicker: widget.filePicker,
      ),
    );
    if (result == null || !mounted) return;
    await _put(result);
  }

  Future<void> _edit(SkillSummary summary) async {
    final client = _client;
    if (client == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final SkillDetail detail;
    try {
      detail = await client.get(summary.id);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _message(skillsErrorText(context, error));
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final result = await showDialog<SkillEditResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => SkillsEditDialog(
        title: skillsText(dialogContext, 'dialogEditTitle'),
        initial: detail,
        existingIds: <String>{
          for (final skill in _skills)
            if (skill.id != detail.id) skill.id,
        },
        filePicker: widget.filePicker,
      ),
    );
    if (result == null || !mounted) return;
    await _put(result);
  }

  Future<void> _put(SkillEditResult result) async {
    final client = _client;
    if (client == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await client.put(
        result.id,
        description: result.description,
        text: result.text,
      );
      if (!mounted) return;
      _message(skillsText(context, 'saved'));
      await _refresh();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = skillsErrorText(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(SkillSummary summary) async {
    final client = _client;
    if (client == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('skills-delete-confirm'),
        title: Text(skillsText(dialogContext, 'deleteConfirmTitle')),
        content: Text(
          skillsText(
            dialogContext,
            'deleteConfirmBody',
            args: <String, String>{'id': summary.id},
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('skills-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(skillsText(dialogContext, 'cancel')),
          ),
          FilledButton(
            key: const Key('skills-delete-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(skillsText(dialogContext, 'deleteSkill')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await client.delete(summary.id);
      if (!mounted) return;
      _message(skillsText(context, 'saved'));
      await _refresh();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = skillsErrorText(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              skillsText(context, 'screenTitle'),
              key: const Key('skills-screen-title'),
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              key: const Key('skills-mode'),
              segments: <ButtonSegment<bool>>[
                ButtonSegment<bool>(
                  value: true,
                  label: Text(skillsText(context, 'modeServer')),
                ),
                ButtonSegment<bool>(
                  value: false,
                  label: Text(skillsText(context, 'modeClient')),
                ),
              ],
              selected: <bool>{_serverMode},
              onSelectionChanged: (selection) {
                final next = selection.first;
                if (next == _serverMode) return;
                setState(() => _serverMode = next);
                if (next) unawaited(_refresh());
              },
            ),
            const SizedBox(height: 12),
            if (!_serverMode)
              Expanded(
                child: Center(
                  child: Text(
                    skillsText(context, 'clientPlaceholder'),
                    key: const Key('skills-client-placeholder'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else if (!_connected)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  skillsText(context, 'unavailable'),
                  key: const Key('skills-server-unavailable'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else ...<Widget>[
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    key: const Key('skills-error'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _skills.isEmpty
                    ? Center(
                        child: Text(
                          skillsText(context, 'emptyState'),
                          key: const Key('skills-empty'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      )
                    : ListView.separated(
                        key: const Key('skills-list'),
                        itemCount: _skills.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: scheme.outlineVariant),
                        itemBuilder: (context, index) =>
                            _row(context, _skills[index]),
                      ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('skills-add'),
                onPressed: _busy ? null : () => unawaited(_add()),
                icon: const Icon(Icons.add),
                label: Text(skillsText(context, 'addSkill')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, SkillSummary skill) {
    return ListTile(
      key: Key('skills-row-${skill.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text(skill.id, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: skill.description.isEmpty
          ? null
          : Text(
              skill.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: _busy ? null : () => unawaited(_edit(skill)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: Key('skills-edit-${skill.id}'),
            tooltip: skillsText(context, 'editSkill'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _busy ? null : () => unawaited(_edit(skill)),
          ),
          IconButton(
            key: Key('skills-delete-${skill.id}'),
            tooltip: skillsText(context, 'deleteSkill'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy ? null : () => unawaited(_delete(skill)),
          ),
        ],
      ),
    );
  }
}
