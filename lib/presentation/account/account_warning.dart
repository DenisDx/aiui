/// Shared warning treatment for the account windows (proposal T4).
///
/// Every "handle this recovery key with care" warning uses the same tinted,
/// rounded box, so the new-user, registration and show-key windows agree on
/// how a warning looks.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/aiui_tokens.dart';

/// Tinted amber box carrying [message], or caller-built content in [child].
class AccountWarningBox extends StatelessWidget {
  /// Creates the warning box with plain [message] text.
  const AccountWarningBox({super.key, required String this.message})
    : child = null;

  /// Creates the warning box around caller-built content, such as a warning
  /// whose recovery-key wording is a tappable link.
  const AccountWarningBox.custom({super.key, required Widget this.child})
    : message = null;

  /// Localized warning text; `null` when [child] is used.
  final String? message;

  /// Caller-built warning content; `null` when [message] is used.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final content =
        child ??
        Text(message!, style: TextStyle(color: tokens.palette.warning));
    return Container(
      padding: EdgeInsets.all(tokens.spacing.medium),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          tokens.palette.warning.withValues(alpha: 0.12),
          tokens.palette.surface,
        ),
        borderRadius: BorderRadius.circular(tokens.geometry.radiusSmall),
      ),
      child: content,
    );
  }
}
