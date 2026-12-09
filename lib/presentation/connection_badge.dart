/// A compact model-connection badge shared by the voice panels.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../nodes/node_qwen_live_sound_llm.dart';
import 'l10n/l10n.dart';

/// A small icon + label badge for a [QwenConnectionState].
class QwenConnectionBadge extends StatelessWidget {
  /// Creates the badge.
  const QwenConnectionBadge({
    super.key,
    required this.state,
    this.compact = false,
  });

  /// The connection state to render.
  final QwenConnectionState state;

  /// Whether only the icon is shown (the label stays in the tooltip).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final scheme = Theme.of(context).colorScheme;
    final (label, icon, color) = switch (state) {
      QwenConnectionState.connecting => (
        l10n.voiceModelConnecting,
        Icons.cloud_sync_outlined,
        scheme.secondary,
      ),
      QwenConnectionState.connected => (
        l10n.voiceModelConnected,
        Icons.cloud_done_outlined,
        scheme.primary,
      ),
      QwenConnectionState.error => (
        l10n.voiceModelError,
        Icons.cloud_off,
        scheme.error,
      ),
      QwenConnectionState.disconnected => (
        l10n.voiceModelDisconnected,
        Icons.cloud_off_outlined,
        scheme.onSurfaceVariant,
      ),
    };
    final semantic = l10n.a11yVoiceConnection(label);
    return Tooltip(
      message: semantic,
      child: Semantics(
        label: semantic,
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: color),
            if (!compact) ...<Widget>[
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  key: const Key('voice-connection-status'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: color),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
