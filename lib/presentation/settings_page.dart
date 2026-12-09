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

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/services.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../auth/account_session.dart';
import '../auth/recovery_key_store.dart';
import '../nodes/qwen/qwen_config.dart'
    show qwenDefaultModel, qwenDefaultRegion, qwenLiveModel;
import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';
import '../settings/settings_file_picker.dart';
import 'account/account_settings_section.dart';
import 'account/delete_all_section.dart';
import 'account/email_sent_dialog.dart';
import 'account/recovery_key_entry.dart';
import 'account/registration_dialog.dart';
import 'l10n/l10n.dart';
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
/// The level is session-only and is never persisted: the screen opens in
/// [basic] unless the host requests a specific [SettingsScreen.initialMode].
/// [advanced] adds the destructive and import/export actions; [full] is the
/// complete aiset tree editor and is entered only after an explicit risk
/// confirmation.
enum SettingsMode { basic, advanced, full }

/// Section ids used to force expansion states when the full mode is entered.
///
/// The screen keeps a set of currently expanded ids ([_SettingsScreenState]
/// state) instead of relying on each tile's own adaptive default: entering
/// `full` resets it to [_sectionAllSettings] so the tree editor opens while
/// the quick sections collapse.
const String _sectionAccount = 'account';
const String _sectionVoiceModel = 'voice-model';
const String _sectionAppearance = 'appearance';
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
    this.onDeleteAll,
    this.onSaveConfiguration,
    this.onLoadConfiguration,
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

  /// The disclosure level of this visit.
  ///
  /// Defaults to [SettingsMode.basic]; the shell opens [SettingsMode.advanced]
  /// from the server network-error action. The level is never persisted.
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
  /// The disclosure level of this visit; reset to [SettingsMode.basic] each
  /// time the screen is opened (the state is never persisted), except when the
  /// host requests an explicit [SettingsScreen.initialMode].
  late SettingsMode _mode = widget.initialMode;

  /// Section ids forced open in the current mode, or `null` for the adaptive
  /// default. Entering [SettingsMode.full] sets `{all-settings}` so the tree
  /// editor opens and the quick sections collapse.
  Set<String>? _expandedSections;

  /// Bumped on every mode change so the body (and its expansion tiles) remount
  /// with the new [_expandedSections], instead of keeping the previous state.
  int _expansionEpoch = 0;

  /// Switches the disclosure mode and the forced section state atomically.
  void _switchMode(SettingsMode mode, {Set<String>? expandedSections}) {
    setState(() {
      _mode = mode;
      _expandedSections = expandedSections;
      _expansionEpoch++;
    });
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
            mode: _mode,
            initiallyExpanded:
                _expandedSections?.contains(_sectionAccount) ?? true,
          );
    final onDeleteAll = widget.onDeleteAll;
    // The danger zone lives below the ordinary settings: the appearance header
    // keeps its viewport height, and the destructive action stays at the end of
    // the page where users expect it. It is hidden in the basic mode.
    final dangerSection = onDeleteAll == null
        ? null
        : _formWidth(
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: DeleteAllSettingsSection(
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
  /// dialog, and its own close action returns to it.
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

  /// The editor's dirty state at the previous notification.
  ///
  /// A transition to clean means the draft was discarded, so the refusal
  /// snackbar that describes it must disappear with it.
  bool _wasDirty = false;

  @override
  void initState() {
    super.initState();
    _bindController();
  }

  @override
  void didUpdateWidget(_CompactSettingsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.appConfig, widget.appConfig)) _bindController();
  }

  @override
  void dispose() {
    _controller?.editor.removeListener(_onChanged);
    super.dispose();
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

  @override
  AppConfigRuntime get settingsRuntime => widget.appConfig;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final l10n = aiuiL10n(context);
    final isAdvanced = widget.mode != SettingsMode.basic;
    final isFull = widget.mode == SettingsMode.full;
    final expanded = widget.expandedSections;
    bool? forced(String id) => expanded?.contains(id);
    final controller = settingsController;
    return Scrollbar(
      child: SingleChildScrollView(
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
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      key: const Key('settings-return-simple'),
                      onPressed: widget.onReturnSimple,
                      icon: const Icon(Icons.arrow_back),
                      label: Text(l10n.settingsReturnSimple),
                    ),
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
                      _VoiceModelPanel(
                        appConfig: widget.appConfig,
                        busy: settingsBusy,
                        onApply: applySettingsValues,
                        initiallyExpanded: forced(_sectionVoiceModel) ?? false,
                      ),
                      _AppearancePanel(
                        appConfig: widget.appConfig,
                        presets: widget.presets,
                        localizationBundles: widget.localizationBundles,
                        busy: settingsBusy,
                        onApply: applySettingsValues,
                        onCancel: cancelSettingsChanges,
                        onResetGroup: resetSettingsGroup,
                        initiallyExpanded:
                            forced(_sectionAppearance) ?? false,
                      ),
                      if (isAdvanced)
                        _ServerSettingsPanel(
                          appConfig: widget.appConfig,
                          session: widget.accountSession,
                          busy: settingsBusy,
                          onApply: applySettingsValues,
                          initiallyExpanded: expanded == null
                              ? (widget.expandServer ? true : null)
                              : forced(_sectionServer),
                          onEnterRecoveryKey: widget.onEnterRecoveryKey,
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
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      key: const Key('settings-advanced-mode'),
                      onPressed: widget.onAdvanced,
                      icon: const Icon(Icons.tune),
                      label: Text(l10n.settingsAdvancedMode),
                    ),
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
/// In the basic mode it is a plain, always-open panel without a collapse
/// control; the advanced and full modes render a normal [ExpansionTile] that
/// follows the shared section-expansion state. The panel header carries the
/// single "Account" title, so [AccountSettingsSection] paints only its content.
class _AccountPanel extends StatelessWidget {
  const _AccountPanel({
    required this.session,
    required this.store,
    required this.mode,
    required this.initiallyExpanded,
  });

  /// Account session shown and driven by the section.
  final AccountSession session;

  /// Recovery-key store used by the show/enter flows.
  final RecoveryKeyStore store;

  /// The disclosure level driving whether the panel can collapse.
  final SettingsMode mode;

  /// Whether the open panel starts expanded; basic mode ignores it.
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final content = AccountSettingsSection(session: session, store: store);
    return KeyedSubtree(
      key: const Key('settings-account'),
      child: mode == SettingsMode.basic
          // The basic mode must not offer a collapse control: a plain header
          // and the content, always open.
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing.medium,
                    vertical: tokens.spacing.small,
                  ),
                  child: Text(
                    l10n.accountSettingsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    tokens.spacing.medium,
                    0,
                    tokens.spacing.medium,
                    tokens.spacing.medium,
                  ),
                  child: content,
                ),
              ],
            )
          : ExpansionTile(
              initiallyExpanded: initiallyExpanded,
              title: Text(l10n.accountSettingsTitle),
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
              children: <Widget>[content],
            ),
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
    final treeHeight = math.max(
      320.0,
      MediaQuery.sizeOf(context).height * 0.5,
    );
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
    final tokens = AiuiTokens.of(context);
    return Wrap(
      spacing: tokens.spacing.small,
      runSpacing: tokens.spacing.extraSmall,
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
    final tokens = AiuiTokens.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: tokens.spacing.medium,
      runSpacing: tokens.spacing.extraSmall,
      children: <Widget>[
        OutlinedButton.icon(
          key: const Key('settings-switch-simple'),
          onPressed: onSwitchSimple,
          icon: const Icon(Icons.arrow_back),
          label: Text(l10n.settingsSwitchSimple),
        ),
        // A plain inline link, visually secondary to the mode button.
        TextButton(
          key: const Key('settings-all-settings'),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacing.extraSmall,
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onAllSettings,
          child: Text(l10n.settingsAllSettings),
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
  /// the requested key is written.
  Future<void> applySettingsValues(Map<String, Object?> values) async {
    final controller = settingsController;
    if (controller == null || _busy || values.isEmpty) return;
    final l10n = aiuiL10n(context);
    setState(() => _busy = true);
    try {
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
      final outcome = await controller.editor.applyPending();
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
            content: Text(aiuiL10n(context).settingsChangesApplied),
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
                _VoiceModelPanel(
                  appConfig: config,
                  busy: settingsBusy,
                  onApply: applySettingsValues,
                ),
                _AppearancePanel(
                  appConfig: config,
                  presets: widget.presets,
                  localizationBundles: widget.localizationBundles,
                  busy: settingsBusy,
                  onApply: applySettingsValues,
                  onCancel: cancelSettingsChanges,
                  onResetGroup: resetSettingsGroup,
                ),
                _ServerSettingsPanel(
                  appConfig: config,
                  session: widget.accountSession,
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

/// The server settings section over `server.endpoint` plus account actions.
///
/// The address writes `/server/endpoint` through the shared apply pipeline, so
/// it behaves exactly like the same key in the tree editor. The token line and
/// the register/get/refresh actions follow [AccountSession] live; the token is
/// shown only as a fixed mask and is never logged.
class _ServerSettingsPanel extends StatelessWidget {
  const _ServerSettingsPanel({
    required this.appConfig,
    required this.session,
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

  /// Whether an address apply is in flight.
  final bool busy;

  /// Stages and applies `/server/endpoint`.
  final Future<void> Function(Map<String, Object?> values) onApply;

  /// Whether the card starts open; `null` uses the adaptive default.
  final bool? initiallyExpanded;

  /// Opens the recovery-key entry flow from the registration dialog; `null`
  /// renders the link as plain text.
  final VoidCallback? onEnterRecoveryKey;

  Future<void> _openRegistration(
    BuildContext context,
    AccountSession session,
  ) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RegistrationDialog(
      session: session,
      onClose: () => Navigator.of(dialogContext).pop(),
      onEnterRecoveryKey: onEnterRecoveryKey,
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
    final session = this.session;
    return ExpansionTile(
      key: const Key('settings-server'),
      initiallyExpanded:
          initiallyExpanded ??
          MediaQuery.sizeOf(context).width >= tokens.layout.mediumMinWidth,
      title: Text(l10n.serverSettingsTitle),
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
          value: appConfig.values.serverEndpoint ?? '',
          busy: busy,
          onChanged: (value) =>
              onApply(<String, Object?>{'/server/endpoint': value}),
        ),
        if (session != null)
          ListenableBuilder(
            listenable: session,
            builder: (context, _) => _ServerAccountActions(
              session: session,
              onRegister: () => _openRegistration(context, session),
            ),
          ),
      ],
    );
  }
}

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
          Wrap(
            spacing: tokens.spacing.small,
            runSpacing: tokens.spacing.extraSmall,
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
        // On a compact phone the expanded panel (four fields, the contrast
        // warning and six reset buttons) left too little room for the tree;
        // start collapsed there so the tree is usable and the panel opens on
        // demand. Desktop/tablet keep it open (SPEC §16.4 adaptivity).
        initiallyExpanded:
            initiallyExpanded ??
            MediaQuery.sizeOf(context).width >= tokens.layout.mediumMinWidth,
        title: Text(l10n.settingsAppearanceTitle),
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
          _SettingField(
            label: l10n.settingsWorkingAreaWidth,
            control: _IntField(
              fieldKey: const Key('settings-width-percent'),
              value: values.uiLayout['width_percent'] is int
                  ? values.uiLayout['width_percent']! as int
                  : 100,
              busy: busy,
              onChanged: (value) =>
                  onApply(<String, Object?>{'/ui/layout/width_percent': value}),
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
              onChanged: (value) =>
                  onApply(<String, Object?>{'/ui/layout/max_width_px': value}),
            ),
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
          Wrap(
            spacing: tokens.spacing.small,
            runSpacing: tokens.spacing.extraSmall,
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
              TextButton(
                key: const Key('settings-cancel-appearance'),
                onPressed: busy ? null : onCancel,
                child: Text(l10n.settingsCancelChanges),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The one-tap voice-model presets over `providers.qwen`.
///
/// A preset writes the model, the default region and a cleared voice in one
/// atomic batch, so the whole voice stack moves to a known configuration
/// without filling fields by hand. The workspace id is account-specific and is
/// deliberately not part of a preset.
class _VoiceModelPanel extends StatelessWidget {
  const _VoiceModelPanel({
    required this.appConfig,
    required this.busy,
    required this.onApply,
    this.initiallyExpanded,
  });

  final AppConfigRuntime appConfig;
  final bool busy;
  final Future<void> Function(Map<String, Object?> values) onApply;

  /// Whether the card starts open; `null` uses the adaptive default.
  final bool? initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    // The effective value already contains the descriptor default, so a
    // document that never set `model` still marks the primary preset.
    final activeModel = appConfig.values.qwen.model;
    final presets = <_VoiceModelPreset>[
      _VoiceModelPreset(
        model: qwenDefaultModel,
        label: l10n.settingsVoiceModelOmni,
      ),
      _VoiceModelPreset(
        model: qwenLiveModel,
        label: l10n.settingsVoiceModelLive,
      ),
    ];
    return ExpansionTile(
      key: const Key('settings-voice-model'),
      // Same compact behavior as the appearance panel: collapsed on a phone so
      // the tree keeps the viewport, open on desktop/tablet.
      initiallyExpanded:
          initiallyExpanded ??
          MediaQuery.sizeOf(context).width >= tokens.layout.mediumMinWidth,
      title: Text(l10n.settingsVoiceModelTitle),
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
            l10n.settingsVoiceModelHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(height: tokens.spacing.small),
        _AppearanceGrid(
          maxColumns: 2,
          children: <Widget>[
            for (final preset in presets)
              _ModelPresetButton(
                presetKey: ValueKey<String>(
                  'settings-model-preset-${preset.model}',
                ),
                label: preset.label,
                selected: preset.model == activeModel,
                busy: busy,
                onPressed: () => onApply(_presetValues(preset.model)),
              ),
          ],
        ),
      ],
    );
  }

  /// The atomic batch a preset writes: model, default region and a cleared
  /// voice.
  ///
  /// A cleared `voice` lets the model's own default apply (the Realtime dialect
  /// uses `Tina`); the workspace id stays untouched.
  static Map<String, Object?> _presetValues(String model) => <String, Object?>{
    '/providers/qwen/model': model,
    '/providers/qwen/region': qwenDefaultRegion,
    '/providers/qwen/voice': null,
  };
}

/// One voice-model preset: a frontend model id and its localized label.
class _VoiceModelPreset {
  const _VoiceModelPreset({required this.model, required this.label});

  final String model;
  final String label;
}

/// One preset button; the effective model's button is filled and check-marked.
class _ModelPresetButton extends StatelessWidget {
  const _ModelPresetButton({
    required this.presetKey,
    required this.label,
    required this.selected,
    required this.busy,
    required this.onPressed,
  });

  final Key presetKey;
  final String label;
  final bool selected;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final content = Row(
      children: <Widget>[
        Icon(
          selected ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 18,
        ),
        SizedBox(width: tokens.spacing.extraSmall),
        Expanded(
          child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    final onTap = busy ? null : onPressed;
    final button = selected
        ? FilledButton.tonal(key: presetKey, onPressed: onTap, child: content)
        : OutlinedButton(key: presetKey, onPressed: onTap, child: content);
    return Semantics(
      button: true,
      selected: selected,
      child: SizedBox(width: double.infinity, child: button),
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
