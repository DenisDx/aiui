/// The settings screen over the generated aiset tree editor (SPEC §10, §11.8).
///
/// The screen renders the `settings.page` slot (or the core [AisetEditor]) and
/// adds a compact appearance panel over the SAME `ui` branch of the one
/// `AppConfig`. Theme, density and language changes go through the common
/// validation/apply pipeline and become effective live; an invalid draft keeps
/// the last working configuration. Reset-all, per-group reset and cancel are
/// available (SPEC §16.3, §16.4, UI-07).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/services.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../app/server_graph.dart';
import '../audio/live_audio_analysis.dart';
import '../audio/platform_audio_backend.dart';
import '../auth/account_session.dart';
import '../auth/recovery_key_store.dart';
import '../nodes/qwen/qwen_config.dart'
    show qwenBeijingRegion, qwenDefaultModel, qwenDefaultRegion;
import '../server/server_config_sync.dart';
import '../server/server_models.dart' show AiuiServerException, GraphTemplate;
import 'server/voice_recognition_prompt.dart';
import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';
import '../settings/config_sync_state.dart';
import '../settings/config_sync_store.dart';
import '../settings/settings_file_picker.dart';
import '../tools/http_client.dart';
import 'account/account_settings_section.dart';
import 'account/delete_all_section.dart';
import 'account/email_sent_dialog.dart';
import 'account/help_button.dart';
import 'account/recovery_key_entry.dart';
import 'account/registration_dialog.dart';
import 'l10n/l10n.dart';
import 'sound_config_view.dart';
import 'theme/aiui_tokens.dart';
import 'ui_content.dart';

/// The width cap shared with the aiset editor's own centered form.
///
/// The editor caps its tree at 840 logical pixels (`_kAisetFormMaxWidth` in
/// aiset_flutter, private to that package). The appearance panel and the
/// storage/revision line above it use the same cap so the whole settings page
/// reads as one column on a desktop instead of a full-bleed header over a
/// narrower form; on a phone the cap is inactive and the same widgets use the
/// full viewport (SPEC §16.4 adaptivity).
const double _kSettingsFormMaxWidth = 840;

/// Progressive-disclosure level of the settings screen.
///
/// [basic] and [advanced] are persisted in `ui.settings_mode`; the screen
/// opens at the persisted level unless the host requests a specific
/// [SettingsScreen.initialMode]. [full] adds the complete aiset tree editor
/// and is entered only after an explicit risk confirmation; it is never
/// persisted or restored.
enum SettingsMode { basic, advanced, full }

/// Section ids used to force expansion states when the full mode is entered.
///
/// The screen keeps a set of currently expanded ids ([_SettingsScreenState]
/// state) instead of relying on each tile's own adaptive default: entering
/// `full` resets it to [_sectionAllSettings] so the tree editor opens while
/// the quick sections collapse.
const String _sectionAccount = 'account';
const String _sectionMode = 'mode';
const String _sectionProviders = 'providers';
const String _sectionMcp = 'mcp';
const String _sectionSpeakerRecognition = 'speaker-recognition';
const String _sectionXiaozhiDetection = 'xiaozhi-detection';
const String _sectionAppearance = 'appearance';
const String _sectionSound = 'sound';
const String _sectionServer = 'server';
const String _sectionAllSettings = 'all-settings';

/// Compact styling for the tree-wide expand/collapse commands: the two labels
/// stay on one run on a 320 px phone and the strip keeps its height.
const ButtonStyle _treeCommandStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll<Size>(Size(0, 36)),
  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
    EdgeInsets.symmetric(horizontal: 8),
  ),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

/// Centers [child] in the settings form column, filling the available width up
/// to [_kSettingsFormMaxWidth].
///
/// `SizedBox(width: double.infinity)` is required because `Center` hands loose
/// constraints down and a stretched `Column` child would otherwise shrink-wrap
/// to its longest line.
Widget _formWidth(Widget child) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: _kSettingsFormMaxWidth),
    child: SizedBox(width: double.infinity, child: child),
  ),
);

/// The routed settings screen.
///
/// [registry] resolves the `settings.page` slot so a plugin can replace or wrap
/// the core editor (SPEC §11.6/§11.8).
class SettingsScreen extends StatefulWidget {
  /// Creates the screen.
  const SettingsScreen({
    super.key,
    required this.appConfig,
    required this.registry,
    required this.filePicker,
    this.accountSession,
    this.recoveryKeyStore,
    this.serverConfigSync,
    this.configSyncState,
    this.resolveServerOrigin,
    this.resolveApiToken,
    this.httpClient,
    this.onSettingsRestored,
    this.onDeleteAll,
    this.onSaveConfiguration,
    this.onLoadConfiguration,
    this.audioBackend,
    this.microphoneFrames,
    this.initialMode = SettingsMode.basic,
    this.expandServer = false,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The application registry.
  final AiuiRegistryImpl registry;

  /// The platform picker used by the repair path.
  final AppConfigFilePicker filePicker;

  /// Account session for the server section; `null` hides the account block.
  final AccountSession? accountSession;

  /// Recovery-key store used by the account block; `null` hides it.
  final RecoveryKeyStore? recoveryKeyStore;

  /// The `server_config` sync used by the "Server configuration" section.
  ///
  /// `null` keeps the section read-only: without a syncer the upload and reset
  /// actions stay disabled.
  final ServerConfigSync? serverConfigSync;

  /// Whole-config sync state shared with the shell; `null` builds a
  /// screen-local state over an in-memory metadata store when resolvers exist.
  final ConfigSyncState? configSyncState;

  /// Resolves the account server origin for the settings file store.
  final Uri? Function()? resolveServerOrigin;

  /// Resolves the account API token for the settings file store.
  final String? Function()? resolveApiToken;

  /// Transport used by the settings file store.
  final HttpClientPort? httpClient;

  /// Called after a successful restore-from-server so the host can rebuild.
  final VoidCallback? onSettingsRestored;

  /// Host wipe callback for the danger zone; `null` hides the section.
  ///
  /// The shell owns the actual deletion (key, session, configuration and
  /// stores) so the settings screen stays free of destructive persistence.
  final Future<void> Function()? onDeleteAll;

  /// Host callback that saves the configuration to a file; `null` hides it.
  ///
  /// The shell owns the file dialog and the outcome messages, so the settings
  /// screen only forwards the user's intent.
  final Future<void> Function()? onSaveConfiguration;

  /// Host callback that loads a configuration file; `null` hides it.
  final Future<void> Function()? onLoadConfiguration;

  /// Audio backend used by the "Sound" section; `null` hides the section.
  ///
  /// The shell passes the voice graph's live backend so device selection and
  /// the speaker/microphone tests use the same device the session will open.
  final PlatformAudioBackend? audioBackend;

  /// Already-active capture frames reused by the microphone test.
  ///
  /// `null` lets the Sound view open capture for its own test.
  final Stream<CaptureAudioFrame>? microphoneFrames;

  /// The disclosure level of this visit.
  ///
  /// Defaults to [SettingsMode.basic]; the shell opens [SettingsMode.advanced]
  /// from the server network-error action. Only an explicit non-basic value
  /// overrides the persisted `ui.settings_mode`.
  final SettingsMode initialMode;

  /// Whether the advanced Server settings section starts expanded.
  ///
  /// Used together with [initialMode] by the network-error action; it does not
  /// change which sections exist.
  final bool expandServer;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// The disclosure level of this visit: an explicit host request wins,
  /// otherwise the persisted `ui.settings_mode`.
  late SettingsMode _mode = widget.initialMode != SettingsMode.basic
      ? widget.initialMode
      : _settingsModeFromConfig();

  /// Restores `ui.settings_mode`; `full` is never restored (risk-gated per
  /// entry), so only `advanced` differs from the default.
  SettingsMode _settingsModeFromConfig() =>
      widget.appConfig.values.uiSettingsMode == 'advanced'
      ? SettingsMode.advanced
      : SettingsMode.basic;

  /// Section ids forced open in the current mode, or `null` for the adaptive
  /// default. Entering [SettingsMode.full] sets `{all-settings}` so the tree
  /// editor opens and the quick sections collapse.
  Set<String>? _expandedSections;

  /// Bumped on every mode change so the body (and its expansion tiles) remount
  /// with the new [_expandedSections], instead of keeping the previous state.
  int _expansionEpoch = 0;

  /// Messenger of this settings route.
  ///
  /// [build] installs its own [ScaffoldMessenger] below this widget, so a lookup
  /// from [State.context] would reach the application's root messenger and put
  /// a dialog's message on the chat route behind these settings.
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  bool _settingsSyncChecked = false;
  ConfigSyncState? _fallbackConfigSyncState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkSettingsSync());
    });
  }

  @override
  void dispose() {
    _fallbackConfigSyncState?.dispose();
    super.dispose();
  }

  ConfigSyncState? _configSyncState() {
    final provided = widget.configSyncState;
    if (provided != null) return provided;
    final controller = widget.appConfig.controller;
    final origin = widget.resolveServerOrigin;
    final token = widget.resolveApiToken;
    final http = widget.httpClient;
    if (controller == null || origin == null || token == null || http == null) {
      return null;
    }
    return _fallbackConfigSyncState ??= ConfigSyncState(
      resolveController: () => widget.appConfig.controller,
      resolveOrigin: origin,
      resolveApiToken: token,
      httpClient: http,
      store: ConfigSyncStore(InMemoryConfigSyncBackend()),
    );
  }

  /// Runs the whole-config sync decision table on opening Settings.
  Future<void> _checkSettingsSync() async {
    if (_settingsSyncChecked) return;
    _settingsSyncChecked = true;
    final state = _configSyncState();
    if (state == null || !state.available) return;
    final result = await state.sync();
    if (!mounted || !result.adopted) return;
    widget.onSettingsRestored?.call();
    _messengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(aiuiL10n(context).settingsRestoredFromServer)),
    );
  }

  /// Switches the disclosure mode, persists it when possible, and updates the
  /// forced section state atomically.
  void _switchMode(SettingsMode mode, {Set<String>? expandedSections}) {
    setState(() {
      _mode = mode;
      _expandedSections = expandedSections;
      _expansionEpoch++;
    });
    _persistSettingsMode(mode);
  }

  /// Saves the disclosure level to `/ui/settings_mode`; `full` stays
  /// session-only so the risk gate runs on every entry.
  void _persistSettingsMode(SettingsMode mode) {
    if (mode == SettingsMode.full) return;
    final controller = widget.appConfig.controller;
    if (controller == null) return;
    unawaited(() async {
      try {
        await stageAppConfigValues(controller, <String, Object?>{
          '/ui/settings_mode': mode.name,
        });
      } on Object {
        // A failed write keeps the last working mode.
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.accountSession;
    final store = widget.recoveryKeyStore;
    final accountSection = session == null || store == null
        ? null
        : _AccountPanel(
            session: session,
            store: store,
            appConfig: widget.appConfig,
            showIdentity: _mode != SettingsMode.basic,
            initiallyExpanded:
                _expandedSections?.contains(_sectionAccount) ?? false,
          );
    final onDeleteAll = widget.onDeleteAll;
    // The danger zone lives below the ordinary settings: the appearance header
    // keeps its viewport height, and the destructive action stays at the end of
    // the page where users expect it. It is hidden in the basic mode.
    final dangerSection = onDeleteAll == null
        ? null
        : Padding(
            // No horizontal inset: the danger zone shares the form/action
            // width with save/load and the mode actions. Its own card supplies
            // the inner padding for the title, help and delete button.
            padding: const EdgeInsets.only(top: 12, bottom: 16),
            child: _formWidth(
              DeleteAllSettingsSection(
                onDeleteAll: onDeleteAll,
                session: session,
                store: store,
              ),
            ),
          );
    final fullContent = buildUiContent(
      context,
      () => widget.registry.slots.build(
        SlotNames.settingsPage,
        SlotBuildContext(
          slot: SlotNames.settingsPage,
          arguments: <String, Object?>{
            'appConfig': widget.appConfig,
            'filePicker': widget.filePicker,
            'dangerZone': dangerSection,
          },
          locale: Localizations.localeOf(context).toLanguageTag(),
        ),
      ),
      fallback: SettingsEditorView(
        appConfig: widget.appConfig,
        filePicker: widget.filePicker,
        presets: widget.registry.themePresets,
        localizationBundles: widget.registry.localizationBundles,
        accountSession: session,
        serverConfigSync: widget.serverConfigSync,
        resolveServerOrigin: widget.resolveServerOrigin,
        resolveApiToken: widget.resolveApiToken,
        httpClient: widget.httpClient,
        footer: dangerSection,
      ),
      debugLabel: SlotNames.settingsPage,
    );
    // An unusable document shows the repair panel (owned by the editor view)
    // in every mode: the compact controls need a working controller.
    final content = !widget.appConfig.available
        ? fullContent
        : _CompactSettingsBody(
            // Remounting on a mode change lets each ExpansionTile pick up the
            // new forced expansion state (SPEC §16.4 progressive disclosure).
            key: ValueKey<int>(_expansionEpoch),
            appConfig: widget.appConfig,
            presets: widget.registry.themePresets,
            localizationBundles: widget.registry.localizationBundles,
            mode: _mode,
            expandedSections: _expandedSections,
            dangerSection: dangerSection,
            allSettingsContent: fullContent,
            accountSection: accountSection,
            accountSession: session,
            serverConfigSync: widget.serverConfigSync,
            configSyncState: _configSyncState(),
            onSettingsRestored: widget.onSettingsRestored,
            audioBackend: widget.audioBackend,
            microphoneFrames: widget.microphoneFrames,
            expandServer: widget.expandServer,
            onSave: widget.onSaveConfiguration,
            onLoad: widget.onLoadConfiguration,
            onAdvanced: () => _switchMode(SettingsMode.advanced),
            onSwitchSimple: () => _switchMode(SettingsMode.basic),
            onReturnSimple: () => _switchMode(SettingsMode.basic),
            onAllSettings: _requestFullMode,
            onEnterRecoveryKey: session == null || store == null
                ? null
                : () => unawaited(_openRecoveryKeyEntry(session, store)),
          );
    // Scope status messages to this route: a snackbar must not outlive a
    // return to the chat and cover its composer.
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        appBar: AppBar(title: Text(aiuiL10n(context).settingsTitle)),
        // The compact body renders the account panel with the other sections.
        // An unusable document shows the repair panel instead and has no
        // compact body, so the account block stays above it as before.
        body: accountSection != null && !widget.appConfig.available
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _formWidth(
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: accountSection,
                    ),
                  ),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
    );
  }

  /// Opens the recovery-key entry flow from the registration dialog.
  ///
  /// Mirrors the shell: the entry dialog opens on top of the registration
  /// dialog, and its own close action returns to it. A completed entry closes
  /// the dialog and reports the result on this route's messenger
  /// ([_messengerKey]), not on the chat route behind the settings.
  Future<void> _openRecoveryKeyEntry(
    AccountSession session,
    RecoveryKeyStore store,
  ) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => RecoveryKeyEntry(
      session: session,
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
      onCompleted: (message) {
        Navigator.of(dialogContext).pop();
        if (message != null && message.isNotEmpty) {
          _messengerKey.currentState?.showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      },
    ),
  );

  /// Confirms the risk, then enters the full tree editor.
  ///
  /// The dialog is shown before the mode changes, so a cancellation leaves the
  /// current mode and its content untouched.
  Future<void> _requestFullMode() async {
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-advanced-warning'),
        title: Text(l10n.settingsAdvancedWarningTitle),
        content: Text(l10n.settingsAdvancedWarningBody),
        actions: <Widget>[
          TextButton(
            key: const Key('settings-advanced-warning-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.settingsAdvancedWarningCancel),
          ),
          FilledButton(
            key: const Key('settings-advanced-warning-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settingsAdvancedWarningConfirm),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _switchMode(
        SettingsMode.full,
        expandedSections: const <String>{_sectionAllSettings},
      );
    }
  }
}

/// The collapsible settings body shared by the basic, advanced and full modes.
///
/// It renders the quick sections, the advanced actions and, in the full mode,
/// the "All settings" panel holding the `settings.page` content (the core tree
/// editor by default). A separate stateful
/// widget keeps the apply pipeline below the screen's [ScaffoldMessenger], so a
/// refusal or confirmation snackbar has a scaffold to attach to (SPEC §16.4).
class _CompactSettingsBody extends StatefulWidget {
  const _CompactSettingsBody({
    super.key,
    required this.appConfig,
    required this.presets,
    required this.localizationBundles,
    required this.mode,
    required this.expandedSections,
    required this.dangerSection,
    required this.allSettingsContent,
    required this.accountSection,
    required this.accountSession,
    required this.serverConfigSync,
    required this.configSyncState,
    required this.onSettingsRestored,
    required this.audioBackend,
    required this.microphoneFrames,
    required this.expandServer,
    required this.onSave,
    required this.onLoad,
    required this.onAdvanced,
    required this.onSwitchSimple,
    required this.onReturnSimple,
    required this.onAllSettings,
    required this.onEnterRecoveryKey,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// Theme presets registered by the application or a plugin.
  final List<ThemePreset> presets;

  /// Namespaced ARB bundles registered by plugins.
  final List<ArbBundle> localizationBundles;

  /// The disclosure level driving which sections and actions are present.
  final SettingsMode mode;

  /// Section ids forced open, or `null` for the adaptive default.
  final Set<String>? expandedSections;

  /// The danger zone built by the screen; `null` hides it.
  final Widget? dangerSection;

  /// The `settings.page` slot content shown in the full mode's tree panel.
  ///
  /// Resolving the slot here (instead of building an [AisetEditor] directly)
  /// keeps a plugin override of the settings page effective in the full mode;
  /// the core default is the tree editor view.
  final Widget allSettingsContent;

  /// The Account panel rendered with the quick sections; `null` hides it.
  final Widget? accountSection;

  /// Account session for the Server settings section; `null` hides the
  /// token/register actions but keeps the address field.
  final AccountSession? accountSession;

  /// The `server_config` sync for the "Server configuration" section; `null`
  /// keeps the MCP editor and the upload/reset actions disabled.
  final ServerConfigSync? serverConfigSync;

  /// The whole-config sync state used by the save/restore buttons; `null`
  /// disables them.
  final ConfigSyncState? configSyncState;

  /// Called after a successful restore-from-server.
  final VoidCallback? onSettingsRestored;

  /// Audio backend for the "Sound" section; `null` hides the section.
  final PlatformAudioBackend? audioBackend;

  /// Active capture frames reused by the "Sound" microphone test.
  final Stream<CaptureAudioFrame>? microphoneFrames;

  /// Whether the Server settings section starts expanded.
  final bool expandServer;

  /// Host save callback; `null` hides the button.
  final Future<void> Function()? onSave;

  /// Host load callback; `null` hides the button.
  final Future<void> Function()? onLoad;

  /// Switches to the advanced mode.
  final VoidCallback onAdvanced;

  /// Switches back to the basic mode.
  final VoidCallback onSwitchSimple;

  /// Switches from the full mode straight back to the basic mode.
  final VoidCallback onReturnSimple;

  /// Requests the full tree editor (after the risk confirmation).
  final VoidCallback onAllSettings;

  /// Opens the recovery-key entry flow from the registration dialog.
  final VoidCallback? onEnterRecoveryKey;

  @override
  State<_CompactSettingsBody> createState() => _CompactSettingsBodyState();
}

class _CompactSettingsBodyState extends State<_CompactSettingsBody>
    with _ConfigEditing<_CompactSettingsBody> {
  AppConfigController? _controller;

  /// Scroll position of the whole body.
  ///
  /// Shared by the [Scrollbar] and the [SingleChildScrollView] so the thumb has
  /// an attached position and paints instead of logging "no ScrollPosition
  /// attached".
  final ScrollController _pageScroll = ScrollController();

  /// The editor's dirty state at the previous notification.
  ///
  /// A transition to clean means the draft was discarded, so the refusal
  /// snackbar that describes it must disappear with it.
  bool _wasDirty = false;

  /// Whether a store/restore exchange with the server is in flight.
  bool _settingsFileBusy = false;

  @override
  void initState() {
    super.initState();
    _bindController();
    widget.accountSession?.addListener(_onSessionChanged);
  }

  @override
  void didUpdateWidget(_CompactSettingsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.appConfig, widget.appConfig)) _bindController();
    if (!identical(oldWidget.accountSession, widget.accountSession)) {
      oldWidget.accountSession?.removeListener(_onSessionChanged);
      widget.accountSession?.addListener(_onSessionChanged);
    }
  }

  @override
  void dispose() {
    widget.accountSession?.removeListener(_onSessionChanged);
    _controller?.editor.removeListener(_onChanged);
    _pageScroll.dispose();
    super.dispose();
  }

  /// Rebuilds when the account session changes, so the AIUI MCP toggle follows
  /// a sign-in or sign-out while the settings screen stays open.
  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  /// Follows the editor so an external apply (import, reset) or a discard
  /// refreshes the compact controls.
  void _bindController() {
    _controller?.editor.removeListener(_onChanged);
    _controller = widget.appConfig.controller;
    _wasDirty = _controller?.editor.isDirty ?? false;
    final editor = _controller?.editor;
    if (editor != null) {
      // The full mode's tree editor needs the absent-keys view (declared keys
      // with neither a stored value nor a descriptor default stay visible).
      if (!editor.showAbsent) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !identical(_controller?.editor, editor)) return;
          editor.showAbsent = true;
        });
      }
      editor.addListener(_onChanged);
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final editor = _controller?.editor;
    if (editor != null) {
      final dirty = editor.isDirty;
      if (_wasDirty && !dirty) {
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      }
      _wasDirty = dirty;
    }
    setState(() {});
  }

  void _showSettingsFileMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  /// Stores the whole configuration on the server through [ConfigSyncState].
  Future<void> _storeSettingsOnServer() async {
    final state = widget.configSyncState;
    if (state == null || !state.available || _settingsFileBusy) return;
    final l10n = aiuiL10n(context);
    setState(() => _settingsFileBusy = true);
    try {
      final stored = await state.saveNow();
      if (!mounted) return;
      if (stored) {
        _showSettingsFileMessage(l10n.settingsStoredOnServer);
        return;
      }
      final result = state.lastResult;
      if (result?.status == ConfigSyncStatus.conflict) return;
      final error = result?.error;
      _showSettingsFileMessage(
        error != null
            ? '${l10n.settingsStoreFailed} ${error.message}'
            : result?.message ?? l10n.settingsStoreFailed,
      );
    } finally {
      if (mounted) setState(() => _settingsFileBusy = false);
    }
  }

  /// Replaces the current configuration with the server copy after a warning.
  Future<void> _restoreSettingsFromServer() async {
    final state = widget.configSyncState;
    if (state == null || !state.available || _settingsFileBusy) return;
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-restore-confirm'),
        title: Text(l10n.settingsRestoreConfirmTitle),
        content: Text(l10n.settingsRestoreConfirmBody),
        actions: <Widget>[
          TextButton(
            key: const Key('settings-restore-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.serverConfigResetConfirmCancel),
          ),
          FilledButton(
            key: const Key('settings-restore-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settingsRestoreConfirmApply),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _settingsFileBusy = true);
    try {
      final loaded = await state.loadNow();
      if (!mounted) return;
      if (loaded) {
        widget.onSettingsRestored?.call();
        _showSettingsFileMessage(l10n.settingsRestoredFromServer);
        return;
      }
      final result = state.lastResult;
      if (result?.status == ConfigSyncStatus.noFile) {
        _showSettingsFileMessage(l10n.settingsRestoreNoFile);
        return;
      }
      final error = result?.error;
      _showSettingsFileMessage(
        error != null
            ? '${l10n.settingsRestoreFailed} ${error.message}'
            : result?.message ?? l10n.settingsRestoreFailed,
      );
    } finally {
      if (mounted) setState(() => _settingsFileBusy = false);
    }
  }

  @override
  AppConfigRuntime get settingsRuntime => widget.appConfig;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final l10n = aiuiL10n(context);
    final isAdvanced = widget.mode != SettingsMode.basic;
    final isFull = widget.mode == SettingsMode.full;
    final serverFilesAvailable = widget.configSyncState?.available ?? false;
    final expanded = widget.expandedSections;
    bool? forced(String id) => expanded?.contains(id);
    final controller = settingsController;
    return Scrollbar(
      controller: _pageScroll,
      child: SingleChildScrollView(
        controller: _pageScroll,
        padding: EdgeInsets.only(bottom: tokens.spacing.large),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // The full mode keeps its exit action above the sections so it is
            // reachable without scrolling past the expanded tree editor.
            if (isFull)
              _formWidth(
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    tokens.spacing.medium,
                    tokens.spacing.small,
                    tokens.spacing.medium,
                    0,
                  ),
                  // The exit action shares the action width group, like the
                  // save/load and mode buttons, instead of shrink-wrapping.
                  child: _EqualWidthActions(
                    children: <Widget>[
                      OutlinedButton.icon(
                        key: const Key('settings-return-simple'),
                        onPressed: widget.onReturnSimple,
                        icon: const Icon(Icons.arrow_back),
                        label: Text(l10n.settingsReturnSimple),
                      ),
                    ],
                  ),
                ),
              ),
            _formWidth(
              Padding(
                padding: EdgeInsets.only(top: tokens.spacing.small),
                child: ExpansionTileTheme(
                  data: _settingsTileTheme(context),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ?widget.accountSection,
                      if (isAdvanced)
                        _ModePanel(
                          appConfig: widget.appConfig,
                          onApply: applySettingsValues,
                          initiallyExpanded: forced(_sectionMode),
                        ),
                      if (isAdvanced)
                        _ProvidersPanel(
                          appConfig: widget.appConfig,
                          busy: settingsBusy,
                          onApply: applySettingsValues,
                          initiallyExpanded: forced(_sectionProviders),
                        ),
                      if (isAdvanced)
                        _McpPanel(
                          appConfig: widget.appConfig,
                          busy: settingsBusy,
                          // An existing session object is not enough: the
                          // AIUI MCP tools need an authenticated server
                          // (a held API token), not merely a recovery key.
                          serverConnected:
                              widget.accountSession?.apiToken != null,
                          onApply: applySettingsValues,
                          initiallyExpanded: forced(_sectionMcp),
                        ),
                      if (isAdvanced)
                        _SpeakerRecognitionPanel(
                          appConfig: widget.appConfig,
                          busy: settingsBusy,
                          onApply: applySettingsValues,
                          serverConfigSync: widget.serverConfigSync,
                          serverConnected:
                              widget.serverConfigSync != null &&
                              widget.accountSession?.apiToken != null,
                          initiallyExpanded: forced(
                            _sectionSpeakerRecognition,
                          ),
                        ),
                      _AppearancePanel(
                        appConfig: widget.appConfig,
                        presets: widget.presets,
                        localizationBundles: widget.localizationBundles,
                        busy: settingsBusy,
                        onApply: applySettingsValues,
                        onCancel: cancelSettingsChanges,
                        onResetGroup: resetSettingsGroup,
                        initiallyExpanded: forced(_sectionAppearance) ?? false,
                      ),
                      if (widget.audioBackend != null)
                        _SoundPanel(
                          appConfig: widget.appConfig,
                          backend: widget.audioBackend!,
                          microphoneFrames: widget.microphoneFrames,
                          busy: settingsBusy,
                          showVad: isAdvanced,
                          onApply: applySettingsValues,
                          initiallyExpanded: forced(_sectionSound) ?? false,
                        ),
                      _ServerPanel(
                        appConfig: widget.appConfig,
                        session: widget.accountSession,
                        serverConfigSync: widget.serverConfigSync,
                        busy: settingsBusy,
                        onApply: applySettingsValues,
                        initiallyExpanded: expanded == null
                            ? (widget.expandServer ? true : null)
                            : forced(_sectionServer),
                        onEnterRecoveryKey: widget.onEnterRecoveryKey,
                      ),
                      if (isAdvanced)
                        _XiaozhiDetectionPanel(
                          appConfig: widget.appConfig,
                          busy: settingsBusy,
                          serverConfigSync: widget.serverConfigSync,
                          serverConnected:
                              widget.serverConfigSync != null &&
                              widget.accountSession?.apiToken != null,
                          initiallyExpanded: forced(
                            _sectionXiaozhiDetection,
                          ),
                        ),
                      if (isFull && controller != null)
                        _AllSettingsPanel(
                          controller: controller,
                          content: widget.allSettingsContent,
                          storageLabel: widget.appConfig.storageLabel,
                          initiallyExpanded:
                              forced(_sectionAllSettings) ?? false,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            _formWidth(
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    FilledButton.icon(
                      key: const Key('settings-store-server'),
                      onPressed: serverFilesAvailable && !_settingsFileBusy
                          ? () => unawaited(_storeSettingsOnServer())
                          : null,
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: Text(l10n.settingsStoreOnServer),
                    ),
                    SizedBox(height: tokens.spacing.extraSmall),
                    Text(
                      l10n.settingsStoreOnServerHint,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: tokens.palette.onSurfaceVariant),
                    ),
                    SizedBox(height: tokens.spacing.small),
                    OutlinedButton.icon(
                      key: const Key('settings-restore-server'),
                      onPressed: serverFilesAvailable && !_settingsFileBusy
                          ? () => unawaited(_restoreSettingsFromServer())
                          : null,
                      icon: const Icon(Icons.cloud_download_outlined),
                      label: Text(l10n.settingsRestoreFromServer),
                    ),
                    if (!serverFilesAvailable) ...<Widget>[
                      SizedBox(height: tokens.spacing.extraSmall),
                      Text(
                        l10n.settingsServerConfigNotConnected,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: tokens.palette.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (isAdvanced) ...<Widget>[
              _formWidth(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _SaveLoadActions(
                    onSave: widget.onSave,
                    onLoad: widget.onLoad,
                  ),
                ),
              ),
              ?widget.dangerSection,
              if (!isFull)
                _formWidth(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: _AdvancedModeActions(
                      onSwitchSimple: widget.onSwitchSimple,
                      onAllSettings: widget.onAllSettings,
                    ),
                  ),
                ),
            ] else
              _formWidth(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _EqualWidthActions(
                    children: <Widget>[
                      OutlinedButton.icon(
                        key: const Key('settings-advanced-mode'),
                        onPressed: widget.onAdvanced,
                        icon: const Icon(Icons.tune),
                        label: Text(l10n.settingsAdvancedMode),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The Account section of the settings screen.
///
/// Every mode renders the same collapsible [ExpansionTile], collapsed by
/// default. The panel header carries the single "Account" title, so
/// [AccountSettingsSection] paints only its content.
class _AccountPanel extends StatelessWidget {
  const _AccountPanel({
    required this.session,
    required this.store,
    required this.appConfig,
    required this.showIdentity,
    required this.initiallyExpanded,
  });

  /// Account session shown and driven by the section.
  final AccountSession session;

  /// Recovery-key store used by the show/enter flows.
  final RecoveryKeyStore store;

  /// Main configuration supplying the editable display name.
  final AppConfigRuntime appConfig;

  /// Whether the timezone and location fields are shown.
  final bool showIdentity;

  /// Whether the open panel starts expanded.
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final content = AccountSettingsSection(
      session: session,
      store: store,
      appConfig: appConfig,
      showIdentity: showIdentity,
    );
    return KeyedSubtree(
      key: const Key('settings-account'),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        title: Row(
          children: <Widget>[
            Expanded(child: Text(l10n.accountSettingsTitle)),
            HelpButton(
              title: l10n.settingsHelpAccount,
              body: l10n.settingsHelpAccountBody,
            ),
          ],
        ),
        tilePadding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.medium,
          vertical: tokens.spacing.small,
        ),
        childrenPadding: EdgeInsets.fromLTRB(
          tokens.spacing.medium,
          tokens.spacing.small,
          tokens.spacing.medium,
          tokens.spacing.medium,
        ),
        // Stretch the account content so the panel shares the form width.
        children: <Widget>[SizedBox(width: double.infinity, child: content)],
      ),
    );
  }
}

/// The "Set mode" section: three global working presets over the graph and MCP.
///
/// The active preset is detected from the authored `nodes` graph (SPEC_.md
/// «Settings rework»); every button stays enabled and always asks for
/// confirmation, including the one that is already active. Applying a preset
/// rewrites the graph through the shared apply pipeline and shows a short
/// result message.
class _ModePanel extends StatelessWidget {
  const _ModePanel({
    required this.appConfig,
    required this.onApply,
    this.initiallyExpanded,
  });

  /// The main configuration runtime (graph and MCP settings).
  final AppConfigRuntime appConfig;

  /// Stages and applies the preset values through the shared pipeline.
  final Future<void> Function(
    Map<String, Object?> values, {
    String? successMessage,
  })
  onApply;

  /// Whether the card starts open; `null` uses the adaptive default.
  final bool? initiallyExpanded;

  /// The preset values for [mode], read at apply time.
  Map<String, Object?> _valuesFor(AiuiWorkingMode mode) => switch (mode) {
    AiuiWorkingMode.serverFull => _serverFullValues(),
    AiuiWorkingMode.localModelServer => <String, Object?>{
      '/nodes': _localModelServerGraph(),
      '/tools/mcp/use_aiui': true,
    },
    AiuiWorkingMode.offline => _offlineValues(),
  };

  /// The server-full graph and the MCP flags it requires.
  ///
  /// Every configured MCP server is switched off; the entries themselves are
  /// kept so their settings survive switching the mode back.
  Map<String, Object?> _serverFullValues() {
    final values = <String, Object?>{
      '/nodes': _serverFullGraph(),
      '/tools/mcp/use_aiui': false,
    };
    final servers = _disabledMcpServers(appConfig.values.root);
    if (servers != null) values['/tools/mcp/servers'] = servers;
    return values;
  }

  /// The offline flags: the graph is kept, only the server model is switched
  /// off.
  Map<String, Object?> _offlineValues() {
    final values = <String, Object?>{'/tools/mcp/use_aiui': false};
    final node = _nodeSettings(appConfig.nodes, 'aiui_live_sound_llm');
    if (node != null && _nodeEnabled(node)) {
      values['/nodes/aiui_live_sound_llm/enabled'] = false;
    }
    return values;
  }

  /// Confirms [mode] with its help text, then applies the preset.
  Future<void> _confirm(BuildContext context, _ModeChoice choice) async {
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-mode-confirm'),
        title: Row(
          children: <Widget>[
            Expanded(child: Text(l10n.settingsModeConfirmTitle(choice.label))),
            HelpButton(title: choice.label, body: choice.help),
          ],
        ),
        content: SingleChildScrollView(child: Text(choice.confirmBody)),
        actions: <Widget>[
          TextButton(
            key: const Key('settings-mode-confirm-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.settingsModeCancel),
          ),
          FilledButton(
            key: const Key('settings-mode-confirm-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settingsModeApply),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await onApply(
      _valuesFor(choice.mode),
      successMessage: choice.successMessage,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    final active = detectAiuiWorkingMode(appConfig.nodes);
    final choices = <_ModeChoice>[
      _ModeChoice(
        mode: AiuiWorkingMode.offline,
        buttonKey: const Key('settings-mode-offline'),
        label: l10n.settingsModeOffline,
        help: l10n.settingsModeHelpOffline,
        confirmBody: l10n.settingsModeConfirmBodyOffline,
        successMessage: l10n.settingsModeResultOffline,
      ),
      _ModeChoice(
        mode: AiuiWorkingMode.localModelServer,
        buttonKey: const Key('settings-mode-local-server'),
        label: l10n.settingsModeLocalServer,
        help: l10n.settingsModeHelpLocalServer,
        confirmBody: l10n.settingsModeConfirmBodyLocalServer,
        successMessage: l10n.settingsModeResultLocalServer,
      ),
      _ModeChoice(
        mode: AiuiWorkingMode.serverFull,
        buttonKey: const Key('settings-mode-server-full'),
        label: l10n.settingsModeServerFull,
        help: l10n.settingsModeHelpServerFull,
        confirmBody: l10n.settingsModeConfirmBodyServerFull,
        successMessage: l10n.settingsModeResultServerFull,
      ),
    ];
    return ExpansionTile(
      key: const Key('settings-mode'),
      initiallyExpanded: initiallyExpanded ?? false,
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.settingsSetModeTitle)),
          // The intro doubles as the panel help; the per-preset help stays in
          // the confirmation dialog.
          HelpButton(
            title: l10n.settingsHelpSetMode,
            body: l10n.settingsModeIntro,
          ),
        ],
      ),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l10n.settingsModeIntro,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(height: tokens.spacing.small),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.info_outline,
              size: tokens.spacing.large,
              color: theme.colorScheme.error,
            ),
            SizedBox(width: tokens.spacing.small),
            Expanded(
              child: Text(
                l10n.settingsModeOfflineWarning,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: tokens.spacing.medium),
        _AppearanceGrid(
          maxColumns: 3,
          children: <Widget>[
            for (final choice in choices)
              _ModeButton(
                buttonKey: choice.buttonKey,
                label: choice.label,
                active: choice.mode == active,
                onPressed: () => unawaited(_confirm(context, choice)),
              ),
          ],
        ),
      ],
    );
  }
}

/// One working-mode preset and its localized texts.
class _ModeChoice {
  const _ModeChoice({
    required this.mode,
    required this.buttonKey,
    required this.label,
    required this.help,
    required this.confirmBody,
    required this.successMessage,
  });

  final AiuiWorkingMode mode;
  final Key buttonKey;
  final String label;
  final String help;

  /// The mode-specific confirmation text; each preset changes a different set
  /// of graph nodes and MCP flags, so one generic body was misleading.
  final String confirmBody;
  final String successMessage;
}

/// One always-enabled preset button; the active mode carries a dashed outline
/// and a check mark but stays clickable.
class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.buttonKey,
    required this.label,
    required this.active,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final color = Theme.of(context).colorScheme.primary;
    final content = Row(
      children: <Widget>[
        Icon(
          active ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 18,
        ),
        SizedBox(width: tokens.spacing.extraSmall),
        Expanded(
          child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    return MergeSemantics(
      child: Semantics(
        // The active preset is a toggle state on the ONE focusable button;
        // a wrapper `Semantics(button: true)` node produced a second button in
        // the accessibility tree with no active state.
        toggled: active,
        child: CustomPaint(
          foregroundPainter: active
              ? _DashedBorderPainter(
                  color: color,
                  radius: tokens.geometry.radiusMedium,
                )
              : null,
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: buttonKey,
              onPressed: onPressed,
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a dashed rounded-rectangle outline over the active preset button.
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final dashed = Path();
    for (final metric in path.computeMetrics()) {
      var start = 0.0;
      while (start < metric.length) {
        final end = math.min(start + 6, metric.length);
        dashed.addPath(metric.extractPath(start, end), Offset.zero);
        start = end + 4;
      }
    }
    canvas.drawPath(dashed, paint);
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// One node's settings, or `null` when absent or not an object.
Map<String, Object?>? _nodeSettings(Map<String, Object?> nodes, String id) {
  final value = nodes[id];
  if (value is! Map) return null;
  return <String, Object?>{
    for (final entry in value.entries) '${entry.key}': entry.value,
  };
}

/// Whether a node is enabled (`enabled` defaults to `true`).
bool _nodeEnabled(Map<String, Object?> node) => node['enabled'] != false;

/// The `server_full` graph: the server node, the sound device and the chat.
///
/// It is the shared constant `VoiceGraphBuilder.loadGraph` builds in server
/// graph mode, so the preset and the loaded graph cannot drift.
Map<String, Object?> _serverFullGraph() => serverThinClientGraphNodes;

/// The documented basic local graph (spec_graph §5.1) with one server model
/// node and one tool caller.
Map<String, Object?> _localModelServerGraph() => <String, Object?>{
  'sound_device': <String, Object?>{
    'outputs': <String>['aiui_live_sound_llm'],
  },
  'aiui_live_sound_llm': <String, Object?>{
    'outputs': <String>['sound_device', 'screen_chat', 'tool_caller1'],
  },
  'screen_chat': <String, Object?>{
    'outputs': <String>['aiui_live_sound_llm', 'context_builder'],
  },
  'context_builder': <String, Object?>{
    'outputs': <String>['aiui_live_sound_llm'],
  },
  'tool_caller1': <String, Object?>{
    'type': 'tool_caller',
    'outputs': <String>['context_builder'],
  },
};

/// The configured MCP servers with `enabled` set to `false`, or `null` when
/// there are none to rewrite.
List<Object?>? _disabledMcpServers(Map<String, Object?> root) {
  final tools = root['tools'];
  final mcp = tools is Map ? tools['mcp'] : null;
  final servers = mcp is Map ? mcp['servers'] : null;
  if (servers is! List || servers.isEmpty) return null;
  final result = <Object?>[];
  for (final server in servers) {
    if (server is Map) {
      final copy = <String, Object?>{
        for (final entry in server.entries) '${entry.key}': entry.value,
      };
      copy['enabled'] = false;
      result.add(copy);
    } else {
      result.add(server);
    }
  }
  return result;
}

/// The "AI providers and AI models" section over the `providers` branch
/// (SPEC_.md «Settings rework»).
///
/// It is a deliberately simplified editor: the effective provider entries are
/// listed (the descriptor default `qwen` included), a new provider is added
/// from a template, and each row edits `enabled`, `base_url` (the "URL" field),
/// `credential_ref` (the "API key" field names the secret entry, never the key
/// value), `model`, and a free-form JSON object merged into the entry.
class _ProvidersPanel extends StatefulWidget {
  const _ProvidersPanel({
    required this.appConfig,
    required this.busy,
    required this.onApply,
    this.initiallyExpanded,
  });

  /// The main configuration runtime (the `providers` branch source).
  final AppConfigRuntime appConfig;

  /// Whether an apply is in flight.
  final bool busy;

  /// Stages and applies provider values through the shared pipeline.
  final Future<void> Function(
    Map<String, Object?> values, {
    String? successMessage,
  })
  onApply;

  /// Whether the card starts open; `null` uses the adaptive default.
  final bool? initiallyExpanded;

  @override
  State<_ProvidersPanel> createState() => _ProvidersPanelState();
}

class _ProvidersPanelState extends State<_ProvidersPanel> {
  /// Scroll position of the bounded provider list.
  ///
  /// Shared by the [Scrollbar] and the [SingleChildScrollView] so the long
  /// list has an attached position and a visible cue when its rows clip.
  final ScrollController _listScroll = ScrollController();

  @override
  void dispose() {
    _listScroll.dispose();
    super.dispose();
  }

  /// Opens the add-provider dialog; the current ids seed the suffix rule.
  Future<void> _openAddDialog(BuildContext context) async {
    final l10n = aiuiL10n(context);
    final providers = _providerEntries(widget.appConfig.values.root);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _AddProviderDialog(
        existingIds: providers.keys.toSet(),
        busy: widget.busy,
        onAdd: (id, entry) => widget.onApply(<String, Object?>{
          '/providers/${_escapePointerToken(id)}': entry,
        }, successMessage: l10n.settingsProvidersSaved),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final providers = _providerEntries(widget.appConfig.values.root);
    return ExpansionTile(
      key: const Key('settings-providers'),
      // The section is a long editor: start collapsed in every mode so the
      // remaining settings stay within reach; the user opens it on demand.
      initiallyExpanded: widget.initiallyExpanded ?? false,
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.settingsProvidersTitle)),
          HelpButton(
            title: l10n.settingsHelpProviders,
            body: l10n.settingsProvidersHelp,
          ),
        ],
      ),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const Key('settings-providers-add'),
            onPressed: widget.busy
                ? null
                : () => unawaited(_openAddDialog(context)),
            icon: const Icon(Icons.add),
            label: Text(l10n.settingsProvidersAdd),
          ),
        ),
        SizedBox(height: tokens.spacing.small),
        if (providers.isEmpty)
          Text(
            l10n.settingsProvidersEmpty,
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          // The provider rows live in their own scroll area so a long list
          // does not push the remaining settings out of reach (SPEC §16.4).
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: Scrollbar(
              controller: _listScroll,
              child: SingleChildScrollView(
                controller: _listScroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final entry in providers.entries)
                      _ProviderRow(
                        key: ValueKey<String>(
                          'settings-providers-${entry.key}',
                        ),
                        id: entry.key,
                        entry: entry.value,
                        busy: widget.busy,
                        onApply: widget.onApply,
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The effective `providers` map (id → object settings) of [root].
///
/// Non-object entries are skipped: the descriptor keeps them, but the compact
/// editor can only edit provider objects.
Map<String, Map<String, Object?>> _providerEntries(Object? root) {
  final providers = root is Map ? root['providers'] : null;
  if (providers is! Map) return const <String, Map<String, Object?>>{};
  final result = <String, Map<String, Object?>>{};
  for (final entry in providers.entries) {
    final value = entry.value;
    if (value is! Map) continue;
    result['${entry.key}'] = <String, Object?>{
      for (final field in value.entries) '${field.key}': field.value,
    };
  }
  return result;
}

/// One configured provider: a fixed id header, the common fields and a JSON
/// field for everything else.
///
/// The id is the configuration key and is never edited here. "Save" writes the
/// whole provider entry in one atomic apply: `enabled`, `base_url`,
/// `credential_ref`, `model`, `voice` (omitted when empty), plus the decoded
/// "other settings" object. Invalid JSON or a non-object JSON value keeps the
/// last applied configuration and shows an inline error instead.
class _ProviderRow extends StatefulWidget {
  const _ProviderRow({
    super.key,
    required this.id,
    required this.entry,
    required this.busy,
    required this.onApply,
  });

  /// The provider id (the key in the `providers` branch).
  final String id;

  /// The effective entry the row starts from.
  final Map<String, Object?> entry;

  /// Whether an apply is in flight.
  final bool busy;

  /// Stages and applies the provider entry.
  final Future<void> Function(
    Map<String, Object?> values, {
    String? successMessage,
  })
  onApply;

  @override
  State<_ProviderRow> createState() => _ProviderRowState();
}

class _ProviderRowState extends State<_ProviderRow> {
  /// The keys the compact row owns; the "other settings" JSON holds the rest.
  static const Set<String> _managedFields = <String>{
    'enabled',
    'base_url',
    'credential_ref',
    'model',
    'voice',
  };

  late final TextEditingController _url = TextEditingController(
    text: _field('base_url'),
  );
  late final TextEditingController _apiKey = TextEditingController(
    text: _field('credential_ref'),
  );
  late final TextEditingController _model = TextEditingController(
    text: _field('model'),
  );
  late final TextEditingController _voice = TextEditingController(
    text: _field('voice'),
  );
  late final TextEditingController _other = TextEditingController(
    text: _otherSettingsText(),
  );

  /// The inline "other settings" error, or `null` when the field is valid.
  String? _otherError;

  String _field(String name) {
    final value = widget.entry[name];
    return value is String ? value : '';
  }

  /// The current entry fields not owned by a dedicated control, pretty-printed.
  String _otherSettingsText() {
    final others = <String, Object?>{
      for (final entry in widget.entry.entries)
        if (!_managedFields.contains(entry.key)) entry.key: entry.value,
    };
    if (others.isEmpty) return '{}';
    return const JsonEncoder.withIndent('  ').convert(others);
  }

  /// Decodes the "other settings" field, or reports the inline error.
  ///
  /// Returns `null` when the text is invalid; the caller then leaves the
  /// configuration untouched.
  Map<String, Object?>? _decodeOther(BuildContext context) {
    final l10n = aiuiL10n(context);
    final text = _other.text.trim();
    if (text.isEmpty) {
      setState(() => _otherError = null);
      return <String, Object?>{};
    }
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (error) {
      setState(
        () => _otherError = l10n.settingsProvidersOtherInvalid(error.message),
      );
      return null;
    }
    if (decoded is! Map) {
      setState(() => _otherError = l10n.settingsProvidersOtherNotObject);
      return null;
    }
    setState(() => _otherError = null);
    return <String, Object?>{
      for (final entry in decoded.entries) '${entry.key}': entry.value,
    };
  }

  /// Applies the whole provider entry in one atomic batch.
  Future<void> _save() async {
    final others = _decodeOther(context);
    if (others == null) return;
    final l10n = aiuiL10n(context);
    final url = _url.text.trim();
    final apiKey = _apiKey.text.trim();
    final model = _model.text.trim();
    final voice = _voice.text.trim();
    final entry = <String, Object?>{
      ...others,
      'enabled': widget.entry['enabled'] != false,
      if (url.isNotEmpty) 'base_url': url,
      if (apiKey.isNotEmpty) 'credential_ref': apiKey,
      if (model.isNotEmpty) 'model': model,
      if (voice.isNotEmpty) 'voice': voice,
    };
    await widget.onApply(<String, Object?>{
      '/providers/${_escapePointerToken(widget.id)}': entry,
    }, successMessage: l10n.settingsProvidersSaved);
  }

  Future<void> _setEnabled(bool value) async {
    final l10n = aiuiL10n(context);
    // The provider object is governed as one free-form value, so the switch
    // writes the whole entry instead of a nested pointer.
    await widget.onApply(<String, Object?>{
      '/providers/${_escapePointerToken(widget.id)}': <String, Object?>{
        ...widget.entry,
        'enabled': value,
      },
    }, successMessage: l10n.settingsProvidersSaved);
  }

  @override
  void dispose() {
    _url.dispose();
    _apiKey.dispose();
    _model.dispose();
    _voice.dispose();
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    final enabled = widget.entry['enabled'] != false;
    final id = widget.id;
    return Padding(
      padding: EdgeInsets.only(bottom: tokens.spacing.medium),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                // The id is the configuration key: a fixed, copyable header,
                // never an editable field.
                child: SelectionArea(
                  child: Text(
                    id,
                    key: Key('settings-providers-$id-id'),
                    style: theme.textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              // Merge the "Enabled" label into the switch's semantics so a
              // screen reader announces a named switch instead of a bare
              // "switch, off".
              MergeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(l10n.settingsProvidersEnabled),
                    SizedBox(width: tokens.spacing.extraSmall),
                    Switch(
                      key: Key('settings-providers-$id-enabled'),
                      value: enabled,
                      onChanged: widget.busy
                          ? null
                          : (value) => unawaited(_setEnabled(value)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Text(
            l10n.settingsProvidersIdFixed,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          SizedBox(height: tokens.spacing.small),
          TextField(
            key: Key('settings-providers-$id-url'),
            controller: _url,
            enabled: !widget.busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.settingsProvidersUrl,
              isDense: true,
            ),
          ),
          SizedBox(height: tokens.spacing.small),
          TextField(
            key: Key('settings-providers-$id-api-key'),
            controller: _apiKey,
            enabled: !widget.busy,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.settingsProvidersApiKey,
              helperText: l10n.settingsProvidersApiKeyHint,
              helperMaxLines: 3,
              isDense: true,
            ),
          ),
          SizedBox(height: tokens.spacing.small),
          TextField(
            key: Key('settings-providers-$id-model'),
            controller: _model,
            enabled: !widget.busy,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.settingsProvidersModel,
              isDense: true,
            ),
          ),
          SizedBox(height: tokens.spacing.small),
          TextField(
            key: Key('settings-providers-$id-voice'),
            controller: _voice,
            enabled: !widget.busy,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.settingsModelVoice,
              isDense: true,
            ),
          ),
          SizedBox(height: tokens.spacing.small),
          TextField(
            key: Key('settings-providers-$id-other'),
            controller: _other,
            enabled: !widget.busy,
            minLines: 3,
            maxLines: 8,
            autocorrect: false,
            enableSuggestions: false,
            style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            decoration: InputDecoration(
              labelText: l10n.settingsProvidersOtherSettings,
              helperText: l10n.settingsProvidersOtherHint,
              helperMaxLines: 2,
              errorText: _otherError,
              errorMaxLines: 3,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          SizedBox(height: tokens.spacing.small),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: Key('settings-providers-$id-save'),
              onPressed: widget.busy ? null : () => unawaited(_save()),
              child: Text(l10n.settingsProvidersSave),
            ),
          ),
          const Divider(height: 24),
        ],
      ),
    );
  }
}

/// The three provider templates of the add-provider dialog.
enum _ProviderTemplate { qwen, qwenInternational, other }

/// The add-provider dialog: a short explanation, a template chooser and the
/// prefilled provider fields.
///
/// The template only fills the fields; every value stays editable. On Add the
/// provider id gets a `_2`, `_3`, … suffix when the id already exists, and the
/// entry is inserted under `providers.<id>` by the caller.
class _AddProviderDialog extends StatefulWidget {
  const _AddProviderDialog({
    required this.existingIds,
    required this.busy,
    required this.onAdd,
  });

  /// Provider ids already configured (the suffix rule input).
  final Set<String> existingIds;

  /// Whether an apply is in flight.
  final bool busy;

  /// Inserts the new provider entry under the unique [id].
  final Future<void> Function(String id, Map<String, Object?> entry) onAdd;

  @override
  State<_AddProviderDialog> createState() => _AddProviderDialogState();
}

class _AddProviderDialogState extends State<_AddProviderDialog> {
  /// The provider endpoint prefilled for the China (mainland) template.
  static const String _qwenUrl = 'wss://dashscope.aliyuncs.com';

  /// The provider endpoint prefilled for the international template.
  static const String _qwenInternationalUrl =
      'wss://dashscope-intl.aliyuncs.com';

  _ProviderTemplate _template = _ProviderTemplate.qwen;

  final TextEditingController _id = TextEditingController();
  final TextEditingController _url = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _region = TextEditingController();
  final TextEditingController _workspace = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();

  /// The inline id error, or `null` when the id is present.
  String? _idError;

  /// Whether the add is in flight; guards against a double submit pop.
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _fillTemplate(_template);
  }

  /// Replaces the fields with the template's prefilled values.
  void _fillTemplate(_ProviderTemplate template) {
    switch (template) {
      case _ProviderTemplate.qwen:
        _setFields(
          id: 'qwen',
          url: _qwenUrl,
          model: qwenDefaultModel,
          // The mainland endpoint lives in the Beijing region; only the
          // international template uses Singapore (the global default).
          region: qwenBeijingRegion,
        );
      case _ProviderTemplate.qwenInternational:
        _setFields(
          id: 'qwen_intl',
          url: _qwenInternationalUrl,
          model: qwenDefaultModel,
          region: qwenDefaultRegion,
        );
      case _ProviderTemplate.other:
        _setFields(id: '', url: '', model: '', region: '');
    }
  }

  void _setFields({
    required String id,
    required String url,
    required String model,
    required String region,
  }) {
    _id.text = id;
    _url.text = url;
    _model.text = model;
    _region.text = region;
    _workspace.text = '';
    _apiKey.text = '';
    _idError = null;
  }

  /// The id with the first free numeric suffix (`base`, `base_2`, `base_3`, …).
  String _uniqueId(String base) {
    if (!widget.existingIds.contains(base)) return base;
    var index = 2;
    while (widget.existingIds.contains('${base}_$index')) {
      index++;
    }
    return '${base}_$index';
  }

  Future<void> _add() async {
    if (_submitting) return;
    final l10n = aiuiL10n(context);
    final base = _id.text.trim();
    if (base.isEmpty) {
      setState(() => _idError = l10n.settingsProvidersIdRequired);
      return;
    }
    final id = _uniqueId(base);
    final url = _url.text.trim();
    final model = _model.text.trim();
    final region = _region.text.trim();
    final workspace = _workspace.text.trim();
    final apiKey = _apiKey.text.trim();
    final entry = <String, Object?>{
      'enabled': true,
      if (url.isNotEmpty) 'base_url': url,
      if (apiKey.isNotEmpty) 'credential_ref': apiKey,
      if (model.isNotEmpty) 'model': model,
      if (region.isNotEmpty) 'region': region,
      if (workspace.isNotEmpty) 'workspace_id': workspace,
    };
    setState(() => _submitting = true);
    try {
      await widget.onAdd(id, entry);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _id.dispose();
    _url.dispose();
    _model.dispose();
    _region.dispose();
    _workspace.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const Key('settings-providers-add-dialog'),
      title: Text(l10n.settingsProvidersAddTitle),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.settingsProvidersHelp,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: tokens.spacing.medium),
            Text(
              l10n.settingsProvidersTemplate,
              style: theme.textTheme.labelMedium,
            ),
            SizedBox(height: tokens.spacing.extraSmall),
            // The three templates are a single-select choice: expose them as a
            // radio group instead of the checkbox role a ChoiceChip announces.
            Semantics(
              role: SemanticsRole.radioGroup,
              container: true,
              child: Wrap(
                spacing: tokens.spacing.small,
                runSpacing: tokens.spacing.extraSmall,
                children: <Widget>[
                  _templateChip(
                    _ProviderTemplate.qwen,
                    l10n.settingsProvidersTemplateQwen,
                    'settings-providers-template-qwen',
                  ),
                  _templateChip(
                    _ProviderTemplate.qwenInternational,
                    l10n.settingsProvidersTemplateQwenInternational,
                    'settings-providers-template-qwen-intl',
                  ),
                  _templateChip(
                    _ProviderTemplate.other,
                    l10n.settingsProvidersTemplateOther,
                    'settings-providers-template-other',
                  ),
                ],
              ),
            ),
            SizedBox(height: tokens.spacing.medium),
            TextField(
              key: const Key('settings-providers-id'),
              controller: _id,
              enabled: !widget.busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.settingsProvidersId,
                errorText: _idError,
                isDense: true,
              ),
            ),
            SizedBox(height: tokens.spacing.small),
            TextField(
              key: const Key('settings-providers-url'),
              controller: _url,
              enabled: !widget.busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.settingsProvidersUrl,
                isDense: true,
              ),
            ),
            SizedBox(height: tokens.spacing.small),
            TextField(
              key: const Key('settings-providers-model'),
              controller: _model,
              enabled: !widget.busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.settingsProvidersModel,
                isDense: true,
              ),
            ),
            SizedBox(height: tokens.spacing.small),
            TextField(
              key: const Key('settings-providers-region'),
              controller: _region,
              enabled: !widget.busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.settingsProvidersRegion,
                isDense: true,
              ),
            ),
            SizedBox(height: tokens.spacing.small),
            TextField(
              key: const Key('settings-providers-workspace'),
              controller: _workspace,
              enabled: !widget.busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.settingsProvidersWorkspaceId,
                isDense: true,
              ),
            ),
            SizedBox(height: tokens.spacing.small),
            TextField(
              key: const Key('settings-providers-api-key'),
              controller: _apiKey,
              enabled: !widget.busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.settingsProvidersApiKey,
                helperText: l10n.settingsProvidersApiKeyHint,
                helperMaxLines: 3,
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('settings-providers-add-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const Key('settings-providers-add-confirm'),
          onPressed: widget.busy || _submitting
              ? null
              : () => unawaited(_add()),
          child: Text(l10n.settingsProvidersAdd),
        ),
      ],
    );
  }

  /// One template choice chip keyed for the widget tests.
  ///
  /// The chip is a radio, not a checkbox: the semantics node carries the
  /// checked state inside the mutually exclusive group, and the chip's own
  /// checkbox semantics are excluded.
  Widget _templateChip(_ProviderTemplate template, String label, String key) {
    final selected = _template == template;
    void select() {
      if (widget.busy) return;
      setState(() {
        _template = template;
        _fillTemplate(template);
      });
    }

    return Semantics(
      key: Key(key),
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: !widget.busy,
      label: label,
      onTap: widget.busy ? null : select,
      child: ExcludeSemantics(
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: widget.busy ? null : (_) => select(),
        ),
      ),
    );
  }
}

/// The "MCP servers" section: the AIUI-server MCP switch and a server list
/// placeholder (SPEC_.md «Settings rework»).
///
/// Only the switch is functional: it writes `tools.mcp.use_aiui`, the same
/// setting the working-mode presets change. The per-server list is a stub until
/// the MCP server data model is specified, so the list stays empty and the Add
/// action is disabled.
class _McpPanel extends StatelessWidget {
  const _McpPanel({
    required this.appConfig,
    required this.busy,
    required this.serverConnected,
    required this.onApply,
    this.initiallyExpanded,
  });

  /// The main configuration runtime (the `tools.mcp` branch source).
  final AppConfigRuntime appConfig;

  /// Whether an apply is in flight.
  final bool busy;

  /// Whether an AIUI server is connected; the AIUI MCP switch is disabled
  /// without one.
  final bool serverConnected;

  /// Stages and applies configuration values through the shared pipeline.
  final Future<void> Function(
    Map<String, Object?> values, {
    String? successMessage,
  })
  onApply;

  /// Whether the card starts open; `null` starts it collapsed.
  final bool? initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    final canToggle = !busy && serverConnected;
    return ExpansionTile(
      key: const Key('settings-mcp'),
      initiallyExpanded: initiallyExpanded ?? false,
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.settingsMcpTitle)),
          HelpButton(title: l10n.settingsHelpMcp, body: l10n.settingsMcpHelp),
        ],
      ),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        SwitchListTile(
          key: const Key('settings-mcp-use-aiui'),
          contentPadding: EdgeInsets.zero,
          value: appConfig.values.useAiuiMcp,
          onChanged: canToggle
              ? (value) => unawaited(
                  onApply(<String, Object?>{
                    '/tools/mcp/use_aiui': value,
                  }, successMessage: l10n.settingsMcpSaved),
                )
              : null,
          title: Text(l10n.settingsMcpUseAiui),
          subtitle: serverConnected ? null : Text(l10n.settingsMcpNoServerHint),
        ),
        SizedBox(height: tokens.spacing.small),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(l10n.settingsMcpEmpty, style: theme.textTheme.bodySmall),
        ),
        SizedBox(height: tokens.spacing.extraSmall),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l10n.settingsMcpComingSoon,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(height: tokens.spacing.small),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const Key('settings-mcp-add'),
            onPressed: null,
            icon: const Icon(Icons.add),
            label: Text(l10n.settingsMcpAddServer),
          ),
        ),
      ],
    );
  }
}

/// The "Speaker recognition" section: independent local and server toggles.
///
/// Local recognition writes `diarization.enabled` through the shared apply
/// pipeline. Server recognition writes `voice_recognition.enabled` in the
/// synced `server_config` branch through [ServerConfigSync.save]; without a
/// syncer or an authenticated token there is no way to save it, so the switch
/// stays disabled with a hint.
class _SpeakerRecognitionPanel extends StatefulWidget {
  const _SpeakerRecognitionPanel({
    required this.appConfig,
    required this.busy,
    required this.onApply,
    required this.serverConfigSync,
    required this.serverConnected,
    this.initiallyExpanded,
  });

  /// The main configuration runtime (`diarization` and `server_config`).
  final AppConfigRuntime appConfig;

  /// Whether an apply is in flight.
  final bool busy;

  /// Stages and applies configuration values through the shared pipeline.
  final Future<void> Function(
    Map<String, Object?> values, {
    String? successMessage,
  })
  onApply;

  /// The syncer behind the server toggle; `null` disables it.
  final ServerConfigSync? serverConfigSync;

  /// Whether a server sync and an active account token are available.
  final bool serverConnected;

  /// Whether the card starts open; `null` starts it collapsed.
  final bool? initiallyExpanded;

  @override
  State<_SpeakerRecognitionPanel> createState() =>
      _SpeakerRecognitionPanelState();
}

class _SpeakerRecognitionPanelState extends State<_SpeakerRecognitionPanel> {
  /// Whether a `server_config` save is in flight.
  bool _serverBusy = false;

  /// Whether the server toggle can be saved.
  bool get _canSaveServer =>
      widget.serverConnected &&
      widget.serverConfigSync != null &&
      !_serverBusy &&
      !widget.busy;

  /// Saves `voice_recognition.enabled` into the synced server config.
  Future<void> _toggleServerRecognition(bool value) async {
    final sync = widget.serverConfigSync;
    if (sync == null || !_canSaveServer) return;
    final l10n = aiuiL10n(context);
    final existing = widget.appConfig.serverConfigContent['voice_recognition'];
    final content = <String, Object?>{
      ...widget.appConfig.serverConfigContent,
      'voice_recognition': <String, Object?>{
        if (existing is Map)
          for (final entry in existing.entries) '${entry.key}': entry.value,
        'enabled': value,
      },
    };
    setState(() => _serverBusy = true);
    final result = await sync.save(content);
    if (!mounted) return;
    setState(() => _serverBusy = false);
    switch (result) {
      case ServerConfigSyncUploaded():
      case ServerConfigSyncAdopted():
        break;
      case ServerConfigSyncFailed(:final error, :final message):
        _showMessage(
          l10n.settingsSpeakerRecognitionSaveFailed(error?.message ?? message),
        );
      case ServerConfigSyncConflict():
      case ServerConfigSyncSkipped():
        _showMessage(l10n.serverRecognitionEnableNotSaved);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final serverAvailable =
        widget.serverConnected && widget.serverConfigSync != null;
    final canToggleLocal = !widget.busy && !_serverBusy;
    return ExpansionTile(
      key: const Key('settings-speaker-recognition'),
      initiallyExpanded: widget.initiallyExpanded ?? false,
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.settingsSpeakerRecognitionTitle)),
          HelpButton(
            title: l10n.settingsSpeakerRecognitionHelpTitle,
            body: l10n.settingsSpeakerRecognitionHelpBody,
          ),
        ],
      ),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        SwitchListTile(
          key: const Key('settings-speaker-recognition-local'),
          contentPadding: EdgeInsets.zero,
          value: widget.appConfig.values.diarizationEnabled,
          onChanged: canToggleLocal
              ? (value) => unawaited(
                  widget.onApply(<String, Object?>{
                    '/diarization/enabled': value,
                  }),
                )
              : null,
          title: Text(l10n.settingsSpeakerRecognitionLocal),
        ),
        SwitchListTile(
          key: const Key('settings-speaker-recognition-server'),
          contentPadding: EdgeInsets.zero,
          value: voiceRecognitionEnabledInServerConfig(
            widget.appConfig.serverConfigContent,
          ),
          onChanged: _canSaveServer
              ? (value) => unawaited(_toggleServerRecognition(value))
              : null,
          title: Text(l10n.settingsSpeakerRecognitionServer),
          subtitle: serverAvailable
              ? null
              : Text(l10n.settingsSpeakerRecognitionNoServerHint),
        ),
      ],
    );
  }
}

/// The detection mode encoded by `voice_recognition.mode`.
///
/// A legacy `enabled: true` branch without a `mode` reads as [voice]; an
/// absent mode (or `enabled: false`) means no detection.
enum _XiaozhiDetectionMode { none, voice, wakeWord, voiceThenWakeWord }

/// Reads the Xiaozhi detection mode from a `server_config` content map.
_XiaozhiDetectionMode _xiaozhiModeFromContent(Map<String, Object?> content) {
  final branch = content['voice_recognition'];
  if (branch is! Map) return _XiaozhiDetectionMode.none;
  final mode = branch['mode'];
  if (mode is String && mode.isNotEmpty) {
    return switch (mode) {
      'voice' => _XiaozhiDetectionMode.voice,
      'wake_word' => _XiaozhiDetectionMode.wakeWord,
      'voice_then_wake_word' => _XiaozhiDetectionMode.voiceThenWakeWord,
      _ => _XiaozhiDetectionMode.none,
    };
  }
  return branch['enabled'] == true
      ? _XiaozhiDetectionMode.voice
      : _XiaozhiDetectionMode.none;
}

/// The "Xiaozhi detection" section of the Server settings.
///
/// The two checkboxes drive `voice_recognition.mode`, the switch toggles
/// `voice_recognition.drop_unrecognized`, and the wake-word field edits this
/// account's entry in `voice_recognition.wake_words`. All are written through
/// [ServerConfigSync.save]; the account id key is fetched once from
/// `GET /api/v1/account` and a fetch failure disables the field.
class _XiaozhiDetectionPanel extends StatefulWidget {
  const _XiaozhiDetectionPanel({
    required this.appConfig,
    required this.busy,
    required this.serverConfigSync,
    required this.serverConnected,
    this.initiallyExpanded,
  });

  /// The main configuration runtime (`server_config`).
  final AppConfigRuntime appConfig;

  /// Whether an apply is in flight.
  final bool busy;

  /// The syncer behind the writes; `null` disables the controls.
  final ServerConfigSync? serverConfigSync;

  /// Whether a server sync and an active account token are available.
  final bool serverConnected;

  /// Whether the card starts open; `null` starts it collapsed.
  final bool? initiallyExpanded;

  @override
  State<_XiaozhiDetectionPanel> createState() =>
      _XiaozhiDetectionPanelState();
}

class _XiaozhiDetectionPanelState extends State<_XiaozhiDetectionPanel> {
  /// Serializes saves so a wake-word commit and a checkbox toggle cannot race.
  Future<void> _saveQueue = Future<void>.value();

  /// Number of queued or running saves.
  int _queuedSaves = 0;

  /// Whether any save is queued or running.
  bool _working = false;

  /// This account's server id from `GET /api/v1/account`, or `null`.
  String? _accountId;

  /// Whether the account id fetch is in flight.
  bool _accountLoading = false;

  final TextEditingController _wakeWordController = TextEditingController();
  final FocusNode _wakeWordFocus = FocusNode();

  /// Last config value applied to the field, so rebuilds do not erase edits.
  String? _lastWakeWordValue;

  /// Text already submitted, so Enter plus focus loss does not save twice.
  String? _committedWakeWord;

  bool get _connected =>
      widget.serverConnected && widget.serverConfigSync != null;

  bool get _canSave => _connected && !_working && !widget.busy;

  _XiaozhiDetectionMode get _mode =>
      _xiaozhiModeFromContent(widget.appConfig.serverConfigContent);

  bool get _wakeWordEnabled => switch (_mode) {
    _XiaozhiDetectionMode.wakeWord ||
    _XiaozhiDetectionMode.voiceThenWakeWord => true,
    _ => false,
  };

  /// Reads `voice_recognition.drop_unrecognized`; absent means `false`.
  bool get _dropUnrecognized {
    final branch = widget.appConfig.serverConfigContent['voice_recognition'];
    if (branch is! Map) return false;
    return branch['drop_unrecognized'] == true;
  }

  bool get _canEditWakeWord =>
      _canSave && _wakeWordEnabled && _accountId != null && !_accountLoading;

  @override
  void initState() {
    super.initState();
    _lastWakeWordValue = _wakeWordFor(_accountId);
    _wakeWordFocus.addListener(_onWakeWordFocusChanged);
    if (_connected) {
      _accountLoading = true;
      unawaited(_loadAccount());
    }
  }

  @override
  void didUpdateWidget(_XiaozhiDetectionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final connected = _connected;
    final wasConnected =
        oldWidget.serverConnected && oldWidget.serverConfigSync != null;
    final syncChanged = !identical(
      oldWidget.serverConfigSync,
      widget.serverConfigSync,
    );
    if (syncChanged || (connected && !wasConnected)) {
      _accountId = null;
      _accountLoading = connected;
      if (connected) unawaited(_loadAccount());
    }
    _syncWakeWordFromConfig();
  }

  /// Applies the config value to the field only when it actually changed.
  void _syncWakeWordFromConfig() {
    final value = _wakeWordFor(_accountId);
    if (value == _lastWakeWordValue) return;
    _lastWakeWordValue = value;
    _committedWakeWord = null;
    if (!_wakeWordFocus.hasFocus) _wakeWordController.text = value;
  }

  @override
  void dispose() {
    _wakeWordFocus.removeListener(_onWakeWordFocusChanged);
    _wakeWordFocus.dispose();
    _wakeWordController.dispose();
    super.dispose();
  }

  /// Fetches this account's server id once for the wake-word map key.
  Future<void> _loadAccount() async {
    final sync = widget.serverConfigSync;
    if (sync == null || !widget.serverConnected) return;
    try {
      final account = await sync.fetchAccount();
      if (!mounted) return;
      final accountId = account?.accountId;
      setState(() {
        _accountLoading = false;
        _accountId = accountId;
        _syncWakeWordFromConfig();
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _accountLoading = false;
        _accountId = null;
        _syncWakeWordFromConfig();
      });
    }
  }

  /// Reads `voice_recognition.wake_words[accountId]` from the current content.
  String _wakeWordFor(String? accountId) {
    if (accountId == null) return '';
    final branch = widget.appConfig.serverConfigContent['voice_recognition'];
    if (branch is! Map) return '';
    final words = branch['wake_words'];
    if (words is! Map) return '';
    final value = words[accountId];
    return value is String ? value : '';
  }

  /// Copies the existing `voice_recognition` branch, preserving other keys.
  static Map<String, Object?> _voiceBranch(Map<String, Object?> content) {
    final existing = content['voice_recognition'];
    return <String, Object?>{
      if (existing is Map)
        for (final entry in existing.entries) '${entry.key}': entry.value,
    };
  }

  /// Queues one save and keeps the controls busy until the queue drains.
  void _scheduleSave(Future<void> Function() operation) {
    if (!mounted) return;
    setState(() {
      _queuedSaves++;
      _working = true;
    });
    _saveQueue = _saveQueue.then((_) async {
      try {
        await operation();
      } on Object {
        // The operation reports its own failure; keep the queue alive.
      } finally {
        if (mounted) {
          setState(() {
            _queuedSaves--;
            _working = _queuedSaves > 0;
          });
        }
      }
    });
  }

  /// Converts a checkbox change into the combined `mode` value.
  void _onModeChanged({bool? voice, bool? wake}) {
    if (!_connected || widget.busy) return;
    _scheduleSave(() async {
      if (!mounted) return;
      final content = widget.appConfig.serverConfigContent;
      final current = _xiaozhiModeFromContent(content);
      final currentVoice = switch (current) {
        _XiaozhiDetectionMode.voice ||
        _XiaozhiDetectionMode.voiceThenWakeWord => true,
        _ => false,
      };
      final currentWake = switch (current) {
        _XiaozhiDetectionMode.wakeWord ||
        _XiaozhiDetectionMode.voiceThenWakeWord => true,
        _ => false,
      };
      final nextVoice = voice ?? currentVoice;
      final nextWake = wake ?? currentWake;
      final branch = _voiceBranch(content);
      if (!nextVoice && !nextWake) {
        branch.remove('mode');
        // A legacy `enabled: true` would otherwise read back as voice.
        if (branch['enabled'] == true) branch['enabled'] = false;
      } else {
        branch['mode'] = switch ((nextVoice, nextWake)) {
          (true, true) => 'voice_then_wake_word',
          (true, false) => 'voice',
          _ => 'wake_word',
        };
      }
      await _saveContent(<String, Object?>{
        ...content,
        'voice_recognition': branch,
      });
    });
  }

  /// Writes `voice_recognition.drop_unrecognized`, keeping other keys.
  void _onDropUnrecognizedChanged(bool value) {
    if (!_connected || widget.busy) return;
    _scheduleSave(() async {
      if (!mounted) return;
      final content = widget.appConfig.serverConfigContent;
      final branch = _voiceBranch(content);
      branch['drop_unrecognized'] = value;
      await _saveContent(<String, Object?>{
        ...content,
        'voice_recognition': branch,
      });
    });
  }

  void _onWakeWordFocusChanged() {
    if (!_wakeWordFocus.hasFocus) _onWakeWordSubmitted();
  }

  void _onWakeWordSubmitted() {
    final accountId = _accountId;
    if (!_connected || widget.busy || accountId == null) return;
    final text = _wakeWordController.text;
    if (text == _committedWakeWord) return;
    _committedWakeWord = text;
    _scheduleSave(() => _saveWakeWord(accountId, text));
  }

  /// Writes or removes `wake_words[accountId]`, keeping other accounts.
  Future<void> _saveWakeWord(String accountId, String raw) async {
    if (!mounted) return;
    final phrase = raw.trim();
    final content = widget.appConfig.serverConfigContent;
    final branch = _voiceBranch(content);
    final existingWords = branch['wake_words'];
    final words = <String, Object?>{
      if (existingWords is Map)
        for (final entry in existingWords.entries) '${entry.key}': entry.value,
    };
    if (phrase.isEmpty) {
      if (!words.containsKey(accountId)) return;
      words.remove(accountId);
    } else {
      if (words[accountId] == phrase) return;
      words[accountId] = phrase;
    }
    branch['wake_words'] = words;
    await _saveContent(<String, Object?>{
      ...content,
      'voice_recognition': branch,
    });
  }

  /// Saves [content] and reports failures with the speaker-recognition strings.
  Future<void> _saveContent(Map<String, Object?> content) async {
    final sync = widget.serverConfigSync;
    if (sync == null || !mounted) return;
    final l10n = aiuiL10n(context);
    final result = await sync.save(content);
    if (!mounted) return;
    switch (result) {
      case ServerConfigSyncUploaded():
      case ServerConfigSyncAdopted():
        break;
      case ServerConfigSyncFailed(:final error, :final message):
        _showMessage(
          l10n.settingsSpeakerRecognitionSaveFailed(error?.message ?? message),
        );
      case ServerConfigSyncConflict():
      case ServerConfigSyncSkipped():
        _showMessage(l10n.serverRecognitionEnableNotSaved);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final mode = _mode;
    final voice = switch (mode) {
      _XiaozhiDetectionMode.voice ||
      _XiaozhiDetectionMode.voiceThenWakeWord => true,
      _ => false,
    };
    final wake = switch (mode) {
      _XiaozhiDetectionMode.wakeWord ||
      _XiaozhiDetectionMode.voiceThenWakeWord => true,
      _ => false,
    };
    final canSave = _canSave;
    final wakeEnabled = _canEditWakeWord;
    return ExpansionTile(
      key: const Key('settings-xiaozhi-detection'),
      initiallyExpanded: widget.initiallyExpanded ?? false,
      title: Text(l10n.xiaozhiDetectionTitle),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        if (!_connected) ...<Widget>[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              l10n.xiaozhiDetectionNoServer,
              key: const Key('settings-xiaozhi-no-server'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(height: tokens.spacing.small),
        ],
        CheckboxListTile(
          key: const Key('settings-xiaozhi-by-voice'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: voice,
          onChanged: canSave
              ? (value) => _onModeChanged(voice: value)
              : null,
          title: Text(l10n.xiaozhiDetectByVoice),
        ),
        CheckboxListTile(
          key: const Key('settings-xiaozhi-by-wake-word'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: wake,
          onChanged: canSave
              ? (value) => _onModeChanged(wake: value)
              : null,
          title: Text(l10n.xiaozhiDetectByWakeWord),
        ),
        SwitchListTile(
          key: const Key('settings-xiaozhi-drop-unrecognized'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _dropUnrecognized,
          onChanged: canSave
              ? (value) => _onDropUnrecognizedChanged(value)
              : null,
          title: Text(l10n.xiaozhiDropUnrecognized),
        ),
        TextField(
          key: const Key('settings-xiaozhi-wake-word'),
          controller: _wakeWordController,
          focusNode: _wakeWordFocus,
          enabled: wakeEnabled,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _onWakeWordSubmitted(),
          decoration: InputDecoration(
            labelText: l10n.xiaozhiWakeWordLabel,
            hintText: l10n.xiaozhiWakeWordHint,
            isDense: true,
          ),
        ),
      ],
    );
  }
}

/// The full mode's "All settings" panel: the resolved `settings.page` content.
///
/// It also carries the storage/revision strip and the tree-wide
/// expand/collapse commands. The editor keeps a bounded height because the
/// whole page scrolls; with an unbounded parent a list-based editor could not
/// lay out (SPEC §16.4 scrolling when space is short).
class _AllSettingsPanel extends StatelessWidget {
  const _AllSettingsPanel({
    required this.controller,
    required this.content,
    required this.storageLabel,
    required this.initiallyExpanded,
  });

  /// The configuration controller whose editor is rendered.
  final AppConfigController controller;

  /// The `settings.page` slot content (plugin override or the core tree view).
  final Widget content;

  /// Human-readable storage id shown beside the revision.
  final String storageLabel;

  /// Whether the panel starts open.
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final treeHeight = math.max(320.0, MediaQuery.sizeOf(context).height * 0.5);
    return ExpansionTile(
      key: const Key('settings-all-settings'),
      initiallyExpanded: initiallyExpanded,
      title: Text(l10n.settingsAllSettingsPanel),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: tokens.spacing.medium,
          runSpacing: tokens.spacing.extraSmall,
          children: <Widget>[
            // The storage id and revision token are read-only technical values
            // worth copying when reporting a configuration problem.
            SelectionArea(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: tokens.spacing.medium,
                runSpacing: tokens.spacing.extraSmall,
                children: <Widget>[
                  Text(
                    l10n.settingsStorage(storageLabel),
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    l10n.settingsRevision(controller.revision),
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: tokens.spacing.small,
              runSpacing: tokens.spacing.extraSmall,
              children: <Widget>[
                TextButton(
                  key: const Key('settings-collapse-all'),
                  style: _treeCommandStyle,
                  onPressed: controller.editor.collapseAll,
                  child: Text(l10n.settingsCollapseAll),
                ),
                TextButton(
                  key: const Key('settings-expand-all'),
                  style: _treeCommandStyle,
                  onPressed: controller.editor.expandAll,
                  child: Text(l10n.settingsExpandAll),
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: tokens.spacing.small),
        const Divider(height: 1),
        SizedBox(
          height: treeHeight,
          child: _EmbeddedSettingsScope(child: content),
        ),
      ],
    );
  }
}

/// Marks `settings.page` content rendered inside the compact "All settings"
/// panel, where the panel already supplies the storage strip, the tree
/// commands and the surrounding scroll.
///
/// The core [SettingsEditorView] uses this to render only the tree editor in
/// that context; a plugin override is rendered as its own widget and may
/// ignore the scope.
class _EmbeddedSettingsScope extends InheritedWidget {
  const _EmbeddedSettingsScope({required super.child});

  /// Whether [context] is inside the compact tree panel.
  static bool isEmbedded(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_EmbeddedSettingsScope>() !=
      null;

  @override
  bool updateShouldNotify(_EmbeddedSettingsScope oldWidget) => false;
}

/// The one expansion-tile theme shared by the compact and full modes: a rule
/// above an open card and none below it, so stacked cards read as one list.
ExpansionTileThemeData _settingsTileTheme(BuildContext context) =>
    ExpansionTileThemeData(
      shape: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      collapsedShape: const Border(),
    );

/// Lays out a group of action buttons at one shared width.
///
/// The settings screen uses it for every action row (save/load, the mode
/// switches and the server token actions), so the buttons of one group line up
/// instead of shrinking to their labels. In a wide viewport each child fills an
/// equal share of the row; on a narrow viewport the group stacks with every
/// child full width, which keeps the same width inside the group without
/// squeezing button labels (SPEC_.md «Settings rework»: equal-width buttons).
class _EqualWidthActions extends StatelessWidget {
  const _EqualWidthActions({required this.children});

  /// The action buttons; each receives the same width as its siblings.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final gap = tokens.spacing.small;
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < tokens.layout.mediumMinWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (var index = 0; index < children.length; index++) ...<Widget>[
                if (index > 0) SizedBox(height: gap),
                children[index],
              ],
            ],
          );
        }
        return Row(
          children: <Widget>[
            for (var index = 0; index < children.length; index++) ...<Widget>[
              if (index > 0) SizedBox(width: gap),
              Expanded(child: children[index]),
            ],
          ],
        );
      },
    );
  }
}

/// Save/load configuration buttons forwarded to the shell callbacks.
class _SaveLoadActions extends StatelessWidget {
  const _SaveLoadActions({this.onSave, this.onLoad});

  /// Host save callback; `null` hides the button.
  final Future<void> Function()? onSave;

  /// Host load callback; `null` hides the button.
  final Future<void> Function()? onLoad;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return _EqualWidthActions(
      children: <Widget>[
        if (onSave != null)
          OutlinedButton.icon(
            key: const Key('settings-save-config'),
            onPressed: () => unawaited(onSave!()),
            icon: const Icon(Icons.save_outlined),
            label: Text(l10n.menuSave),
          ),
        if (onLoad != null)
          OutlinedButton.icon(
            key: const Key('settings-load-config'),
            onPressed: () => unawaited(onLoad!()),
            icon: const Icon(Icons.folder_open_outlined),
            label: Text(l10n.accountStartLoadConfig),
          ),
      ],
    );
  }
}

/// The advanced mode's exit actions: back to basic, or on to the full editor.
class _AdvancedModeActions extends StatelessWidget {
  const _AdvancedModeActions({
    required this.onSwitchSimple,
    required this.onAllSettings,
  });

  /// Switches to the basic mode.
  final VoidCallback onSwitchSimple;

  /// Requests the full mode (after the risk confirmation).
  final VoidCallback onAllSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return _EqualWidthActions(
      children: <Widget>[
        OutlinedButton.icon(
          key: const Key('settings-switch-simple'),
          onPressed: onSwitchSimple,
          icon: const Icon(Icons.arrow_back),
          label: Text(l10n.settingsSwitchSimple),
        ),
        // The full editor entry carries the same button chrome and width as
        // the other actions instead of a bare text link.
        OutlinedButton.icon(
          key: const Key('settings-all-settings'),
          onPressed: onAllSettings,
          icon: const Icon(Icons.settings_outlined),
          label: Text(l10n.settingsAllSettings),
        ),
      ],
    );
  }
}

/// Shared apply/reset pipeline for every settings mode.
///
/// The compact body and the full tree editor stage changes through the same one
/// `AppConfig`: aiset validates the candidate, an invalid draft writes nothing
/// and the last working configuration stays active (SPEC §10.4, §16.4).
/// Stages and applies [values] through [controller], creating every absent
/// ancestor container first.
///
/// A `set` operation requires its parent container to exist, so a stored
/// document written before a branch existed needs the ancestors in the same
/// atomic batch. Returns the full apply outcome so callers can report the
/// specific refusal.
Future<AisetApplyOutcome> stageAppConfigValues(
  AppConfigController controller,
  Map<String, Object?> values,
) async {
  final storedTree =
      controller.editor.snapshot?.storedTree ??
      (await controller.editor.load()).storedTree;
  final operations = <AisetOperation>[];
  final ensured = <String>{};
  for (final entry in values.entries) {
    for (final ancestor in _ancestorPointers(entry.key)) {
      if (!ensured.add(ancestor) || _pointerExists(storedTree, ancestor)) {
        continue;
      }
      operations.add(
        AisetOperation(
          kind: AisetOperationKind.set,
          path: ancestor,
          valueText: '{}',
        ),
      );
    }
    operations.add(
      AisetOperation(
        kind: AisetOperationKind.set,
        path: entry.key,
        valueText: jsonEncode(entry.value),
      ),
    );
  }
  await controller.editor.stageOperations(operations);
  return controller.editor.applyPending();
}

/// Stages and applies [values], returning whether the change was applied.
///
/// Shared by the settings controls and by the recording-panel sound dialog so
/// both entry points persist through the same pipeline.
Future<bool> applyAppConfigValues(
  AppConfigController controller,
  Map<String, Object?> values,
) async {
  if (values.isEmpty) return true;
  final outcome = await stageAppConfigValues(controller, values);
  return outcome.status == AisetApplyStatus.applied;
}

mixin _ConfigEditing<T extends StatefulWidget> on State<T> {
  /// The configuration runtime this screen edits.
  AppConfigRuntime get settingsRuntime;

  bool _busy = false;

  /// Whether an apply is in flight.
  bool get settingsBusy => _busy;

  /// The controller behind [settingsRuntime].
  AppConfigController? get settingsController => settingsRuntime.controller;

  /// Stages and applies [values] through the one AppConfig.
  ///
  /// A `set` operation creates the addressed key but requires its parent
  /// container to exist. A stored document may predate a branch (for example a
  /// configuration written before the `ui` branch existed), so every absent
  /// ancestor is created with an empty object in the same atomic batch before
  /// the requested key is written. [successMessage] replaces the generic
  /// confirmation text when the caller groups a change under one explanation.
  Future<void> applySettingsValues(
    Map<String, Object?> values, {
    String? successMessage,
  }) async {
    final controller = settingsController;
    if (controller == null || _busy || values.isEmpty) return;
    final l10n = aiuiL10n(context);
    setState(() => _busy = true);
    try {
      final outcome = await stageAppConfigValues(controller, values);
      if (!mounted) return;
      if (outcome.status != AisetApplyStatus.applied) {
        final message = _failureDetail(outcome);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.settingsChangeNotStored(message))),
        );
        return;
      }
      setState(() {});
      // Confirm only after the frame that installs the new appearance/locale,
      // so the message is formatted in the new language (not one behind) and
      // the snackbar is owned by this route (it never covers the chat input).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              successMessage ?? aiuiL10n(context).settingsChangesApplied,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Drops the unsaved draft and the refusal notice an earlier apply left.
  ///
  /// The editor clears its own apply diagnostics on the draft-epoch change; the
  /// route snackbar is host state, so it is dismissed here as well. Discarding
  /// must leave no validation error behind (SPEC §16.4).
  void cancelSettingsChanges() {
    settingsController?.editor.clearStaged();
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    setState(() {});
  }

  /// The `ui` branch defaults used by the reset commands.
  Map<String, Object?> settingsUiDefaults() {
    final defaults = AppConfigSchema.defaults(
      includeBraveTools: settingsRuntime.options.braveToolsIncluded,
    );
    return (defaults['ui'] as Map).cast<String, Object?>();
  }

  /// Resets one appearance group (or the whole `ui` branch when [path] is
  /// empty) to its descriptor defaults.
  Future<void> resetSettingsGroup(String path) async {
    final defaults = settingsUiDefaults();
    if (path == 'theme') {
      // The theme group is spread over several top-level keys. Write the three
      // scalar choices and CLEAR the nested overrides instead of copying the
      // descriptor defaults into them: an absent key resolves to the descriptor
      // default anyway, while a written value would pin the setting and stop a
      // later preset from changing those roles (SPEC §16.2 inherited roles,
      // §16.3 user values override a preset).
      await applySettingsValues(<String, Object?>{
        for (final key in const <String>[
          'theme_mode',
          'theme_preset',
          'density',
        ])
          '/ui/$key': defaults[key],
        '/ui/spacing': const <String, Object?>{},
        '/ui/typography': const <String, Object?>{},
        '/ui/geometry': const <String, Object?>{},
        '/ui/palettes': const <String, Object?>{
          'light': <String, Object?>{},
          'dark': <String, Object?>{},
        },
      });
      return;
    }
    final value = path.isEmpty ? defaults : defaults[path];
    await applySettingsValues(<String, Object?>{'/ui${_pointer(path)}': value});
  }

  String _pointer(String key) => key.isEmpty ? '' : '/$key';

  /// The most specific message of a refused apply.
  ///
  /// The pipeline's summary is the generic "Staged operations are invalid"; the
  /// first operation issue names the actual rule and pointer, which is what the
  /// user needs to correct the value.
  String _failureDetail(AisetApplyOutcome outcome) {
    final issues = outcome.write?.issues;
    if (issues != null && issues.isNotEmpty) return issues.first.message;
    return outcome.failure?.message ?? '${outcome.status}';
  }
}

/// The pointers of every container between the root and [pointer].
///
/// `/ui/localization/mode` yields `/ui` and `/ui/localization`, outermost
/// first. The root and the leaf are not included.
List<String> _ancestorPointers(String pointer) {
  final tokens = pointer.split('/');
  final ancestors = <String>[];
  var prefix = '';
  for (var index = 1; index < tokens.length - 1; index++) {
    prefix = '$prefix/${tokens[index]}';
    ancestors.add(prefix);
  }
  return ancestors;
}

/// Whether [tree] holds the JSON Pointer [pointer].
bool _pointerExists(Object? tree, String pointer) {
  Object? node = tree;
  for (final token in pointer.split('/').skip(1)) {
    if (node is Map) {
      final key = _unescapePointerToken(token);
      if (!node.containsKey(key)) return false;
      node = node[key];
    } else if (node is List) {
      final index = int.tryParse(token);
      if (index == null || index < 0 || index >= node.length) return false;
      node = node[index];
    } else {
      return false;
    }
  }
  return true;
}

/// Decodes one RFC 6901 pointer token.
String _unescapePointerToken(String token) =>
    token.replaceAll('~1', '/').replaceAll('~0', '~');

/// Encodes one RFC 6901 pointer token.
///
/// A provider id is a map key chosen by the user, so `~` and `/` must be
/// escaped before it becomes a JSON Pointer path segment.
String _escapePointerToken(String token) =>
    token.replaceAll('~', '~0').replaceAll('/', '~1');

/// The core `settings.page` content: the appearance panel, the generated tree,
/// or the repair panel.
class SettingsEditorView extends StatefulWidget {
  /// Creates the view.
  const SettingsEditorView({
    super.key,
    required this.appConfig,
    this.filePicker,
    this.presets = const <ThemePreset>[],
    this.localizationBundles = const <ArbBundle>[],
    this.accountSession,
    this.serverConfigSync,
    this.resolveServerOrigin,
    this.resolveApiToken,
    this.httpClient,
    this.footer,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The picker used to choose a repaired document; `null` disables repair.
  final AppConfigFilePicker? filePicker;

  /// Theme presets registered by the application or a plugin (SPEC §16.3).
  final List<ThemePreset> presets;

  /// Namespaced ARB bundles registered by plugins (SPEC §16.5).
  final List<ArbBundle> localizationBundles;

  /// Account session for the Server settings section in the full editor;
  /// `null` hides the token/register actions but keeps the address field.
  final AccountSession? accountSession;

  /// The `server_config` sync for the full editor's server panel; `null`
  /// disables the MCP editor and the upload/reset actions.
  final ServerConfigSync? serverConfigSync;

  /// Resolves the account server origin for a host-driven settings store.
  final Uri? Function()? resolveServerOrigin;

  /// Resolves the account API token for a host-driven settings store.
  final String? Function()? resolveApiToken;

  /// Transport used by a host-driven settings store.
  final HttpClientPort? httpClient;

  /// Optional trailing content (the danger zone) below the tree.
  ///
  /// Keeping it inside this view's own layout means the appearance header keeps
  /// its viewport height; only the tree/editor area gives up the space.
  final Widget? footer;

  @override
  State<SettingsEditorView> createState() => _SettingsEditorViewState();
}

class _SettingsEditorViewState extends State<SettingsEditorView>
    with _ConfigEditing<SettingsEditorView> {
  bool _repairing = false;
  AppConfigController? _controller;

  @override
  AppConfigRuntime get settingsRuntime => widget.appConfig;

  /// Scroll position of the appearance header strip.
  ///
  /// The strip scrolls independently of the tree when the expanded cards do
  /// not fit; an always-visible thumb (painted only when scrolling is
  /// possible) makes that reachable on a phone, where no hover scrollbar
  /// appears (SPEC §16.4 scrolling when space is short).
  final ScrollController _headerScroll = ScrollController();

  /// Scroll position of the whole page in the compact layout.
  final ScrollController _pageScroll = ScrollController();

  /// The editor's dirty state at the previous notification.
  ///
  /// A transition to clean means the draft was discarded (by this screen or by
  /// the aiset toolbar's own Discard). The refusal snackbar describes that draft,
  /// so it must disappear with it.
  bool _wasDirty = false;

  @override
  void initState() {
    super.initState();
    _bindController();
  }

  @override
  void didUpdateWidget(SettingsEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.appConfig, widget.appConfig)) _bindController();
  }

  @override
  void dispose() {
    _controller?.editor.removeListener(_onChanged);
    _headerScroll.dispose();
    _pageScroll.dispose();
    super.dispose();
  }

  void _bindController() {
    _controller?.editor.removeListener(_onChanged);
    _controller = widget.appConfig.controller;
    final editor = _controller?.editor;
    if (editor != null) {
      // The aiset default editor has no affordance for its absent-keys view,
      // so declared keys with neither a stored value nor a descriptor default
      // (notably every `ui.palettes.*` colour role) would be invisible and
      // uneditable. The host opts in explicitly: the controller only adds the
      // declared keys this principal may see. Applied after the frame because
      // the setter notifies listeners (the root theme resolver included).
      if (!editor.showAbsent) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !identical(_controller?.editor, editor)) return;
          editor.showAbsent = true;
        });
      }
      editor.addListener(_onChanged);
      _wasDirty = editor.isDirty;
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final editor = _controller?.editor;
    if (editor != null) {
      final dirty = editor.isDirty;
      if (_wasDirty && !dirty) {
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      }
      _wasDirty = dirty;
    }
    setState(() {});
  }

  Future<void> _repair() async {
    final picker = widget.filePicker;
    if (picker == null || _repairing) return;
    final l10n = aiuiL10n(context);
    setState(() => _repairing = true);
    try {
      final file = await picker.openConfig(
        maxBytes: widget.appConfig.values.maxImportBytes,
      );
      if (file == null || !mounted) return;
      if (file.oversized) {
        await _showMessage(l10n.importTooLargeMessage);
        return;
      }
      final result = await widget.appConfig.repairBytes(
        Uint8List.fromList(file.bytes),
      );
      if (!mounted) return;
      if (result.repaired) {
        _bindController();
        setState(() {});
        await _showMessage(l10n.settingsRepairApplied);
      } else {
        await _showIssues(result.failureMessage, result.issues);
      }
    } finally {
      if (mounted) setState(() => _repairing = false);
    }
  }

  Future<void> _showIssues(String? message, List<AppConfigIssue> issues) {
    final l10n = aiuiL10n(context);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.settingsStillInvalidTitle),
        content: SelectionArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (message != null) Text(message),
                for (final issue in issues)
                  Padding(
                    padding: EdgeInsets.only(
                      top: AiuiTokens.of(context).spacing.small,
                    ),
                    child: Text(
                      '${issue.path.isEmpty ? '/' : issue.path}: '
                      '${issue.message}',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.actionClose),
          ),
        ],
      ),
    );
  }

  Future<void> _showMessage(String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(message),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(aiuiL10n(context).actionOk),
        ),
      ],
    ),
  );

  /// Collapses every tree node through the aiset view command.
  ///
  /// The controller notifies its listeners, so the bound [_onChanged] rebuild
  /// is enough; the editor consumes the hint itself (SPEC §16.4).
  void _collapseAll() => _controller?.editor.collapseAll();

  /// Expands every tree node through the aiset view command.
  void _expandAll() => _controller?.editor.expandAll();

  @override
  Widget build(BuildContext context) {
    final config = widget.appConfig;
    final tokens = AiuiTokens.of(context);
    final l10n = aiuiL10n(context);
    if (!config.available) {
      final canRepair = widget.filePicker != null && config.canRepair;
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.settingsStoredUnavailable,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    SizedBox(height: tokens.spacing.small),
                    Text(
                      config.failureMessage ??
                          config.failureCode ??
                          l10n.settingsUnknownError,
                    ),
                    if (config.issues.isNotEmpty) ...<Widget>[
                      SizedBox(height: tokens.spacing.medium),
                      Text(
                        l10n.settingsValidityViolated,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      for (final issue in config.issues)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.error_outline),
                          title: Text(issue.path.isEmpty ? '/' : issue.path),
                          subtitle: Text(issue.message),
                        ),
                    ],
                  ],
                ),
              ),
              if (canRepair) ...<Widget>[
                SizedBox(height: tokens.spacing.medium),
                FilledButton.icon(
                  key: const Key('settings-repair'),
                  onPressed: _repairing ? null : _repair,
                  icon: const Icon(Icons.build_outlined),
                  label: Text(l10n.settingsRepairFromFile),
                ),
              ],
              if (widget.footer case final footer?) ...<Widget>[
                SizedBox(height: tokens.spacing.medium),
                footer,
              ],
            ],
          ),
        ),
      );
    }
    final controller = config.controller!;
    // Inside the compact "All Settings" panel the panel supplies the storage
    // strip, the tree commands and the surrounding scroll, so the core view
    // renders only the tree editor. A plugin override of the slot is the whole
    // content widget and need not react to the scope.
    if (_EmbeddedSettingsScope.isEmbedded(context)) {
      return AisetEditor(
        key: const Key('settings-editor'),
        controller: controller.editor,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final header = _formWidth(
          // Expansion tiles draw a rule above and below while open. The
          // storage strip below already has the host divider, so the bottom
          // rule is dropped: one rule, not two, around the strip (D10).
          ExpansionTileTheme(
            data: _settingsTileTheme(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _AppearancePanel(
                  appConfig: config,
                  presets: widget.presets,
                  localizationBundles: widget.localizationBundles,
                  busy: settingsBusy,
                  onApply: applySettingsValues,
                  onCancel: cancelSettingsChanges,
                  onResetGroup: resetSettingsGroup,
                ),
                _ServerPanel(
                  appConfig: config,
                  session: widget.accountSession,
                  serverConfigSync: widget.serverConfigSync,
                  busy: settingsBusy,
                  onApply: applySettingsValues,
                ),
              ],
            ),
          ),
        );
        final storageStrip = _formWidth(
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacing.medium,
              vertical: tokens.spacing.extraSmall,
            ),
            // A `Wrap` instead of a `Row` with `Expanded`: the revision
            // hash has no break opportunities and used to squeeze the
            // storage label to a one-character-wide column on a phone.
            // Each line now takes its natural width, the revision moves to
            // its own run when it does not fit, and `spaceBetween` still
            // pushes it to the right on a desktop row (SPEC §16.4 no
            // clipping on narrow screens).
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: tokens.spacing.medium,
              runSpacing: tokens.spacing.extraSmall,
              children: <Widget>[
                // The storage id and revision token are read-only
                // technical values; a user reporting a configuration
                // problem must be able to copy them.
                SelectionArea(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: tokens.spacing.medium,
                    runSpacing: tokens.spacing.extraSmall,
                    children: <Widget>[
                      Text(
                        l10n.settingsStorage(config.storageLabel),
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        l10n.settingsRevision(controller.revision),
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                // The aiset tree-level view commands sit above the tree so
                // they stay reachable while its toolbar/rows scroll
                // (SPEC §16.4; the aiset-owned toolbar gap is recorded in
                // `local_aiset_bug_report2.md`). Compact styling keeps the
                // pair on one run even on a 320 px phone, so the strip does
                // not push the tree out of a short viewport.
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: tokens.spacing.small,
                  runSpacing: tokens.spacing.extraSmall,
                  children: <Widget>[
                    TextButton(
                      key: const Key('settings-collapse-all'),
                      style: _treeCommandStyle,
                      onPressed: _collapseAll,
                      child: Text(l10n.settingsCollapseAll),
                    ),
                    TextButton(
                      key: const Key('settings-expand-all'),
                      style: _treeCommandStyle,
                      onPressed: _expandAll,
                      child: Text(l10n.settingsExpandAll),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        final editor = AisetEditor(
          key: const Key('settings-editor'),
          controller: controller.editor,
        );
        final compact =
            MediaQuery.sizeOf(context).width < tokens.layout.mediumMinWidth ||
            constraints.maxHeight < 360;
        if (compact) {
          // On a phone the page itself scrolls. The expanded appearance card
          // therefore grows to its full height and is never clipped; the tree
          // keeps a usable fixed-height viewport below it (SPEC §16.4
          // scrolling when space is short).
          final treeHeight = math.max(240.0, constraints.maxHeight * 0.5);
          return Scrollbar(
            controller: _pageScroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _pageScroll,
              child: Column(
                children: <Widget>[
                  header,
                  storageStrip,
                  const Divider(height: 1),
                  SizedBox(height: treeHeight, child: editor),
                  ?widget.footer,
                ],
              ),
            ),
          );
        }
        // Desktop/tablet: the cards keep a bounded strip so the tree stays on
        // screen; an oversized card scrolls inside the strip.
        final headerMax = math.max(0.0, constraints.maxHeight - 240);
        return Column(
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: headerMax),
              child: Scrollbar(
                controller: _headerScroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _headerScroll,
                  child: header,
                ),
              ),
            ),
            storageStrip,
            const Divider(height: 1),
            Expanded(child: editor),
            ?widget.footer,
          ],
        );
      },
    );
  }
}

/// One locally edited external MCP server row.
///
/// Only [address] and [token] are exposed by the UI; [name], [enabled] and
/// [functions] are carried through unchanged so a save round-trips the server
/// object instead of resetting those server-side fields.
final class _ServerMcpDraft {
  _ServerMcpDraft({
    this.name = '',
    this.address = '',
    this.token = '',
    this.timeout = '',
    this.enabled = true,
    List<String>? functions,
  }) : functions = functions ?? <String>[];

  /// Server reference id; empty for a new row (derived from the address).
  String name;

  /// Full Streamable HTTP URL, `scheme://host[:port][/path]`.
  String address;

  /// Auth key/token; `"..."` means "keep the stored secret".
  String token;

  /// Request timeout in seconds as typed; empty means the server default.
  String timeout;

  /// Whether the server is used at all.
  bool enabled;

  /// Per-server tool allow-list; empty means every exposed tool.
  final List<String> functions;
}

/// The merged "Server configuration" section: address, account actions, the
/// external MCP server list, and upload/reset actions.
///
/// The address writes `/server/endpoint` through the shared apply pipeline. The
/// token line and the register/get/refresh actions follow [AccountSession] live;
/// the token is shown only as a fixed mask and is never logged. MCP rows are
/// local drafts until "Upload settings to server" writes the whole content and
/// replaces them with the server's normalized response.
class _ServerPanel extends StatefulWidget {
  const _ServerPanel({
    required this.appConfig,
    required this.session,
    required this.serverConfigSync,
    required this.busy,
    required this.onApply,
    this.initiallyExpanded,
    this.onEnterRecoveryKey,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// Account session that drives the token and action states; `null` keeps the
  /// address field and hides the account actions.
  final AccountSession? session;

  /// The syncer behind upload/reset; `null` disables both actions.
  final ServerConfigSync? serverConfigSync;

  /// Whether an address apply is in flight.
  final bool busy;

  /// Stages and applies `/server/endpoint`.
  final Future<void> Function(Map<String, Object?> values) onApply;

  /// Whether the card starts open; `null` uses the adaptive default.
  final bool? initiallyExpanded;

  /// Opens the recovery-key entry flow from the registration dialog; `null`
  /// renders the link as plain text.
  final VoidCallback? onEnterRecoveryKey;

  @override
  State<_ServerPanel> createState() => _ServerPanelState();
}

class _ServerPanelState extends State<_ServerPanel> {
  late List<_ServerMcpDraft> _drafts;

  late final TextEditingController _voice;
  final FocusNode _voiceFocus = FocusNode();

  /// Last config value applied to the field, so rebuilds do not erase edits.
  String? _lastVoiceValue;

  /// Text already submitted, so Enter plus focus loss does not save twice.
  String? _committedVoice;

  /// Serializes `server_config` saves so a voice commit and panel actions do
  /// not race on the shared branch.
  Future<void> _saveQueue = Future<void>.value();

  /// Number of queued or running writes; keeps [_working] true until drained.
  int _queuedWrites = 0;

  /// Whether an upload/reset exchange is in flight.
  bool _working = false;

  /// Whether an upload was attempted; empty addresses then show their error.
  bool _validationAttempted = false;

  /// Whether the MCP drafts differ from the last synced server response.
  bool _mcpDirty = false;

  /// Operator graph templates, or `null` when not loaded yet.
  List<GraphTemplate>? _templates;

  /// Selected template id, or `null` when none is selected.
  String? _selectedTemplateId;

  /// Whether the template list is being fetched.
  bool _templatesLoading = false;

  /// Failure detail of the last template load, or `null` when it succeeded.
  String? _templatesError;

  /// A server connection needs both a syncer and an authenticated token.
  bool get _connected =>
      widget.serverConfigSync != null && widget.session?.apiToken != null;

  /// MCP edits and the upload/reset actions require a live connection.
  bool get _canEdit => _connected && !widget.busy && !_working;

  @override
  void initState() {
    super.initState();
    _drafts = _draftsFrom(widget.appConfig.serverConfigContent);
    final voice = _selectionVoice(widget.appConfig.serverConfigContent);
    _lastVoiceValue = voice;
    _voice = TextEditingController(text: voice);
    _voiceFocus.addListener(_onVoiceFocusChanged);
  }

  @override
  void didUpdateWidget(_ServerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncVoiceFromConfig();
  }

  /// Applies the config value to the field only when it actually changed.
  void _syncVoiceFromConfig() {
    final value = _selectionVoice(widget.appConfig.serverConfigContent);
    if (value == _lastVoiceValue) return;
    _lastVoiceValue = value;
    _committedVoice = null;
    if (!_voiceFocus.hasFocus) _voice.text = value;
  }

  @override
  void dispose() {
    _voiceFocus.removeListener(_onVoiceFocusChanged);
    _voiceFocus.dispose();
    _voice.dispose();
    super.dispose();
  }

  /// Reads `selection.voice` from a `server_config` content map.
  static String _selectionVoice(Map<String, Object?> content) {
    final selection = content['selection'];
    if (selection is! Map) return '';
    final voice = selection['voice'];
    return voice is String ? voice : '';
  }

  /// Reads the `mcp.servers` drafts from a `server_config` content map.
  static List<_ServerMcpDraft> _draftsFrom(Map<String, Object?> content) {
    final mcp = content['mcp'];
    if (mcp is! Map) return <_ServerMcpDraft>[];
    final servers = mcp['servers'];
    if (servers is! List) return <_ServerMcpDraft>[];
    final drafts = <_ServerMcpDraft>[];
    for (final raw in servers) {
      if (raw is! Map) continue;
      final name = raw['name'];
      final address = raw['address'];
      final key = raw['key'];
      final timeout = raw['timeout'];
      final enabled = raw['enabled'];
      final functions = raw['functions'];
      drafts.add(
        _ServerMcpDraft(
          name: name is String ? name : '',
          address: address is String ? address : '',
          token: key is String ? key : '',
          timeout: switch (timeout) {
            final int value => '$value',
            final String value => value,
            _ => '',
          },
          enabled: enabled is bool ? enabled : true,
          functions: <String>[
            if (functions is List)
              for (final item in functions)
                if (item is String) item,
          ],
        ),
      );
    }
    return drafts;
  }

  /// Builds the `mcp.servers` array sent by an upload.
  ///
  /// New names come from the address host; explicit names are preserved. Every
  /// name is made unique in list order (`-2`, `-3`, …).
  List<Map<String, Object?>> _serverItems() {
    final used = <String>{};
    final items = <Map<String, Object?>>[];
    for (var index = 0; index < _drafts.length; index++) {
      final draft = _drafts[index];
      final explicit = draft.name.trim();
      final base = explicit.isNotEmpty
          ? explicit
          : _deriveName(draft.address, index);
      var name = base;
      var suffix = 2;
      while (!used.add(name)) {
        name = '$base-$suffix';
        suffix++;
      }
      final timeout = _parseTimeout(draft.timeout);
      items.add(<String, Object?>{
        'name': name,
        'address': draft.address.trim(),
        'key': draft.token,
        'enabled': draft.enabled,
        'functions': List<String>.of(draft.functions),
        'timeout': ?timeout,
      });
    }
    return items;
  }

  /// Whether [value] is an absolute http(s) URL with a host.
  static bool _isValidAddress(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  /// Server-side upper bound for one MCP request timeout, in seconds.
  static const int _maxMcpTimeoutSeconds = 3600;

  /// Width at which an MCP row fits address, token, timeout and remove in one.
  static const double _mcpRowOneLineMinWidth = 560;

  /// Fixed width of the timeout field; wide enough for localized labels.
  static const double _mcpTimeoutFieldWidth = 128;

  /// Parses an in-range timeout, or `null` when unset/invalid.
  static int? _parseTimeout(String value) {
    final seconds = int.tryParse(value.trim());
    return seconds != null && seconds >= 1 && seconds <= _maxMcpTimeoutSeconds
        ? seconds
        : null;
  }

  /// Returns the first upload-blocking problem, or `null` when all rows pass.
  String? _firstValidationProblem(AppLocalizations l10n) {
    for (final draft in _drafts) {
      if (!_isValidAddress(draft.address)) {
        return l10n.serverConfigMcpAddressInvalid;
      }
      if (draft.timeout.trim().isNotEmpty &&
          _parseTimeout(draft.timeout) == null) {
        return l10n.serverConfigMcpTimeoutInvalid;
      }
    }
    return null;
  }

  /// Derives a server name from the first DNS label of [address]'s host.
  static String _deriveName(String address, int index) {
    final host = Uri.tryParse(address.trim())?.host ?? '';
    final label = host.toLowerCase().split('.').first;
    final sanitized = label.replaceAll(RegExp(r'[^a-z0-9-]'), '');
    return sanitized.isEmpty ? 'mcp-$index' : sanitized;
  }

  void _markMcpDirty() {
    setState(() => _mcpDirty = true);
  }

  void _addDraft() {
    if (!_canEdit) return;
    _drafts.add(_ServerMcpDraft());
    _markMcpDirty();
  }

  void _removeDraft(int index) {
    if (!_canEdit || index < 0 || index >= _drafts.length) return;
    _drafts.removeAt(index);
    _markMcpDirty();
  }

  /// Runs [operation] after earlier queued writes and keeps the panel busy
  /// until the queue drains.
  Future<T> _enqueueWrite<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _queuedWrites++;
    if (mounted) {
      setState(() => _working = true);
    } else {
      _working = true;
    }
    _saveQueue = _saveQueue.then((_) async {
      try {
        completer.complete(await operation());
      } on Object catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      } finally {
        _queuedWrites--;
        if (mounted) {
          setState(() => _working = _queuedWrites > 0);
        } else {
          _working = _queuedWrites > 0;
        }
      }
    });
    return completer.future;
  }

  void _onVoiceFocusChanged() {
    if (!_voiceFocus.hasFocus) _commitVoice();
  }

  /// Queues a voice write when the field is submitted or loses focus.
  void _commitVoice() {
    if (!_connected || widget.busy) return;
    final text = _voice.text;
    if (text == _committedVoice) return;
    _committedVoice = text;
    unawaited(_commitVoiceQueued(text));
  }

  Future<void> _commitVoiceQueued(String text) async {
    try {
      final result = await _enqueueWrite<ServerConfigSyncResult?>(
        () => _saveVoice(text),
      );
      if (result == null) return;
      switch (result) {
        case ServerConfigSyncUploaded():
        case ServerConfigSyncAdopted():
          break;
        case ServerConfigSyncFailed():
        case ServerConfigSyncConflict():
        case ServerConfigSyncSkipped():
          // Allow another commit attempt after a failed, skipped or conflicting
          // save instead of keeping the field stuck on the old attempt.
          if (_committedVoice == text) _committedVoice = null;
      }
    } on Object {
      // _saveVoice reports its own failure; keep the queue alive.
      if (_committedVoice == text) _committedVoice = null;
    }
  }

  /// Writes `selection.voice` or removes it when [raw] is empty, keeping the
  /// other `selection` and content keys.
  Future<ServerConfigSyncResult?> _saveVoice(String raw) async {
    if (!mounted) return null;
    final sync = widget.serverConfigSync;
    if (sync == null) return null;
    final l10n = aiuiL10n(context);
    final voice = raw.trim();
    final content = widget.appConfig.serverConfigContent;
    final existingSelection = content['selection'];
    final selection = <String, Object?>{
      if (existingSelection is Map)
        for (final entry in existingSelection.entries)
          '${entry.key}': entry.value,
    };
    if (voice.isEmpty) {
      if (!selection.containsKey('voice')) return null;
      selection.remove('voice');
    } else {
      if (selection['voice'] == voice) return null;
      selection['voice'] = voice;
    }
    final result = await sync.save(<String, Object?>{
      ...content,
      'selection': selection,
    });
    if (!mounted) return result;
    switch (result) {
      case ServerConfigSyncUploaded():
      case ServerConfigSyncAdopted():
        break;
      case ServerConfigSyncFailed(:final error, :final message):
        final detail = error?.message ?? message;
        _showMessage('${l10n.serverConfigUploadFailed} $detail');
      case ServerConfigSyncConflict():
      case ServerConfigSyncSkipped():
        _showMessage(l10n.serverRecognitionEnableNotSaved);
    }
    return result;
  }

  /// Uploads the whole `server_config` content with the edited servers.
  Future<void> _upload() async {
    final sync = widget.serverConfigSync;
    if (sync == null || !_canEdit) return;
    final l10n = aiuiL10n(context);
    setState(() => _validationAttempted = true);
    final problem = _firstValidationProblem(l10n);
    if (problem != null) {
      _showMessage(problem);
      return;
    }
    final result = await _enqueueWrite(() {
      final content = Map<String, Object?>.from(
        widget.appConfig.serverConfigContent,
      );
      content['mcp'] = <String, Object?>{'servers': _serverItems()};
      return sync.saveAndRefresh(content);
    });
    if (!mounted) return;
    switch (result) {
      case ServerConfigSyncAdopted adopted:
        setState(() {
          _drafts = _draftsFrom(adopted.config);
          _mcpDirty = false;
        });
        _showMessage(l10n.serverConfigUploaded);
      case ServerConfigSyncFailed failed:
        final detail = failed.error?.message ?? failed.message;
        _showMessage('${l10n.serverConfigUploadFailed} $detail');
      case ServerConfigSyncConflict _:
      case ServerConfigSyncSkipped _:
      case ServerConfigSyncUploaded _:
        // A conflict is presented by the shell; a skip changes nothing.
        break;
    }
  }

  /// Confirms, then deletes the server user layer and adopts the default.
  Future<void> _reset() async {
    final sync = widget.serverConfigSync;
    if (sync == null || !_canEdit) return;
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-server-config-reset-confirm'),
        title: Text(l10n.serverConfigResetConfirmTitle),
        content: Text(l10n.serverConfigResetConfirmBody),
        actions: <Widget>[
          TextButton(
            key: const Key('settings-server-config-reset-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.serverConfigResetConfirmCancel),
          ),
          FilledButton(
            key: const Key('settings-server-config-reset-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.serverConfigResetConfirmApply),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final result = await _enqueueWrite(sync.reset);
    if (!mounted) return;
    switch (result) {
      case ServerConfigSyncAdopted adopted:
        setState(() {
          _drafts = _draftsFrom(adopted.config);
          _mcpDirty = false;
        });
        _showMessage(l10n.serverConfigResetDone);
      case ServerConfigSyncFailed failed:
        final detail = failed.error?.message ?? failed.message;
        _showMessage('${l10n.serverConfigUploadFailed} $detail');
      case ServerConfigSyncConflict _:
      case ServerConfigSyncSkipped _:
      case ServerConfigSyncUploaded _:
        break;
    }
  }

  /// Loads the operator graph templates for the picker.
  ///
  /// Called lazily on the first expand and by the retry action; a prior
  /// selection is kept when its id is still offered.
  Future<void> _loadTemplates() async {
    final sync = widget.serverConfigSync;
    if (sync == null || _templatesLoading) return;
    final l10n = aiuiL10n(context);
    setState(() {
      _templatesLoading = true;
      _templatesError = null;
    });
    try {
      final templates = await sync.fetchGraphTemplates();
      if (!mounted) return;
      setState(() {
        _templatesLoading = false;
        _templates = templates;
        final previous = _selectedTemplateId;
        final keepPrevious =
            previous != null && templates.any((t) => t.id == previous);
        _selectedTemplateId = keepPrevious
            ? previous
            : (templates.isEmpty ? null : templates.first.id);
      });
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      setState(() {
        _templatesLoading = false;
        _templatesError = error.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _templatesLoading = false;
        _templatesError = l10n.serverConfigTemplateLoadFailed;
      });
    }
  }

  /// The currently selected template, or `null` when none is selected.
  GraphTemplate? get _selectedTemplate {
    final id = _selectedTemplateId;
    if (id == null) return null;
    for (final template in _templates ?? const <GraphTemplate>[]) {
      if (template.id == id) return template;
    }
    return null;
  }

  /// Confirms, then applies the selected graph template and adopts the result.
  Future<void> _applyTemplate() async {
    final sync = widget.serverConfigSync;
    final id = _selectedTemplateId;
    if (sync == null || id == null || !_canEdit) return;
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-server-config-template-confirm'),
        title: Text(l10n.serverConfigTemplateConfirmTitle),
        content: Text(l10n.serverConfigTemplateConfirmBody),
        actions: <Widget>[
          TextButton(
            key: const Key('settings-server-config-template-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.serverConfigTemplateConfirmCancel),
          ),
          FilledButton(
            key: const Key('settings-server-config-template-confirm-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.serverConfigTemplateConfirmApply),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final result = await _enqueueWrite(() => sync.applyTemplate(id));
    if (!mounted) return;
    switch (result) {
      case ServerConfigSyncAdopted adopted:
        setState(() {
          _drafts = _draftsFrom(adopted.config);
          _mcpDirty = false;
        });
        _showMessage(l10n.serverConfigTemplateDone);
      case ServerConfigSyncFailed failed:
        final detail = failed.error?.message ?? failed.message;
        _showMessage('${l10n.serverConfigUploadFailed} $detail');
      case ServerConfigSyncConflict _:
      case ServerConfigSyncSkipped _:
      case ServerConfigSyncUploaded _:
        break;
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _openRegistration(
    BuildContext context,
    AccountSession session,
  ) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RegistrationDialog(
      session: session,
      onClose: () => Navigator.of(dialogContext).pop(),
      onEnterRecoveryKey: widget.onEnterRecoveryKey,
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

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final session = widget.session;
    final connected = _connected;
    final canEdit = _canEdit;
    return ExpansionTile(
      key: const Key('settings-server'),
      initiallyExpanded: widget.initiallyExpanded ?? false,
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.settingsServerConfigTitle)),
          HelpButton(
            title: l10n.settingsServerConfigHelpTitle,
            body: l10n.settingsServerConfigHelpBody,
          ),
        ],
      ),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        _EndpointField(
          fieldKey: const Key('settings-server-address'),
          label: l10n.serverSettingsAddress,
          value: widget.appConfig.values.serverEndpoint ?? '',
          busy: widget.busy,
          onChanged: (value) =>
              widget.onApply(<String, Object?>{'/server/endpoint': value}),
        ),
        if (session != null)
          ListenableBuilder(
            listenable: session,
            builder: (context, _) => _ServerAccountActions(
              session: session,
              onRegister: () => _openRegistration(context, session),
            ),
          ),
        SizedBox(height: tokens.spacing.medium),
        if (!connected) ...<Widget>[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              l10n.settingsServerConfigNotConnected,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(height: tokens.spacing.small),
        ],
        ExpansionTile(
          key: const Key('settings-server-config-mcp'),
          tilePadding: EdgeInsets.zero,
          title: Row(
            children: <Widget>[
              Expanded(child: Text(l10n.serverConfigMcpSection)),
              HelpButton(
                title: l10n.serverConfigMcpSection,
                body: l10n.serverConfigMcpSectionHelp,
              ),
            ],
          ),
          // Top inset clears the floating label of the first field, which is
          // otherwise clipped by the zero-padding section header.
          childrenPadding: EdgeInsets.only(top: tokens.spacing.small),
          children: <Widget>[
            if (_drafts.isEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  l10n.serverConfigMcpEmpty,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              for (var index = 0; index < _drafts.length; index++)
                _mcpRow(context, index, canEdit),
            SizedBox(height: tokens.spacing.small),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('settings-server-config-mcp-add'),
                onPressed: canEdit ? _addDraft : null,
                icon: const Icon(Icons.add),
                label: Text(l10n.serverConfigMcpAdd),
              ),
            ),
          ],
        ),
        SizedBox(height: tokens.spacing.medium),
        ExpansionTile(
          key: const Key('settings-server-config-templates'),
          tilePadding: EdgeInsets.zero,
          title: Row(
            children: <Widget>[
              Expanded(child: Text(l10n.serverConfigModelSettings)),
              HelpButton(
                title: l10n.serverConfigModelSettings,
                body: l10n.serverConfigModelSettingsHelp,
              ),
            ],
          ),
          childrenPadding: EdgeInsets.only(top: tokens.spacing.small),
          onExpansionChanged: (expanded) {
            if (expanded && _templates == null && !_templatesLoading) {
              unawaited(_loadTemplates());
            }
          },
          children: <Widget>[
            TextField(
              key: const Key('settings-server-config-voice'),
              controller: _voice,
              focusNode: _voiceFocus,
              enabled: canEdit,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _commitVoice(),
              decoration: InputDecoration(
                labelText: l10n.settingsModelVoice,
                isDense: true,
              ),
            ),
            SizedBox(height: tokens.spacing.medium),
            ..._templatePicker(context, canEdit),
          ],
        ),
        SizedBox(height: tokens.spacing.medium),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('settings-server-config-upload'),
            onPressed: (canEdit && _mcpDirty)
                ? () => unawaited(_upload())
                : null,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(l10n.serverConfigUpload),
          ),
        ),
        SizedBox(height: tokens.spacing.small),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('settings-server-config-reset'),
            onPressed: canEdit ? () => unawaited(_reset()) : null,
            icon: const Icon(Icons.restart_alt),
            label: Text(l10n.serverConfigReset),
          ),
        ),
      ],
    );
  }

  /// The graph-template picker body: load status, dropdown, description and
  /// the apply action.
  List<Widget> _templatePicker(BuildContext context, bool canEdit) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    if (_templatesLoading) {
      return <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(vertical: tokens.spacing.small),
          child: const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ];
    }
    if (_templatesError != null) {
      return <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l10n.serverConfigTemplateLoadFailed,
            style: textTheme.bodySmall,
          ),
        ),
        SizedBox(height: tokens.spacing.small),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            key: const Key('settings-server-config-template-retry'),
            onPressed: () => unawaited(_loadTemplates()),
            child: Text(l10n.accountRetry),
          ),
        ),
      ];
    }
    final templates = _templates;
    if (templates == null) return const <Widget>[];
    if (templates.isEmpty) {
      return <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l10n.serverConfigTemplateEmpty,
            style: textTheme.bodySmall,
          ),
        ),
      ];
    }
    final selected = _selectedTemplate;
    return <Widget>[
      DropdownButtonFormField<String>(
        key: const Key('settings-server-config-template-select'),
        initialValue: selected?.id,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: l10n.serverConfigTemplateLabel,
          isDense: true,
        ),
        items: <DropdownMenuItem<String>>[
          for (final template in templates)
            DropdownMenuItem<String>(
              value: template.id,
              child: Text(
                template.id,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: !canEdit
            ? null
            : (value) {
                if (value != null) {
                  setState(() => _selectedTemplateId = value);
                }
              },
      ),
      if (selected != null) ...<Widget>[
        SizedBox(height: tokens.spacing.small),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            selected.description,
            key: const Key('settings-server-config-template-description'),
            style: textTheme.bodyMedium,
          ),
        ),
      ],
      SizedBox(height: tokens.spacing.small),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const Key('settings-server-config-template-apply'),
          onPressed: canEdit && selected != null
              ? () => unawaited(_applyTemplate())
              : null,
          icon: const Icon(Icons.playlist_add_check),
          label: Text(l10n.serverConfigTemplateSelect),
        ),
      ),
    ];
  }

  /// One MCP draft row: full-URL address, token, timeout, and remove.
  ///
  /// Wide rows place all four controls on one line; narrow rows keep the
  /// address full-width and stack the remaining controls below it.
  Widget _mcpRow(BuildContext context, int index, bool canEdit) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final draft = _drafts[index];
    // An empty address is only flagged after an upload was attempted, so a
    // freshly added row is not pre-marked as an error.
    final showAddressError =
        !_isValidAddress(draft.address) &&
        (draft.address.trim().isNotEmpty || _validationAttempted);
    final timeoutInvalid =
        draft.timeout.trim().isNotEmpty && _parseTimeout(draft.timeout) == null;
    final addressField = TextFormField(
      key: Key('settings-server-config-mcp-address-$index'),
      initialValue: draft.address,
      enabled: canEdit,
      keyboardType: TextInputType.url,
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (value) {
        draft.address = value;
        _markMcpDirty();
      },
      decoration: InputDecoration(
        labelText: l10n.serverConfigMcpAddress,
        hintText: l10n.serverConfigMcpAddressHint,
        errorText: showAddressError ? l10n.serverConfigMcpAddressInvalid : null,
        contentPadding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
        isDense: true,
      ),
    );
    final tokenField = TextFormField(
      key: Key('settings-server-config-mcp-token-$index'),
      initialValue: draft.token,
      enabled: canEdit,
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (value) {
        draft.token = value;
        _markMcpDirty();
      },
      decoration: InputDecoration(
        labelText: l10n.serverConfigMcpToken,
        hintText: l10n.serverConfigMcpTokenHint,
        helperMaxLines: 2,
        contentPadding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
        isDense: true,
      ),
    );
    final timeoutField = TextFormField(
      key: Key('settings-server-config-mcp-timeout-$index'),
      initialValue: draft.timeout,
      enabled: canEdit,
      keyboardType: TextInputType.number,
      onChanged: (value) {
        draft.timeout = value;
        _markMcpDirty();
      },
      decoration: InputDecoration(
        labelText: l10n.serverConfigMcpTimeout,
        hintText: l10n.serverConfigMcpTimeoutHint,
        errorText: timeoutInvalid ? l10n.serverConfigMcpTimeoutInvalid : null,
        contentPadding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
        isDense: true,
      ),
    );
    final removeButton = IconButton(
      key: Key('settings-server-config-mcp-remove-$index'),
      tooltip: l10n.serverConfigMcpRemove,
      icon: const Icon(Icons.delete_outline),
      onPressed: canEdit ? () => _removeDraft(index) : null,
    );
    return Padding(
      // The draft identity key recreates the fields when an upload replaces the
      // list with the server response (a stable index key would keep stale text).
      key: ObjectKey(draft),
      padding: EdgeInsets.only(bottom: tokens.spacing.small),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= _mcpRowOneLineMinWidth) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 3, child: addressField),
                SizedBox(width: tokens.spacing.small),
                Expanded(flex: 2, child: tokenField),
                SizedBox(width: tokens.spacing.small),
                SizedBox(width: _mcpTimeoutFieldWidth, child: timeoutField),
                removeButton,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              addressField,
              SizedBox(height: tokens.spacing.extraSmall),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: tokenField),
                  SizedBox(width: tokens.spacing.small),
                  SizedBox(width: _mcpTimeoutFieldWidth, child: timeoutField),
                  removeButton,
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// What the user chose in a server-config conflict.
enum ServerConfigConflictChoice { useDevice, useServer }

/// Asks which side to keep after both the device and the server changed.
///
/// The help button carries the detail (both revisions and what each choice
/// does). Cancelling keeps the conflict unresolved.
class ServerConfigConflictDialog extends StatelessWidget {
  /// Creates the dialog for [conflict].
  const ServerConfigConflictDialog({super.key, required this.conflict});

  /// The conflict returned by [ServerConfigSync].
  final ServerConfigSyncConflict conflict;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final deviceRevision =
        conflict.local.revision ?? l10n.serverConfigConflictNoRevision;
    return AlertDialog(
      key: const Key('server-config-conflict'),
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.serverConfigConflictTitle)),
          HelpButton(
            title: l10n.serverConfigConflictHelpTitle,
            body: l10n.serverConfigConflictHelpBody(
              deviceRevision,
              conflict.server.revision,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Text(l10n.serverConfigConflictBody),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('server-config-conflict-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        OutlinedButton(
          key: const Key('server-config-conflict-use-server'),
          onPressed: () =>
              Navigator.of(context).pop(ServerConfigConflictChoice.useServer),
          child: Text(l10n.serverConfigConflictUseServer),
        ),
        FilledButton(
          key: const Key('server-config-conflict-use-device'),
          onPressed: () =>
              Navigator.of(context).pop(ServerConfigConflictChoice.useDevice),
          child: Text(l10n.serverConfigConflictUseDevice),
        ),
      ],
    );
  }
}

/// Shows [ServerConfigConflictDialog] and returns the user's choice.
Future<ServerConfigConflictChoice?> showServerConfigConflictDialog(
  BuildContext context,
  ServerConfigSyncConflict conflict,
) => showDialog<ServerConfigConflictChoice>(
  context: context,
  builder: (dialogContext) => ServerConfigConflictDialog(conflict: conflict),
);

/// Token state plus register / get-token / refresh-token actions.
class _ServerAccountActions extends StatelessWidget {
  const _ServerAccountActions({
    required this.session,
    required this.onRegister,
  });

  /// Account session whose state selects the actions.
  final AccountSession session;

  /// Opens the e-mail registration dialog.
  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    final token = session.apiToken;
    final busy = session.busy;
    // A held token can always be refreshed; a configured key without a token
    // can be exchanged for one; an unregistered key is registered by e-mail.
    final showRegister = session.state == AccountState.unregistered;
    final showRefresh = token != null;
    final showGetToken = token == null && session.hasRecoveryKey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(height: tokens.spacing.small),
        Row(
          children: <Widget>[
            Text(
              '${l10n.serverSettingsToken}: ',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (token != null) ...<Widget>[
              Text(
                '••••••••',
                key: const Key('settings-server-token-mask'),
                style: theme.textTheme.bodyMedium,
              ),
              IconButton(
                key: const Key('settings-server-copy-token'),
                tooltip: l10n.serverSettingsToken,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_outlined, size: 18),
                onPressed: () => unawaited(_copyToken(context, token)),
              ),
            ] else
              Text(
                l10n.serverSettingsNoToken,
                key: const Key('settings-server-no-token'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        if (showRegister || showRefresh || showGetToken) ...<Widget>[
          SizedBox(height: tokens.spacing.small),
          _EqualWidthActions(
            children: <Widget>[
              if (showRegister)
                OutlinedButton.icon(
                  key: const Key('settings-server-register'),
                  onPressed: busy ? null : onRegister,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: Text(l10n.serverRegisterAction),
                ),
              if (showGetToken)
                OutlinedButton.icon(
                  key: const Key('settings-server-get-token'),
                  onPressed: busy ? null : () => unawaited(session.login()),
                  icon: const Icon(Icons.key_outlined),
                  label: Text(l10n.serverSettingsGetToken),
                ),
              if (showRefresh)
                OutlinedButton.icon(
                  key: const Key('settings-server-refresh-token'),
                  onPressed: busy ? null : () => unawaited(session.refresh()),
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.serverSettingsRefreshToken),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Copies [token] to the clipboard without logging it.
  static Future<void> _copyToken(BuildContext context, String token) async {
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: token));
      copied = true;
    } on Object {
      copied = false;
    }
    if (!context.mounted) return;
    final l10n = aiuiL10n(context);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          copied ? l10n.accountCopied : l10n.accountCopyUnavailable,
        ),
      ),
    );
  }
}

/// A URL text field applied on Enter or focus loss.
///
/// An equal value is ignored; range/format validation stays in the common
/// `AppConfig` pipeline, so a malformed endpoint surfaces the standard
/// "change was not stored" message.
class _EndpointField extends StatefulWidget {
  const _EndpointField({
    required this.fieldKey,
    required this.label,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;
  final String value;
  final bool busy;
  final ValueChanged<String> onChanged;

  @override
  State<_EndpointField> createState() => _EndpointFieldState();
}

class _EndpointFieldState extends State<_EndpointField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );
  final FocusNode _focus = FocusNode();

  /// Text already submitted, so focus loss after Enter does not apply twice.
  String? _submitted;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_EndpointField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value) return;
    _submitted = null;
    if (!_focus.hasFocus) _controller.text = widget.value;
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) _commit();
  }

  void _commit() {
    final text = _controller.text.trim();
    if (text == _submitted) return;
    if (text == widget.value) {
      _controller.text = widget.value;
      return;
    }
    _submitted = text;
    widget.onChanged(text);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: widget.fieldKey,
      controller: _controller,
      focusNode: _focus,
      enabled: !widget.busy,
      keyboardType: TextInputType.url,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: widget.label, isDense: true),
      onSubmitted: (_) => _commit(),
    );
  }
}

/// The "Sound" first-level settings section over the `audio` device ids and
/// the VAD pause durations.
///
/// It embeds the same [SoundConfigView] the recording panel opens in a dialog,
/// so both entry points offer identical device lists and tests, and adds the
/// `audio.vad` pause fields below it through the same apply pipeline.
class _SoundPanel extends StatelessWidget {
  const _SoundPanel({
    required this.appConfig,
    required this.backend,
    required this.microphoneFrames,
    required this.busy,
    required this.showVad,
    required this.onApply,
    this.initiallyExpanded,
  });

  final AppConfigRuntime appConfig;
  final PlatformAudioBackend backend;
  final Stream<CaptureAudioFrame>? microphoneFrames;
  final bool busy;
  final bool showVad;
  final Future<void> Function(Map<String, Object?> values) onApply;
  final bool? initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return ExpansionTile(
      key: const Key('settings-sound'),
      initiallyExpanded: initiallyExpanded ?? false,
      title: Text(l10n.settingsSoundTitle),
      tilePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        tokens.spacing.medium,
        tokens.spacing.small,
        tokens.spacing.medium,
        tokens.spacing.medium,
      ),
      children: <Widget>[
        SoundConfigView(
          backend: backend,
          appConfig: appConfig,
          onApply: onApply,
          liveFrames: microphoneFrames,
        ),
        if (showVad) ...<Widget>[
          SizedBox(height: tokens.spacing.medium),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.settingsVadTitle,
                  key: const Key('settings-vad-title'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              HelpButton(
                key: const Key('settings-vad-help'),
                title: l10n.settingsVadHelpTitle,
                body: l10n.settingsVadHelpBody,
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.small),
          _SettingField(
            label: l10n.settingsVadMinSpeech,
            control: _IntField(
              fieldKey: const Key('settings-vad-min-speech'),
              value: appConfig.values.vadMinSpeechMs,
              busy: busy,
              onChanged: (value) =>
                  onApply(<String, Object?>{'/audio/vad/min_speech_ms': value}),
            ),
          ),
          _SettingField(
            label: l10n.settingsVadSilence,
            control: _IntField(
              fieldKey: const Key('settings-vad-silence'),
              value: appConfig.values.vadSilenceMs,
              busy: busy,
              onChanged: (value) =>
                  onApply(<String, Object?>{'/audio/vad/silence_ms': value}),
            ),
          ),
        ],
      ],
    );
  }
}

/// The compact appearance/language panel over the `ui` branch.
class _AppearancePanel extends StatelessWidget {
  const _AppearancePanel({
    required this.appConfig,
    required this.presets,
    required this.localizationBundles,
    required this.busy,
    required this.onApply,
    required this.onCancel,
    required this.onResetGroup,
    this.initiallyExpanded,
  });

  final AppConfigRuntime appConfig;
  final List<ThemePreset> presets;
  final List<ArbBundle> localizationBundles;
  final bool busy;
  final Future<void> Function(Map<String, Object?> values) onApply;
  final VoidCallback onCancel;
  final Future<void> Function(String path) onResetGroup;

  /// Whether the card starts open; `null` uses the adaptive default (open on
  /// desktop/tablet, collapsed on a phone).
  final bool? initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final locale = Localizations.localeOf(context);
    final tokens = AiuiTokens.of(context);
    final values = appConfig.values;
    final catalog = PluginLocalizationCatalog(localizationBundles);
    final presetItems = <DropdownMenuItem<String>>[
      DropdownMenuItem<String>(
        value: 'default',
        child: Text(
          l10n.settingsPresetDefault,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      for (final preset in presets)
        DropdownMenuItem<String>(
          value: preset.id,
          child: Text(
            localizedThemePresetName(l10n, preset, catalog, locale),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
    return Theme(
      data: Theme.of(context),
      child: ExpansionTile(
        key: const Key('settings-appearance'),
        // Every settings section starts collapsed so the page opens with a
        // compact overview; each opens on demand.
        initiallyExpanded: initiallyExpanded ?? false,
        title: Row(
          children: <Widget>[
            Expanded(child: Text(l10n.settingsAppearanceTitle)),
            HelpButton(
              title: l10n.settingsHelpAppearance,
              body: l10n.settingsHelpAppearanceBody,
            ),
          ],
        ),
        tilePadding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.medium,
          vertical: tokens.spacing.small,
        ),
        childrenPadding: EdgeInsets.fromLTRB(
          tokens.spacing.medium,
          tokens.spacing.small,
          tokens.spacing.medium,
          tokens.spacing.medium,
        ),
        children: <Widget>[
          // The four primary appearance choices share one compact grid: a
          // label above a same-height control, so the controls line up on a
          // desktop and reflow to two or one column on a phone instead of
          // leaving ragged label-to-value gaps (SPEC §16.4 adaptivity).
          _AppearanceGrid(
            children: <Widget>[
              _PresetDropdown(
                label: l10n.settingsThemePreset,
                appConfig: appConfig,
                busy: busy,
                onApply: onApply,
                presetItems: presetItems,
              ),
              _DropdownRow<String>(
                keyValue: const Key('settings-theme-mode'),
                label: l10n.settingsThemeMode,
                value: values.uiThemeMode,
                busy: busy,
                items: <String, String>{
                  'system': l10n.themeModeSystem,
                  'light': l10n.themeModeLight,
                  'dark': l10n.themeModeDark,
                },
                onChanged: (value) =>
                    onApply(<String, Object?>{'/ui/theme_mode': value}),
              ),
              _DropdownRow<String>(
                keyValue: const Key('settings-density'),
                label: l10n.settingsDensity,
                value: values.uiDensity,
                busy: busy,
                items: <String, String>{
                  'comfortable': l10n.densityComfortable,
                  'standard': l10n.densityStandard,
                  'compact': l10n.densityCompact,
                },
                onChanged: (value) =>
                    onApply(<String, Object?>{'/ui/density': value}),
              ),
              _LanguageDropdown(
                label: l10n.settingsLanguage,
                appConfig: appConfig,
                busy: busy,
                onApply: onApply,
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.medium),
          // The central working-area width lives in the `ui.layout` group of
          // the tree under `ui`; the tree starts collapsed, so surfacing the
          // two knobs here keeps them discoverable (SPEC §16.4).
          _AppearanceGrid(
            maxColumns: 2,
            children: <Widget>[
              _SettingField(
                label: l10n.settingsWorkingAreaWidth,
                control: _IntField(
                  fieldKey: const Key('settings-width-percent'),
                  value: values.uiLayout['width_percent'] is int
                      ? values.uiLayout['width_percent']! as int
                      : 100,
                  busy: busy,
                  onChanged: (value) => onApply(<String, Object?>{
                    '/ui/layout/width_percent': value,
                  }),
                ),
              ),
              _SettingField(
                label: l10n.settingsWorkingAreaThreshold,
                control: _IntField(
                  fieldKey: const Key('settings-width-threshold'),
                  value: values.uiLayout['max_width_px'] is int
                      ? values.uiLayout['max_width_px']! as int
                      : 600,
                  busy: busy,
                  onChanged: (value) => onApply(<String, Object?>{
                    '/ui/layout/max_width_px': value,
                  }),
                ),
              ),
            ],
          ),
          if (tokens.lowContrastRoles.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: tokens.spacing.small),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.contrast,
                    size: tokens.spacing.large,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  SizedBox(width: tokens.spacing.small),
                  Expanded(
                    // Palette role ids are technical values worth copying
                    // when reporting a contrast problem.
                    child: SelectionArea(
                      child: Text(
                        l10n.settingsContrastWarning(
                          tokens.lowContrastRoles.join(', '),
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          _EqualWidthActions(
            children: <Widget>[
              OutlinedButton(
                key: const Key('settings-reset-appearance'),
                onPressed: busy ? null : () => onResetGroup(''),
                child: Text(l10n.settingsResetAppearance),
              ),
              OutlinedButton(
                key: const Key('settings-reset-theme'),
                onPressed: busy ? null : () => onResetGroup('theme'),
                child: Text(l10n.settingsResetThemeGroup),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => onResetGroup('layout'),
                child: Text(l10n.settingsResetLayoutGroup),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => onResetGroup('localization'),
                child: Text(l10n.settingsResetLocalizationGroup),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => onResetGroup('conversation'),
                child: Text(l10n.settingsResetConversationGroup),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.small),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('settings-cancel-appearance'),
              onPressed: busy ? null : onCancel,
              child: Text(l10n.settingsCancelChanges),
            ),
          ),
        ],
      ),
    );
  }
}

/// A responsive row of the appearance controls and model-preset buttons.
///
/// The controls are equal-width columns (four on a desktop form, two on a
/// tablet, one on a phone) with a shared run spacing, so the panel reads as a
/// tidy grid instead of a list of differently indented values (SPEC §16.4).
/// [maxColumns] caps the desktop count for sections with fewer cells.
class _AppearanceGrid extends StatelessWidget {
  const _AppearanceGrid({required this.children, this.maxColumns = 4});

  final List<Widget> children;
  final int maxColumns;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final fitted = width >= 720
            ? 4
            : width >= 420
            ? 2
            : 1;
        final columns = fitted < maxColumns ? fitted : maxColumns;
        final spacing = tokens.spacing.medium;
        final itemWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: tokens.spacing.medium,
          children: <Widget>[
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

/// One grid cell: a small label above its control.
///
/// The label may wrap to two lines for a longer translation; the control keeps
/// the same height in every cell so neighbouring cells share a baseline.
class _AppearanceField extends StatelessWidget {
  const _AppearanceField({required this.label, required this.control});

  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AiuiTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        SizedBox(height: tokens.spacing.extraSmall),
        control,
      ],
    );
  }
}

/// A bordered, same-height dropdown used by the appearance grid.
///
/// A plain [DropdownButton] has no field outline and its hit area grows with
/// the text; the fixed height and outline make the four controls line up and
/// keep a 44 px touch target. The [DropdownButton] itself stays the value
/// owner, so an external reset updates the shown value immediately.
class _CompactDropdown<T> extends StatelessWidget {
  const _CompactDropdown({
    this.keyValue,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final Key? keyValue;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 44,
      padding: EdgeInsets.symmetric(horizontal: tokens.spacing.small),
      decoration: BoxDecoration(
        border: Border.all(
          color: scheme.outline,
          width: tokens.geometry.borderWidth,
        ),
        borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: keyValue,
          value: value,
          items: items,
          onChanged: onChanged,
          isDense: true,
          isExpanded: true,
          borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
          icon: const Icon(Icons.expand_more, size: 20),
        ),
      ),
    );
  }
}

/// One appearance row: a label and its control.
///
/// Used by the two working-area integer fields. The label takes the free
/// width and the control keeps its fixed width, so both stacked fields share
/// one value column instead of starting at a different x per label. The label
/// wraps when a translation is long (SPEC §16.4 adaptivity).
class _SettingField extends StatelessWidget {
  const _SettingField({required this.label, required this.control});

  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: tokens.spacing.small),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label)),
          SizedBox(width: tokens.spacing.medium),
          control,
        ],
      ),
    );
  }
}

/// A compact integer field in the appearance panel.
///
/// Applies on Enter or when focus leaves; an equal value and unparsable text
/// are ignored. Range validation stays in the common AppConfig pipeline, so an
/// out-of-range value surfaces the standard "change was not stored" message.
class _IntField extends StatefulWidget {
  const _IntField({
    required this.fieldKey,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final Key fieldKey;
  final int value;
  final bool busy;
  final ValueChanged<int> onChanged;

  @override
  State<_IntField> createState() => _IntFieldState();
}

class _IntFieldState extends State<_IntField> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.value}',
  );
  final FocusNode _focus = FocusNode();

  /// Text already submitted, so focus loss after Enter does not apply twice.
  String? _submitted;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_IntField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value) return;
    _submitted = null;
    if (!_focus.hasFocus) _controller.text = '${widget.value}';
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) _commit();
  }

  void _commit() {
    final text = _controller.text.trim();
    if (text == _submitted) return;
    final parsed = int.tryParse(text);
    if (parsed == null || parsed == widget.value) {
      _controller.text = '${widget.value}';
      return;
    }
    _submitted = text;
    widget.onChanged(parsed);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      child: TextField(
        key: widget.fieldKey,
        controller: _controller,
        focusNode: _focus,
        enabled: !widget.busy,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.end,
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.digitsOnly,
        ],
        decoration: const InputDecoration(isDense: true),
        onSubmitted: (_) => _commit(),
      ),
    );
  }
}

class _PresetDropdown extends StatelessWidget {
  const _PresetDropdown({
    required this.label,
    required this.appConfig,
    required this.busy,
    required this.onApply,
    required this.presetItems,
  });

  final String label;
  final AppConfigRuntime appConfig;
  final bool busy;
  final Future<void> Function(Map<String, Object?> values) onApply;
  final List<DropdownMenuItem<String>> presetItems;

  @override
  Widget build(BuildContext context) {
    final current = appConfig.values.uiThemePreset;
    return _AppearanceField(
      label: label,
      control: _CompactDropdown<String>(
        keyValue: const Key('settings-theme-preset'),
        value: presetItems.any((item) => item.value == current)
            ? current
            : 'default',
        items: presetItems,
        onChanged: busy
            ? null
            : (value) {
                if (value == null) return;
                onApply(<String, Object?>{'/ui/theme_preset': value});
              },
      ),
    );
  }
}

class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    super.key,
    required this.keyValue,
    required this.label,
    required this.value,
    required this.busy,
    required this.items,
    required this.onChanged,
  });

  final Key keyValue;
  final String label;
  final T value;
  final bool busy;
  final Map<T, String> items;
  final Future<void> Function(T value) onChanged;

  @override
  Widget build(BuildContext context) {
    return _AppearanceField(
      label: label,
      control: _CompactDropdown<T>(
        keyValue: keyValue,
        value: items.containsKey(value) ? value : items.keys.first,
        items: <DropdownMenuItem<T>>[
          for (final entry in items.entries)
            DropdownMenuItem<T>(
              value: entry.key,
              child: Text(
                entry.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: busy
            ? null
            : (next) {
                if (next != null) onChanged(next);
              },
      ),
    );
  }
}

class _LanguageDropdown extends StatelessWidget {
  const _LanguageDropdown({
    required this.label,
    required this.appConfig,
    required this.busy,
    required this.onApply,
  });

  final String label;
  final AppConfigRuntime appConfig;
  final bool busy;
  final Future<void> Function(Map<String, Object?> values) onApply;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final manual = appConfig.values.uiLocalizationMode == 'manual'
        ? appConfig.values.uiSelectedLocale
        : null;
    final options = _languageOptions();
    // An imported unsupported manual locale must not violate DropdownButton's
    // "value must be one of the items" contract.
    final selected =
        manual != null &&
            options.any((locale) => locale.toLanguageTag() == manual)
        ? manual
        : 'system';
    return _AppearanceField(
      label: label,
      control: _CompactDropdown<String>(
        keyValue: const Key('settings-language'),
        value: selected,
        items: <DropdownMenuItem<String>>[
          DropdownMenuItem<String>(
            value: 'system',
            child: Text(
              l10n.settingsLanguageSystem,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (final locale in options)
            DropdownMenuItem<String>(
              value: locale.toLanguageTag(),
              child: Text(
                _autonym(locale),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: busy
            ? null
            : (next) {
                if (next == null) return;
                if (next == 'system') {
                  onApply(<String, Object?>{
                    '/ui/localization/mode': 'system',
                    '/ui/localization/selected_locale': null,
                  });
                } else {
                  onApply(<String, Object?>{
                    '/ui/localization/mode': 'manual',
                    '/ui/localization/selected_locale': next,
                  });
                }
              },
      ),
    );
  }

  /// Supported UI locales minus a bare language covered by a script variant.
  List<Locale> _languageOptions() {
    final supported = AppLocalizations.supportedLocales;
    final languagesWithScript = <String>{
      for (final locale in supported)
        if (locale.scriptCode != null) locale.languageCode,
    };
    return <Locale>[
      for (final locale in supported)
        if (locale.scriptCode != null ||
            !languagesWithScript.contains(locale.languageCode))
          locale,
    ];
  }

  String _autonym(Locale locale) => switch (locale.toLanguageTag()) {
    'en' => 'English',
    'ru' => 'Русский',
    'zh-Hans' => '中文（简体）',
    'yue' => '廣東話',
    _ => locale.toLanguageTag(),
  };
}
