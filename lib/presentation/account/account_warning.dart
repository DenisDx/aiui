/// Shared warning treatment for the account windows (proposal T4).
///
/// Every "handle this recovery key with care" warning uses the same tinted,
/// rounded box, so the new-user, registration and show-key windows agree on
/// how a warning looks.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/aiui_tokens.dart';

/// Tinted amber box carrying [message] with the palette warning colour.
class AccountWarningBox extends StatelessWidget {
  /// Creates the warning box.
  const AccountWarningBox({super.key, required this.message});

  /// Localized warning text.
  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return Container(
      padding: EdgeInsets.all(tokens.spacing.medium),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          tokens.palette.warning.withValues(alpha: 0.12),
          tokens.palette.surface,
        ),
        borderRadius: BorderRadius.circular(tokens.geometry.radiusSmall),
      ),
      child: Text(message, style: TextStyle(color: tokens.palette.warning)),
    );
  }
}
