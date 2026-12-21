/// Informational prompts shown when sharing or adding a shared Xiaozhi device
/// without any recognition configured on the account.
///
/// The server config `voice_recognition` branch can enable recognition through
/// a `mode` (`voice`, `wake_word`, `voice_then_wake_word`) or the legacy
/// `enabled` flag. When none of them enable recognition, the owner prompt
/// offers to turn the legacy toggle on through [ServerConfigSync.save]; the
/// recipient prompt links to the client screens that configure voices and wake
/// words. Each prompt is shown at most once per app session.
library;

import 'dart:async';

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

/// Whether the synced server config has any recognition configured.
///
/// A voice-capable `mode` (`voice` or `voice_then_wake_word`) counts as
/// configured; `wake_word` counts only with a non-empty `wake_words` map.
/// Anything else falls back to the legacy `enabled` flag.
bool recognitionConfigured(Map<String, Object?> content) {
  final branch = content['voice_recognition'];
  if (branch is! Map) return false;
  final mode = branch['mode'];
  if (mode == 'voice' || mode == 'voice_then_wake_word') return true;
  if (mode == 'wake_word') {
    final wakeWords = branch['wake_words'];
    return wakeWords is Map && wakeWords.isNotEmpty;
  }
  return branch['enabled'] == true;
}

bool _recognitionPromptShownThisSession = false;

/// Resets the once-per-session prompt gate between tests.
@visibleForTesting
void resetRecognitionPromptSessionForTesting() {
  _recognitionPromptShownThisSession = false;
}

/// Shows the owner-side recognition prompt before sharing a device.
///
/// Skipped when recognition is already configured, when [serverConfigSync] or
/// [serverConfigContent] is unavailable, or after either prompt has already
/// been shown this session. The returned future completes when the dialog is
/// dismissed.
Future<void> maybeShowShareRecognitionPrompt(
  BuildContext context, {
  required Map<String, Object?> Function()? serverConfigContent,
  required ServerConfigSync? serverConfigSync,
}) async {
  final sync = serverConfigSync;
  final contentOf = serverConfigContent;
  if (sync == null || contentOf == null) return;
  if (_recognitionPromptShownThisSession) return;
  final content = contentOf();
  if (recognitionConfigured(content)) return;
  if (!context.mounted) return;
  _recognitionPromptShownThisSession = true;
  await showDialog<void>(
    context: context,
    builder: (_) => _RecognitionPromptDialog(
      bodyKey: 'serverRecognitionShareBody',
      enableConfig: content,
      enableSync: sync,
    ),
  );
}

/// Shows the recipient-side recognition prompt after adding a shared device.
///
/// Skipped when recognition is already configured, when [serverConfigContent]
/// is unavailable, or after either prompt has already been shown this session.
/// Each configured callback is exposed as a body link that first closes the
/// dialog and then invokes the callback.
Future<void> maybeShowRecipientRecognitionPrompt(
  BuildContext context, {
  required Map<String, Object?> Function()? serverConfigContent,
  required ServerConfigSync? serverConfigSync,
  VoidCallback? onOpenSpeakers,
  VoidCallback? onOpenRecognitionSettings,
}) async {
  final contentOf = serverConfigContent;
  if (contentOf == null) return;
  if (_recognitionPromptShownThisSession) return;
  final content = contentOf();
  if (recognitionConfigured(content)) return;
  if (!context.mounted) return;
  _recognitionPromptShownThisSession = true;
  await showDialog<void>(
    context: context,
    builder: (_) => _RecognitionPromptDialog(
      bodyKey: 'serverRecognitionRecipientBody',
      links: <_PromptLink>[
        _PromptLink(
          key: const Key('enable-recognition-add-voices'),
          labelKey: 'serverRecognitionAddVoicesLink',
          onPressed: onOpenSpeakers == null
              ? null
              : (pop) {
                  pop();
                  onOpenSpeakers();
                },
        ),
        _PromptLink(
          key: const Key('enable-recognition-add-wake-words'),
          labelKey: 'serverRecognitionAddWakeWordsLink',
          onPressed: onOpenRecognitionSettings == null
              ? null
              : (pop) {
                  pop();
                  onOpenRecognitionSettings();
                },
        ),
      ],
    ),
  );
}

/// A dialog that renders the prompt body, an optional navigation link list,
/// and an OK dismiss action. [bodyKey] and [labelKey] select the l10n strings
/// so the dialog stays a single shared layout.
class _RecognitionPromptDialog extends StatefulWidget {
  const _RecognitionPromptDialog({
    required this.bodyKey,
    this.enableConfig,
    this.enableSync,
    this.links = const <_PromptLink>[],
  });

  final String bodyKey;
  final Map<String, Object?>? enableConfig;
  final ServerConfigSync? enableSync;
  final List<_PromptLink> links;

  @override
  State<_RecognitionPromptDialog> createState() =>
      _RecognitionPromptDialogState();
}

class _PromptLink {
  const _PromptLink({
    required this.key,
    required this.labelKey,
    required this.onPressed,
  });

  final Key key;
  final String labelKey;
  final void Function(VoidCallback pop)? onPressed;
}

class _RecognitionPromptDialogState extends State<_RecognitionPromptDialog> {
  bool _busy = false;
  String? _error;

  bool get _canEnable =>
      widget.enableConfig != null && widget.enableSync != null;

  Future<void> _enable() async {
    if (_busy) return;
    final sync = widget.enableSync;
    final existingContent = widget.enableConfig;
    if (sync == null || existingContent == null) return;
    final l10n = aiuiL10n(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final existing = existingContent['voice_recognition'];
    final content = <String, Object?>{
      ...existingContent,
      'voice_recognition': <String, Object?>{
        if (existing is Map)
          for (final entry in existing.entries) '${entry.key}': entry.value,
        'enabled': true,
      },
    };
    final result = await sync.save(content);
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

  String _text(AppLocalizations l10n, String key) => switch (key) {
    'serverRecognitionShareBody' => l10n.serverRecognitionShareBody,
    'serverRecognitionRecipientBody' => l10n.serverRecognitionRecipientBody,
    'serverRecognitionEnableLink' => l10n.serverRecognitionEnableLink,
    'serverRecognitionAddVoicesLink' => l10n.serverRecognitionAddVoicesLink,
    'serverRecognitionAddWakeWordsLink' =>
      l10n.serverRecognitionAddWakeWordsLink,
    _ => throw ArgumentError.value(key, 'key', 'unknown prompt string'),
  };

  Widget _linkButton({
    required Key key,
    required String label,
    required VoidCallback? onPressed,
    Widget? child,
  }) => TextButton(
    key: key,
    onPressed: onPressed,
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      alignment: Alignment.centerLeft,
    ),
    child:
        child ??
        Text(label, style: const TextStyle(decoration: TextDecoration.underline)),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final theme = Theme.of(context);
    final busy = _busy;
    return AlertDialog(
      key: const Key('enable-recognition-dialog'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(_text(l10n, widget.bodyKey)),
          const SizedBox(height: 12),
          if (_canEnable)
            _linkButton(
              key: const Key('enable-recognition-enable'),
              label: l10n.serverRecognitionEnableLink,
              onPressed: busy ? null : () => unawaited(_enable()),
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      l10n.serverRecognitionEnableLink,
                      style: const TextStyle(
                        decoration: TextDecoration.underline,
                      ),
                    ),
            ),
          for (final link in widget.links)
            _linkButton(
              key: link.key,
              label: _text(l10n, link.labelKey),
              onPressed: link.onPressed == null
                  ? null
                  : () => link.onPressed!(Navigator.of(context).pop),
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
        TextButton(
          key: const Key('enable-recognition-ok'),
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.serverRecognitionOk),
        ),
      ],
    );
  }
}
