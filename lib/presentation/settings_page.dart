/// The settings screen over the generated aiset tree editor (SPEC §10, §11.8).
///
/// The screen renders the `settings.page` slot (or the core [AisetEditor]) and
/// adds a compact appearance panel over the SAME `ui` branch of the one
/// `AppConfig`. Theme, density and language changes go through the common
/// validation/apply pipeline and become effective live; an invalid draft keeps
/// the last working configuration. Reset-all, per-group reset and cancel are
/// available (SPEC §16.3, §16.4, UI-07).
library;

import 'dart:convert';
import 'dart:typed_data';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';
import '../settings/settings_file_picker.dart';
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
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The application registry.
  final AiuiRegistryImpl registry;

  /// The platform picker used by the repair path.
  final AppConfigFilePicker filePicker;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final content = buildUiContent(
      context,
      () => widget.registry.slots.build(
        SlotNames.settingsPage,
        SlotBuildContext(
          slot: SlotNames.settingsPage,
          arguments: <String, Object?>{
            'appConfig': widget.appConfig,
            'filePicker': widget.filePicker,
          },
          locale: Localizations.localeOf(context).toLanguageTag(),
        ),
      ),
      fallback: SettingsEditorView(
        appConfig: widget.appConfig,
        filePicker: widget.filePicker,
        presets: widget.registry.themePresets,
        localizationBundles: widget.registry.localizationBundles,
      ),
      debugLabel: SlotNames.settingsPage,
    );
    // Scope status messages to this route: a snackbar must not outlive a
    // return to the chat and cover its composer.
    return ScaffoldMessenger(
      child: Scaffold(
        appBar: AppBar(title: Text(aiuiL10n(context).settingsTitle)),
        body: content,
      ),
    );
  }
}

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
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// The picker used to choose a repaired document; `null` disables repair.
  final AppConfigFilePicker? filePicker;

  /// Theme presets registered by the application or a plugin (SPEC §16.3).
  final List<ThemePreset> presets;

  /// Namespaced ARB bundles registered by plugins (SPEC §16.5).
  final List<ArbBundle> localizationBundles;

  @override
  State<SettingsEditorView> createState() => _SettingsEditorViewState();
}

class _SettingsEditorViewState extends State<SettingsEditorView> {
  bool _repairing = false;
  bool _busy = false;
  AppConfigController? _controller;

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
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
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
        content: SingleChildScrollView(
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

  /// Stages and applies one or more `set` operations through the one AppConfig.
  ///
  /// The aiset pipeline validates the effective candidate; an invalid draft
  /// writes nothing and the last working configuration stays active
  /// (SPEC §16.4).
  Future<void> _apply(Map<String, Object?> values) async {
    final controller = _controller;
    if (controller == null || _busy || values.isEmpty) return;
    final l10n = aiuiL10n(context);
    setState(() => _busy = true);
    try {
      final operations = <AisetOperation>[
        for (final entry in values.entries)
          AisetOperation(
            kind: AisetOperationKind.set,
            path: entry.key,
            valueText: jsonEncode(entry.value),
          ),
      ];
      await controller.editor.stageOperations(operations);
      final outcome = await controller.editor.applyPending();
      if (!mounted) return;
      if (outcome.status != AisetApplyStatus.applied) {
        final message = outcome.failure?.message ?? '${outcome.status}';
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

  void _cancelChanges() {
    _controller?.editor.clearStaged();
    setState(() {});
  }

  Map<String, Object?> _defaults() {
    final defaults = AppConfigSchema.defaults(
      includeBraveTools: widget.appConfig.options.braveToolsIncluded,
    );
    return (defaults['ui'] as Map).cast<String, Object?>();
  }

  Future<void> _resetGroup(String path) async {
    final defaults = _defaults();
    if (path == 'theme') {
      // The theme group is spread over several top-level keys. Write the three
      // scalar choices and CLEAR the nested overrides instead of copying the
      // descriptor defaults into them: an absent key resolves to the descriptor
      // default anyway, while a written value would pin the setting and stop a
      // later preset from changing those roles (SPEC §16.2 inherited roles,
      // §16.3 user values override a preset).
      await _apply(<String, Object?>{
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
    await _apply(<String, Object?>{'/ui${_pointer(path)}': value});
  }

  String _pointer(String key) => key.isEmpty ? '' : '/$key';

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
              if (canRepair) ...<Widget>[
                SizedBox(height: tokens.spacing.medium),
                FilledButton.icon(
                  key: const Key('settings-repair'),
                  onPressed: _repairing ? null : _repair,
                  icon: const Icon(Icons.build_outlined),
                  label: Text(l10n.settingsRepairFromFile),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final controller = config.controller!;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep at least this much room for the tree; on a short/narrow screen
        // the expanded appearance panel scrolls inside its own strip instead
        // of pushing the tree off the page (SPEC §16.4 scrolling when space is
        // short). A taller desktop window renders the panel at its natural
        // height because the scroll view shrink-wraps.
        final headerMax = constraints.maxHeight > 240
            ? constraints.maxHeight - 240
            : constraints.maxHeight;
        return Column(
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: headerMax),
              child: SingleChildScrollView(
                child: _formWidth(
                  _AppearancePanel(
                    appConfig: config,
                    presets: widget.presets,
                    localizationBundles: widget.localizationBundles,
                    busy: _busy,
                    onApply: _apply,
                    onCancel: _cancelChanges,
                    onResetGroup: _resetGroup,
                  ),
                ),
              ),
            ),
            _formWidth(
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
            ),
            const Divider(height: 1),
            Expanded(
              child: AisetEditor(
                key: const Key('settings-editor'),
                controller: controller.editor,
              ),
            ),
          ],
        );
      },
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
  });

  final AppConfigRuntime appConfig;
  final List<ThemePreset> presets;
  final List<ArbBundle> localizationBundles;
  final bool busy;
  final Future<void> Function(Map<String, Object?> values) onApply;
  final VoidCallback onCancel;
  final Future<void> Function(String path) onResetGroup;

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
        child: Text(l10n.settingsPresetDefault),
      ),
      for (final preset in presets)
        DropdownMenuItem<String>(
          value: preset.id,
          child: Text(localizedThemePresetName(l10n, preset, catalog, locale)),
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
            MediaQuery.sizeOf(context).width >= tokens.layout.mediumMinWidth,
        title: Text(l10n.settingsAppearanceTitle),
        tilePadding: EdgeInsets.symmetric(horizontal: tokens.spacing.medium),
        childrenPadding: EdgeInsets.fromLTRB(
          tokens.spacing.medium,
          0,
          tokens.spacing.medium,
          tokens.spacing.small,
        ),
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
                    child: Text(
                      l10n.settingsContrastWarning(
                        tokens.lowContrastRoles.join(', '),
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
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

/// One appearance row: a label and its control.
///
/// `Flexible` (loose, not `Expanded`) keeps the control next to a short label:
/// the previous `Row(children: [Expanded(label), control])` pushed the control
/// to the far edge of a desktop window and left a huge label-to-value gap. A
/// `Flexible` label takes only its natural width, so the control follows the
/// label immediately; a longer translated label shrinks/wraps instead of
/// overflowing (SPEC §16.4 adaptivity).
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
          Flexible(child: Text(label)),
          SizedBox(width: tokens.spacing.medium),
          control,
        ],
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
    return _SettingField(
      label: label,
      control: DropdownButton<String>(
        key: const Key('settings-theme-preset'),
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
    return _SettingField(
      label: label,
      control: DropdownButton<T>(
        key: keyValue,
        value: items.containsKey(value) ? value : items.keys.first,
        items: <DropdownMenuItem<T>>[
          for (final entry in items.entries)
            DropdownMenuItem<T>(value: entry.key, child: Text(entry.value)),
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
    return _SettingField(
      label: label,
      control: DropdownButton<String>(
        key: const Key('settings-language'),
        value: selected,
        items: <DropdownMenuItem<String>>[
          DropdownMenuItem<String>(
            value: 'system',
            child: Text(l10n.settingsLanguageSystem),
          ),
          for (final locale in options)
            DropdownMenuItem<String>(
              value: locale.toLanguageTag(),
              child: Text(_autonym(locale)),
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
