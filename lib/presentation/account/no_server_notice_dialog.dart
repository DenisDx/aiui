/// "Not connected to a server" notice shown when the user continues without
/// registering (proposal T9, UX per SPEC §14).
///
/// The recovery key and the local configuration already exist on this device;
/// the notice explains that the app still needs an aiui-compatible server and
/// offers to open Settings. On native builds it also points to the external
/// model/MCP configuration, which is not available in the Web build.
library;

// ignore: deprecated_member_use
import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'help_button.dart';
import 'language_switcher_button.dart';

/// Modal notice explaining that no server is connected yet.
class NoServerNoticeDialog extends StatelessWidget {
  /// Creates the notice.
  ///
  /// [onConfigureServer] closes the onboarding flow and opens Settings;
  /// [onOk] closes the notice and the flow, whose recovery key is already
  /// saved; [onExternalConfig] is the native-only alternative that opens the
  /// external model/MCP settings ([onConfigureServer] is used when it is null).
  const NoServerNoticeDialog({
    super.key,
    required this.onConfigureServer,
    required this.onOk,
    this.onExternalConfig,
    this.onSelectLocale,
  });

  /// Closes the flow and opens Settings.
  final VoidCallback onConfigureServer;

  /// Closes the notice and the flow.
  final VoidCallback onOk;

  /// Opens Settings from the external-configuration link; optional.
  final VoidCallback? onExternalConfig;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);

    // The notice is a route of its own; remove it before the host action so
    // the flow-level callback always acts on the route below.
    void closeThen(VoidCallback action) {
      Navigator.of(context).pop();
      action();
    }

    return Dialog(
      key: const Key('no-server-notice'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.accountNoServerTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (onSelectLocale != null)
                    LanguageSwitcherButton(
                      key: const Key('no-server-language'),
                      onSelectLocale: onSelectLocale,
                    ),
                  HelpButton(
                    key: const Key('no-server-help'),
                    title: l10n.helpNoServerTitle,
                    body: l10n.helpNoServerBody,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.medium),
              Text(l10n.accountNoServerMessage),
              if (!kIsWeb) ...<Widget>[
                SizedBox(height: tokens.spacing.medium),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const Key('no-server-external'),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      alignment: AlignmentDirectional.centerStart,
                    ),
                    onPressed: () =>
                        closeThen(onExternalConfig ?? onConfigureServer),
                    child: Text(
                      l10n.accountNoServerExternal,
                      textAlign: TextAlign.start,
                      style: const TextStyle(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
              ],
              SizedBox(height: tokens.spacing.large),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: tokens.spacing.small,
                runSpacing: tokens.spacing.extraSmall,
                children: <Widget>[
                  TextButton(
                    key: const Key('no-server-ok'),
                    onPressed: () => closeThen(onOk),
                    child: Text(l10n.accountOkClose),
                  ),
                  FilledButton(
                    key: const Key('no-server-configure'),
                    onPressed: () => closeThen(onConfigureServer),
                    child: Text(l10n.accountConfigureServerNow),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
