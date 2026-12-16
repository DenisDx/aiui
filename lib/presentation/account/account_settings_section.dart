/// Account configuration buttons for the settings page (proposal T4).
///
/// The section reflects the current [`AccountState`] and exposes the account
/// actions: register on the server (e-mail dialog, only while unregistered),
/// sign in with the stored key to obtain an API token, show the stored 12-word
/// key (read once for the modal), and replace the stored key through the
/// 12-word entry flow. While registered it offers a re-registration link that
/// opens the warning dialog. It owns no navigation beyond those local dialogs;
/// the host decides where the section lives.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../auth/account_session.dart';
import '../../auth/recovery_key_store.dart';
import '../../settings/app_config_runtime.dart';
import '../../settings/timezones.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_messages.dart';
import 'email_sent_dialog.dart';
import 'new_user_flow.dart';
import 're_register_warning_dialog.dart';
import 'recovery_key_display_dialog.dart';
import 'recovery_key_entry.dart';
import 'registration_dialog.dart';

/// Settings block with the account state and recovery-key actions.
class AccountSettingsSection extends StatelessWidget {
  /// Creates the section.
  const AccountSettingsSection({
    super.key,
    required this.session,
    required this.store,
    this.appConfig,
    this.showIdentity = true,
  });

  /// Account session shown and driven by the section.
  final AccountSession session;

  /// Recovery-key store used by the show/enter flows.
  final RecoveryKeyStore store;

  /// Main configuration; when present, the section edits `application.name`.
  final AppConfigRuntime? appConfig;

  /// Whether the timezone and location fields are shown.
  ///
  /// The display name stays visible in every mode; identity fields appear only
  /// in the advanced and full settings modes.
  final bool showIdentity;

  /// Opens the e-mail registration dialog.
  ///
  /// [reRegister] keeps the form editable for an active account, which starts
  /// this flow from the re-registration warning.
  Future<void> _openRegistration(
    BuildContext context, {
    bool reRegister = false,
  }) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RegistrationDialog(
      session: session,
      allowWhileRegistered: reRegister,
      onClose: () => Navigator.of(dialogContext).pop(),
      onEnterRecoveryKey: () => _openEntry(context),
      onEmailSent: (email) {
        Navigator.of(dialogContext).pop();
        unawaited(
          showDialog<void>(
            context: context,
            builder: (emailContext) => EmailSentDialog(
              email: email,
              onClose: () => Navigator.of(emailContext).pop(),
            ),
          ),
        );
      },
    ),
  );

  Future<void> _openShowKey(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RecoveryKeyDisplayDialog(
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );

  Future<void> _openEntry(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RecoveryKeyEntry(
      session: session,
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
      onCompleted: (message) {
        Navigator.of(dialogContext).pop();
        if (message != null && message.isNotEmpty) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      },
    ),
  );

  /// Shows the re-registration warning for the active account.
  ///
  /// "Continue" closes the warning and opens the e-mail registration dialog;
  /// "create a new recovery key" closes it and opens the new-user flow, which
  /// installs a new key and drops the held token.
  Future<void> _openReRegisterWarning(BuildContext context) =>
      showDialog<void>(
        context: context,
        builder: (dialogContext) => ReRegisterWarningDialog(
          onClose: () => Navigator.of(dialogContext).pop(),
          onContinue: () {
            Navigator.of(dialogContext).pop();
            unawaited(_openRegistration(context, reRegister: true));
          },
          onCreateNewKey: () {
            Navigator.of(dialogContext).pop();
            unawaited(_openNewUserFlow(context));
          },
        ),
      );

  Future<void> _openNewUserFlow(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => NewUserFlow(
      session: session,
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final unregistered = session.state == AccountState.unregistered;
        final active = session.state == AccountState.active;
        final busy = session.busy;
        final canSignIn = session.hasRecoveryKey && !busy && !active;
        return Column(
          key: const Key('account-settings-section'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (appConfig case final config?) ...<Widget>[
              _AccountNameField(appConfig: config),
              if (showIdentity) ...<Widget>[
                SizedBox(height: tokens.spacing.medium),
                _AccountTimezoneField(appConfig: config),
                SizedBox(height: tokens.spacing.medium),
                _AccountLocationField(appConfig: config),
              ],
              SizedBox(height: tokens.spacing.medium),
            ],
            Text(
              l10n.accountSettingsStateLabel(
                accountStateLabel(l10n, session.state),
              ),
              key: const Key('account-settings-state'),
              style: TextStyle(color: tokens.palette.onSurfaceVariant),
            ),
            if (active) ...<Widget>[
              SizedBox(height: tokens.spacing.extraSmall),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const Key('account-settings-re-register'),
                  onPressed: () => _openReRegisterWarning(context),
                  child: Text(l10n.accountReRegisterLink),
                ),
              ),
            ],
            if (session.lastError case final error?) ...<Widget>[
              SizedBox(height: tokens.spacing.extraSmall),
              Text(
                accountFailureMessage(
                  l10n,
                  error,
                  session.client.origin.toString(),
                ),
                key: const Key('account-settings-error'),
                style: TextStyle(color: tokens.palette.error),
              ),
            ],
            SizedBox(height: tokens.spacing.medium),
            Wrap(
              spacing: tokens.spacing.small,
              runSpacing: tokens.spacing.extraSmall,
              children: <Widget>[
                if (unregistered)
                  FilledButton.icon(
                    key: const Key('account-settings-register'),
                    onPressed: () => _openRegistration(context),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: Text(l10n.accountSettingsRegister),
                  ),
                FilledButton.tonalIcon(
                  key: const Key('account-settings-sign-in'),
                  onPressed: canSignIn
                      ? () => unawaited(session.login())
                      : null,
                  icon: Icon(
                    active
                        ? Icons.check_circle_outline
                        : Icons.login_outlined,
                  ),
                  label: Text(
                    busy
                        ? l10n.accountWorking
                        : active
                        ? l10n.accountAuthActive
                        : l10n.accountSettingsSignIn,
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('account-settings-show-key'),
                  onPressed: () => _openShowKey(context),
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(l10n.accountSettingsShowKey),
                ),
                OutlinedButton.icon(
                  key: const Key('account-settings-enter-key'),
                  onPressed: () => _openEntry(context),
                  icon: const Icon(Icons.key_outlined),
                  label: Text(l10n.accountSettingsEnterKey),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Edits `application.name` through the one `AppConfig` apply pipeline.
class _AccountNameField extends StatefulWidget {
  const _AccountNameField({required this.appConfig});

  final AppConfigRuntime appConfig;

  @override
  State<_AccountNameField> createState() => _AccountNameFieldState();
}

class _AccountNameFieldState extends State<_AccountNameField> {
  late final TextEditingController _name = TextEditingController(
    text: widget.appConfig.applicationName,
  );
  bool _saving = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = aiuiL10n(context);
    final value = _name.text.trim();
    if (value.isEmpty) {
      setState(() => _message = l10n.accountSettingsNameRequired);
      return;
    }
    final controller = widget.appConfig.controller;
    if (controller == null) {
      setState(() => _message = l10n.settingsChangeNotStored('unavailable'));
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await controller.editor.stageOperations(<AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/application/name',
          valueText: jsonEncode(value),
        ),
      ]);
      final outcome = await controller.editor.applyPending();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = outcome.status == AisetApplyStatus.applied
            ? null
            : l10n.settingsChangeNotStored(
                outcome.failure?.message ?? '${outcome.status}',
              );
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = l10n.settingsChangeNotStored('${error.runtimeType}');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const Key('account-settings-name'),
                controller: _name,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_save()),
                decoration: InputDecoration(
                  labelText: l10n.accountSettingsNameLabel,
                  isDense: true,
                ),
              ),
            ),
            SizedBox(width: tokens.spacing.small),
            OutlinedButton(
              key: const Key('account-settings-name-save'),
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(l10n.actionSave),
            ),
          ],
        ),
        if (_message case final message?) ...<Widget>[
          SizedBox(height: tokens.spacing.extraSmall),
          Text(
            message,
            key: const Key('account-settings-name-message'),
            style: TextStyle(color: tokens.palette.error),
          ),
        ],
      ],
    );
  }
}

/// Edits `application.timezone` through the one `AppConfig` apply pipeline.
///
/// Values come from [ianaTimezones], matching the server's accepted enum. A
/// stored value outside that list (for example a native device default such as
/// `MSK`) is treated as unset so the dropdown never receives an unknown value.
class _AccountTimezoneField extends StatefulWidget {
  const _AccountTimezoneField({required this.appConfig});

  final AppConfigRuntime appConfig;

  @override
  State<_AccountTimezoneField> createState() => _AccountTimezoneFieldState();
}

class _AccountTimezoneFieldState extends State<_AccountTimezoneField> {
  String? _selected;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    final current = widget.appConfig.timezone;
    _selected = ianaTimezones.contains(current) ? current : null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = aiuiL10n(context);
    final controller = widget.appConfig.controller;
    if (controller == null) {
      setState(() => _message = l10n.settingsChangeNotStored('unavailable'));
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await controller.editor.stageOperations(<AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/application/timezone',
          valueText: jsonEncode(_selected ?? ''),
        ),
      ]);
      final outcome = await controller.editor.applyPending();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = outcome.status == AisetApplyStatus.applied
            ? null
            : l10n.settingsChangeNotStored(
                outcome.failure?.message ?? '${outcome.status}',
              );
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = l10n.settingsChangeNotStored('${error.runtimeType}');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: DropdownButtonFormField<String?>(
                key: const Key('account-settings-timezone'),
                initialValue: _selected,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.accountSettingsTimezoneLabel,
                  isDense: true,
                ),
                items: <DropdownMenuItem<String?>>[
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      l10n.accountSettingsTimezoneUnset,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  for (final zone in ianaTimezones)
                    DropdownMenuItem<String?>(
                      value: zone,
                      child: Text(
                        zone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _selected = value),
              ),
            ),
            SizedBox(width: tokens.spacing.small),
            OutlinedButton(
              key: const Key('account-settings-timezone-save'),
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(l10n.actionSave),
            ),
          ],
        ),
        if (_message case final message?) ...<Widget>[
          SizedBox(height: tokens.spacing.extraSmall),
          Text(
            message,
            key: const Key('account-settings-timezone-message'),
            style: TextStyle(color: tokens.palette.error),
          ),
        ],
      ],
    );
  }
}

/// Edits `application.location` through the one `AppConfig` apply pipeline.
class _AccountLocationField extends StatefulWidget {
  const _AccountLocationField({required this.appConfig});

  final AppConfigRuntime appConfig;

  @override
  State<_AccountLocationField> createState() => _AccountLocationFieldState();
}

class _AccountLocationFieldState extends State<_AccountLocationField> {
  late final TextEditingController _location = TextEditingController(
    text: widget.appConfig.location,
  );
  bool _saving = false;
  String? _message;

  @override
  void dispose() {
    _location.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = aiuiL10n(context);
    final value = _location.text.trim();
    final controller = widget.appConfig.controller;
    if (controller == null) {
      setState(() => _message = l10n.settingsChangeNotStored('unavailable'));
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await controller.editor.stageOperations(<AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/application/location',
          valueText: jsonEncode(value),
        ),
      ]);
      final outcome = await controller.editor.applyPending();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = outcome.status == AisetApplyStatus.applied
            ? null
            : l10n.settingsChangeNotStored(
                outcome.failure?.message ?? '${outcome.status}',
              );
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = l10n.settingsChangeNotStored('${error.runtimeType}');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const Key('account-settings-location'),
                controller: _location,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_save()),
                decoration: InputDecoration(
                  labelText: l10n.accountSettingsLocationLabel,
                  isDense: true,
                ),
              ),
            ),
            SizedBox(width: tokens.spacing.small),
            OutlinedButton(
              key: const Key('account-settings-location-save'),
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(l10n.actionSave),
            ),
          ],
        ),
        if (_message case final message?) ...<Widget>[
          SizedBox(height: tokens.spacing.extraSmall),
          Text(
            message,
            key: const Key('account-settings-location-message'),
            style: TextStyle(color: tokens.palette.error),
          ),
        ],
      ],
    );
  }
}
