/// The "enable recognition" prompt shown when sharing or adding a shared
/// Xiaozhi device.
///
/// The server config `voice_recognition.enabled` toggle (synced through
/// [ServerConfigSync]) controls server-side speaker routing; when it is off,
/// the prompt offers to turn it on through [ServerConfigSync.save] or to skip
/// and continue with the share.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../server/server_config_sync.dart';
import '../l10n/l10n.dart';

/// Whether the synced server config has `voice_recognition.enabled` on.
///
/// The server-side descriptor defaults the flag to `false`, so an absent
/// branch or missing key counts as off.
bool voiceRecognitionEnabledInServerConfig(Map<String, Object?> content) {
  final branch = content['voice_recognition'];
  if (branch is! Map) return false;
  return branch['enabled'] == true;
}

/// Shows the "enable recognition" prompt when the server toggle is off.
///
/// Does nothing when [serverConfigContent] reports the toggle already on or
/// when [serverConfigSync] is unavailable (no way to save the change). The
/// returned future completes when the user enables or skips (or dismisses the
/// dialog).
Future<void> maybeShowEnableRecognitionPrompt(
  BuildContext context, {
  required Map<String, Object?> Function()? serverConfigContent,
  required ServerConfigSync? serverConfigSync,
}) async {
  final sync = serverConfigSync;
  final contentOf = serverConfigContent;
  if (sync == null || contentOf == null) return;
  final content = contentOf();
  if (voiceRecognitionEnabledInServerConfig(content)) return;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _EnableRecognitionDialog(
      serverConfigContent: content,
      serverConfigSync: sync,
    ),
  );
}

class _EnableRecognitionDialog extends StatefulWidget {
  const _EnableRecognitionDialog({
    required this.serverConfigContent,
    required this.serverConfigSync,
  });

  final Map<String, Object?> serverConfigContent;
  final ServerConfigSync serverConfigSync;

  @override
  State<_EnableRecognitionDialog> createState() =>
      _EnableRecognitionDialogState();
}

class _EnableRecognitionDialogState extends State<_EnableRecognitionDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _enable() async {
    if (_busy) return;
    final l10n = aiuiL10n(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final existing = widget.serverConfigContent['voice_recognition'];
    final content = <String, Object?>{
      ...widget.serverConfigContent,
      'voice_recognition': <String, Object?>{
        if (existing is Map)
          for (final entry in existing.entries) '${entry.key}': entry.value,
        'enabled': true,
      },
    };
    final result = await widget.serverConfigSync.save(content);
    if (!mounted) return;
    switch (result) {
      case ServerConfigSyncUploaded():
      case ServerConfigSyncAdopted():
        Navigator.of(context).pop();
      case ServerConfigSyncFailed(:final error, :final message):
        setState(() {
          _busy = false;
          _error = l10n.serverRecognitionEnableFailed(
            error?.message ?? message,
          );
        });
      case ServerConfigSyncConflict():
      case ServerConfigSyncSkipped():
        setState(() {
          _busy = false;
          _error = l10n.serverRecognitionEnableNotSaved;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const Key('enable-recognition-dialog'),
      title: Text(l10n.serverRecognitionEnableTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.serverRecognitionEnableBody),
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(l10n.serverRecognitionSkipPrefix),
              TextButton(
                key: const Key('enable-recognition-skip'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  l10n.serverRecognitionSkipLink,
                  style: const TextStyle(decoration: TextDecoration.underline),
                ),
              ),
              Text(l10n.serverRecognitionSkipSuffix),
            ],
          ),
          if (_error case final error?) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              error,
              key: const Key('enable-recognition-error'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        FilledButton(
          key: const Key('enable-recognition-enable'),
          onPressed: _busy ? null : _enable,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.serverRecognitionEnableAction),
        ),
      ],
    );
  }
}
