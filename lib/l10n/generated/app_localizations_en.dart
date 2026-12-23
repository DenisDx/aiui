// ignore_for_file: deprecated_member_use, depend_on_referenced_packages

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'aiui';

  @override
  String get actionOk => 'OK';

  @override
  String get actionClose => 'Close';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionSave => 'Save';

  @override
  String get actionAllow => 'Allow';

  @override
  String get actionReject => 'Reject';

  @override
  String get actionSend => 'Send';

  @override
  String get menuSettings => 'Settings…';

  @override
  String get menuSave => 'Save configuration…';

  @override
  String get menuLoad => 'Load configuration…';

  @override
  String get menuCodices => 'Codices…';

  @override
  String get menuMcp => 'MCP servers…';

  @override
  String get menuServer => 'Server operations…';

  @override
  String get codexTitle => 'Codex editor';

  @override
  String get codexLocal => 'Local';

  @override
  String get codexServer => 'Server';

  @override
  String get codexDefault => 'Default codex';

  @override
  String get codexServerDefault => 'Server default codex';

  @override
  String get codexAdd => 'Add codex';

  @override
  String get codexEdit => 'Edit codex';

  @override
  String get codexDelete => 'Delete';

  @override
  String get codexDeleteTitle => 'Delete codex?';

  @override
  String codexDeleteBody(String id) {
    return 'Delete the codex \"$id\"?';
  }

  @override
  String get codexId => 'ID';

  @override
  String get codexDescription => 'Description';

  @override
  String get codexBody => 'Body';

  @override
  String get codexPreview => 'Preview';

  @override
  String get codexSource => 'Source';

  @override
  String get codexCopy => 'Copy body';

  @override
  String get codexPaste => 'Paste body';

  @override
  String get codexFromFile => 'Load body from file…';

  @override
  String get codexSave => 'Save';

  @override
  String get codexDuplicateId => 'This ID is already used.';

  @override
  String get codexIdRequired => 'Enter an ID.';

  @override
  String get codexServerUnavailable =>
      'Connect to a server to edit server codexes.';

  @override
  String get codexServerSyncFailed => 'Could not load the server codexes.';

  @override
  String get codexSaved => 'Codex saved.';

  @override
  String get codexEmpty => 'No codexes yet.';

  @override
  String get codexHelpTitle => 'About codexes';

  @override
  String get codexHelpBody =>
      'A codex is the role and initial instructions for the model. The id and description are for you; the body is sent to the model and may use markdown. The model can switch codexes during a conversation.';

  @override
  String get dialogConfigUnavailableTitle => 'Configuration unavailable';

  @override
  String get dialogConfigUnavailableSaveMessage =>
      'The stored configuration is not usable; save is disabled.';

  @override
  String get dialogConfigUnavailableRepairMessage =>
      'The stored configuration is not usable; repair it from Settings.';

  @override
  String get dialogConfigNotExportedTitle => 'Configuration not exported';

  @override
  String get dialogConfigExportFailed =>
      'The configuration could not be exported.';

  @override
  String get saveOutcomeSaved => 'Saved through the platform dialog.';

  @override
  String get saveOutcomeCancelled =>
      'The save dialog was cancelled; nothing changed.';

  @override
  String get saveOutcomeFailed => 'The platform save dialog failed.';

  @override
  String get saveOutcomeNotRequested => 'No save dialog was requested.';

  @override
  String get storedOnlySaved => 'saved file only; the document was not changed';

  @override
  String get storedUnchanged => 'unchanged';

  @override
  String get appliedUnchanged =>
      'Applied settings: unchanged. Saving does not apply or activate settings.';

  @override
  String documentRevision(String revision) {
    return 'Document revision: $revision';
  }

  @override
  String get dialogConfigSavedTitle => 'Configuration saved';

  @override
  String get dialogConfigExportTitle => 'Configuration export';

  @override
  String get dialogImportRefusedTitle => 'Import refused';

  @override
  String get importTooLargeMessage =>
      'The selected file exceeds the configured import size limit. Nothing changed.';

  @override
  String get candidateRefused => 'The candidate was refused.';

  @override
  String get nothingChangedMessage =>
      'Nothing changed: the stored document and the active settings were not modified.';

  @override
  String get importReviewTitle => 'Review configuration import';

  @override
  String importFileLabel(String fileName) {
    return 'File: $fileName';
  }

  @override
  String get importWholeDocument =>
      'Whole-document import: this replaces the entire configuration.';

  @override
  String get importMigrated =>
      'The source was migrated to the current version.';

  @override
  String get importChangesHeader =>
      'Changes (paths only; values are never shown):';

  @override
  String importAddedPaths(String paths) {
    return 'Added: $paths';
  }

  @override
  String importChangedPaths(String paths) {
    return 'Changed: $paths';
  }

  @override
  String importRemovedPaths(String paths) {
    return 'Removed: $paths';
  }

  @override
  String get importNoChanges => 'No effective value changes.';

  @override
  String importPreservedInert(String paths) {
    return 'Preserved inert extensions (kept, never executed): $paths';
  }

  @override
  String get importMcpUnapproved =>
      'MCP servers introduced by this import stay unapproved and are not connected until you approve them.';

  @override
  String get importApplyAdvisory =>
      'The apply policy reported by the library is advisory for a whole-document import: a reload or restart may be required even when the library reports that the configuration was applied.';

  @override
  String get importReplaceConfiguration => 'Replace configuration';

  @override
  String get importStoredTitle => 'Configuration import stored';

  @override
  String get configNotStored => 'The configuration was not stored.';

  @override
  String get storedYes => 'Stored: yes.';

  @override
  String get applyHostFailed =>
      'Applied: the host application handler failed after the write.';

  @override
  String applyLibraryReports(String state) {
    return 'Applied: the library reports $state; for a whole-document import this report is advisory and a reload or restart may still be required.';
  }

  @override
  String get applyUnknownState => 'an unknown state';

  @override
  String get storedEditorRereadFailed =>
      'Stored, but the editor could not re-read the document.';

  @override
  String preservedInertShort(String paths) {
    return 'Preserved inert extensions: $paths';
  }

  @override
  String get screenUnavailableTitle => 'Screen unavailable';

  @override
  String screenNotRegistered(String route) {
    return 'No screen is registered for route \"$route\".';
  }

  @override
  String screenBuilderNotWidget(String route) {
    return 'The screen builder for \"$route\" did not return a Flutter widget.';
  }

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsRepairApplied =>
      'The configuration was repaired and reopened. Restart the application to apply it to running services.';

  @override
  String get settingsStillInvalidTitle => 'Configuration still invalid';

  @override
  String get settingsValidityViolated => 'Validity rules violated:';

  @override
  String get settingsUnknownError => 'Unknown error';

  @override
  String get settingsRepairFromFile => 'Repair from file…';

  @override
  String settingsStorage(String label) {
    return 'Storage: $label';
  }

  @override
  String settingsRevision(String revision) {
    return 'Revision $revision';
  }

  @override
  String get settingsStoredUnavailable =>
      'The stored configuration is unavailable';

  @override
  String get settingsAppearanceTitle => 'Appearance and language';

  @override
  String get settingsThemeMode => 'Theme mode';

  @override
  String get themeModeSystem => 'As in system';

  @override
  String get themeModeLight => 'Light';

  @override
  String get themeModeDark => 'Dark';

  @override
  String get settingsThemePreset => 'Theme preset';

  @override
  String get settingsPresetDefault => 'Default';

  @override
  String get themeSignal => 'Signal';

  @override
  String get themeAurora => 'Aurora';

  @override
  String get themeEmber => 'Ember';

  @override
  String get settingsDensity => 'Density';

  @override
  String get densityComfortable => 'Comfortable';

  @override
  String get densityStandard => 'Standard';

  @override
  String get densityCompact => 'Compact';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageSystem => 'As in system';

  @override
  String get settingsWorkingAreaWidth => 'Working-area width share (%)';

  @override
  String get settingsWorkingAreaThreshold => 'Working-area pixel threshold';

  @override
  String get settingsResetAppearance => 'Reset all appearance';

  @override
  String get settingsResetThemeGroup => 'Reset theme';

  @override
  String get settingsResetLayoutGroup => 'Reset layout';

  @override
  String get settingsResetLocalizationGroup => 'Reset language';

  @override
  String get settingsResetConversationGroup => 'Reset conversation';

  @override
  String get settingsCancelChanges => 'Cancel unsaved appearance changes';

  @override
  String get settingsCollapseAll => 'Collapse all';

  @override
  String get settingsExpandAll => 'Expand all';

  @override
  String get settingsAdvancedMode => 'Advanced settings';

  @override
  String get settingsSwitchSimple => 'Switch to simple mode';

  @override
  String get settingsAllSettings => 'All settings';

  @override
  String get settingsAllSettingsPanel => 'All settings';

  @override
  String get settingsReturnSimple => 'Return to simple mode';

  @override
  String get settingsAdvancedWarningTitle => 'All settings';

  @override
  String get settingsAdvancedWarningBody =>
      'This mode shows every setting, including dangerous ones. Changing them can break the application or cause loss of data and access.';

  @override
  String get settingsAdvancedWarningConfirm => 'OK, I understand the risk';

  @override
  String get settingsAdvancedWarningCancel => 'Cancel';

  @override
  String get settingsSetModeTitle => 'Set mode';

  @override
  String get settingsModeIntro =>
      'Choose where sound and text are processed. A preset changes the graph and/or the MCP settings; the current mode is highlighted.';

  @override
  String get settingsModeOfflineWarning =>
      'Offline work is a professional mode: you must add your own AI providers and models, otherwise the app cannot process sound or text.';

  @override
  String get settingsModeOffline => 'Offline work, own AI models';

  @override
  String get settingsModeLocalServer => 'Local processing, model on the server';

  @override
  String get settingsModeServerFull => 'All processing on the server';

  @override
  String settingsModeConfirmTitle(String mode) {
    return 'Apply the \"$mode\" mode?';
  }

  @override
  String get settingsModeConfirmBodyOffline =>
      'The graph is kept as it is. The AIUI MCP is disabled and the server model node is switched off if present, so any manual graph edits are preserved.';

  @override
  String get settingsModeConfirmBodyLocalServer =>
      'The graph is replaced with the basic local graph (one server model node and one tool caller). The AIUI MCP is enabled and your other MCP servers are left unchanged; any manual graph edits may be lost.';

  @override
  String get settingsModeConfirmBodyServerFull =>
      'The whole graph is replaced with the server node, the sound device and the chat. The AIUI MCP and every configured MCP server are disabled, so any manual graph edits may be lost.';

  @override
  String get settingsModeHelpOffline =>
      'The app runs entirely on this device with your own AI providers and models. The graph is kept as it is; the server model node is switched off and the AIUI MCP is disabled. Add providers and models, then adjust the graph yourself. This is an advanced, professional mode.';

  @override
  String get settingsModeHelpLocalServer =>
      'The graph runs on this device, but the voice model runs on the AIUI server. The basic graph with one server model node and one tool caller is written, the AIUI MCP is enabled, and your other MCP servers are left unchanged.';

  @override
  String get settingsModeHelpServerFull =>
      'All sound and text processing runs on the AIUI server; the app works as a terminal. The graph is reduced to the server node, the sound device and the chat, the AIUI MCP is disabled, and every configured MCP server is switched off.';

  @override
  String get settingsModeApply => 'Apply';

  @override
  String get settingsModeCancel => 'Cancel';

  @override
  String get settingsModeResultOffline =>
      'Offline mode applied. Add your own AI providers and models, then adjust the graph.';

  @override
  String get settingsModeResultLocalServer =>
      'Local processing applied. The graph runs on this device and the model on the server.';

  @override
  String get settingsModeResultServerFull =>
      'Server mode applied. All sound and text processing now runs on the server; the app works as a terminal.';

  @override
  String get settingsProvidersTitle => 'AI providers and AI models';

  @override
  String get settingsProvidersHelp =>
      'A provider is an AI service the app connects to for speech and text models. Add one from a template, then edit its address, the secret entry name that holds its API key and its model. Other settings are a JSON object merged into the provider entry.';

  @override
  String get settingsProvidersAdd => 'Add provider';

  @override
  String get settingsProvidersAddTitle => 'Add provider';

  @override
  String get settingsProvidersTemplate => 'Template';

  @override
  String get settingsProvidersTemplateQwen => 'Qwen audio';

  @override
  String get settingsProvidersTemplateQwenInternational =>
      'Qwen audio international';

  @override
  String get settingsProvidersTemplateOther => 'Other';

  @override
  String get settingsProvidersId => 'ID';

  @override
  String get settingsProvidersIdRequired => 'Enter a provider ID.';

  @override
  String get settingsProvidersIdFixed =>
      'The provider ID is the key in the configuration and cannot be changed.';

  @override
  String get settingsProvidersUrl => 'URL';

  @override
  String get settingsProvidersApiKey => 'API key';

  @override
  String get settingsProvidersApiKeyHint =>
      'Name of the secret entry that holds the key; the key value is never stored in the configuration.';

  @override
  String get settingsProvidersModel => 'Realtime model';

  @override
  String get settingsModelVoice => 'Voice';

  @override
  String get settingsProvidersRegion => 'Region';

  @override
  String get settingsProvidersWorkspaceId => 'Workspace ID';

  @override
  String get settingsProvidersOtherSettings => 'Other settings (JSON)';

  @override
  String get settingsProvidersOtherHint =>
      'A JSON object merged into this provider. Invalid JSON is not applied.';

  @override
  String settingsProvidersOtherInvalid(String message) {
    return 'Invalid JSON: $message';
  }

  @override
  String get settingsProvidersOtherNotObject =>
      'The value must be a JSON object.';

  @override
  String get settingsProvidersSave => 'Save';

  @override
  String get settingsProvidersSaved => 'Provider settings were applied.';

  @override
  String get settingsProvidersEmpty => 'No providers are configured. Add one.';

  @override
  String get settingsProvidersEnabled => 'Enabled';

  @override
  String get settingsMcpTitle => 'MCP servers';

  @override
  String get settingsMcpHelp =>
      'MCP servers provide extra tools to the app over the MCP protocol. You can use the tools from the AIUI server, or manage individual servers. Server management will be available in a later version.';

  @override
  String get settingsMcpUseAiui => 'Use MCP from the AIUI server';

  @override
  String get settingsMcpNoServerHint =>
      'Connect to an AIUI server to use its MCP tools.';

  @override
  String get settingsMcpEmpty => 'No MCP servers are configured.';

  @override
  String get settingsMcpAddServer => 'Add MCP server';

  @override
  String get settingsMcpComingSoon =>
      'Managing individual MCP servers will be available in a later version.';

  @override
  String get settingsMcpSaved => 'MCP settings were applied.';

  @override
  String get settingsServerConfigTitle => 'Server configuration';

  @override
  String get settingsServerConfigHelpTitle => 'About server configuration';

  @override
  String get settingsServerConfigHelpBody =>
      'This section shows the configuration stored on the account server: the server graph and related settings. The panel is a placeholder for now; editing will be available in a later version. The config is synced automatically at startup and on first connection.';

  @override
  String get settingsServerConfigPlaceholder =>
      'Editing the server configuration will be available in a later version.';

  @override
  String get settingsServerConfigNotConnected =>
      'Connect to a server to configure it.';

  @override
  String get settingsServerConfigEdit => 'Edit server configuration';

  @override
  String get serverConfigMcpSection => 'External MCP servers';

  @override
  String get serverConfigMcpSectionHelp =>
      'These are your account\'s own MCP servers stored on the AIUI server. Add or remove them here and upload the settings to apply the change.';

  @override
  String get serverConfigMcpAddress => 'Address';

  @override
  String get serverConfigMcpAddressHint => 'https://host[:port][/path]';

  @override
  String get serverConfigMcpAddressInvalid => 'Enter a valid http(s) URL';

  @override
  String get serverConfigMcpToken => 'Token';

  @override
  String get serverConfigMcpTokenHint =>
      'Leave “...” unchanged to keep the stored secret';

  @override
  String get serverConfigMcpTimeout => 'Timeout (s)';

  @override
  String get serverConfigMcpTimeoutHint => 'seconds, optional';

  @override
  String get serverConfigMcpTimeoutInvalid =>
      'Enter a whole number of seconds (1–3600)';

  @override
  String get serverConfigMcpRemove => 'Remove';

  @override
  String get serverConfigMcpAdd => 'Add server';

  @override
  String get serverConfigMcpEmpty => 'No external MCP servers.';

  @override
  String get serverConfigUpload => 'Update server settings';

  @override
  String get serverConfigReset => 'Reset server settings to default';

  @override
  String get serverConfigUploaded => 'Server configuration saved.';

  @override
  String get settingsStoreOnServer => 'Store settings on server';

  @override
  String get settingsStoreOnServerHint =>
      'All settings are saved to the server and can be loaded later.';

  @override
  String get settingsRestoreFromServer => 'Restore settings from server';

  @override
  String get settingsRestoreConfirmTitle => 'Restore settings from server?';

  @override
  String get settingsRestoreConfirmBody =>
      'The current settings on this device will be replaced by the copy saved on the server.';

  @override
  String get settingsRestoreConfirmApply => 'Restore';

  @override
  String get settingsStoredOnServer => 'Settings stored on the server.';

  @override
  String get settingsStoreFailed =>
      'Could not store the settings on the server.';

  @override
  String get settingsRestoredFromServer => 'Settings restored from the server.';

  @override
  String get settingsRestoreFailed =>
      'Could not restore the settings from the server.';

  @override
  String get settingsRestoreNoFile =>
      'No stored settings were found on the server.';

  @override
  String get settingsLoadFromServerTitle => 'Load settings from server?';

  @override
  String get settingsLoadFromServerBody =>
      'Settings saved on the server were found for this account. Replace the current settings with them?';

  @override
  String get settingsLoadFromServerApply => 'Load settings';

  @override
  String get settingsLoadFromServerNewerTimestampTitle =>
      'Load newer settings from server?';

  @override
  String get settingsLoadFromServerNewerTimestampBody =>
      'The server copy is more recent but has the same version as this device. Replace the current settings with it?';

  @override
  String get configSyncConflictTitle =>
      'Configuration changed on another device';

  @override
  String get configSyncConflictBody =>
      'Another device changed this configuration (for example, you edited settings on another device).';

  @override
  String get configSyncConflictTakeServer => 'Take from server';

  @override
  String get configSyncConflictReplaceServer => 'Replace the server copy';

  @override
  String get settingsStoreOverwriteTitle => 'Overwrite newer server settings?';

  @override
  String get settingsStoreOverwriteBody =>
      'Another device has already saved the same or a newer version of the settings on the server. Overwrite the server copy anyway?';

  @override
  String get settingsStoreOverwriteProceed => 'Overwrite';

  @override
  String get settingsRestoreStatusNewer =>
      'The server copy is newer than the settings on this device.';

  @override
  String get settingsRestoreStatusSameRevisionNewer =>
      'The server copy is more recent but has the same version as this device.';

  @override
  String get settingsRestoreStatusNotNewer =>
      'The server copy is not newer than the settings on this device.';

  @override
  String get serverConfigResetDone => 'Server configuration reset to default.';

  @override
  String get serverConfigResetConfirmTitle => 'Reset server config?';

  @override
  String get serverConfigResetConfirmBody =>
      'This deletes the configuration stored on the server and restores the defaults.';

  @override
  String get serverConfigResetConfirmCancel => 'Cancel';

  @override
  String get serverConfigResetConfirmApply => 'Reset';

  @override
  String get serverConfigUploadFailed =>
      'Could not save the server configuration.';

  @override
  String get serverConfigModelSettings => 'Model settings';

  @override
  String get serverConfigModelSettingsHelp =>
      'Set the server model\'s voice. Leave it empty to use the server default.';

  @override
  String get serverConfigTemplatesSection => 'Graph templates';

  @override
  String get serverConfigTemplatesSectionHelp =>
      'Operator-defined presets that switch your server-side graph (model, codices, tools) in one action. Selecting one overwrites those sections on the server; other settings stay unchanged.';

  @override
  String get serverConfigTemplateLabel => 'Template';

  @override
  String get serverConfigTemplateEmpty =>
      'No graph templates are available on this server.';

  @override
  String get serverConfigTemplateLoadFailed =>
      'Could not load the graph templates.';

  @override
  String get serverConfigTemplateSelect => 'Select this template';

  @override
  String get serverConfigTemplateConfirmTitle => 'Apply this graph template?';

  @override
  String get serverConfigTemplateConfirmBody =>
      'This overwrites part of your server configuration (for example the graph, codices, tools or MCP servers) with the template\'s content. Other settings stay unchanged.';

  @override
  String get serverConfigTemplateConfirmCancel => 'Cancel';

  @override
  String get serverConfigTemplateConfirmApply => 'Apply';

  @override
  String get serverConfigTemplateDone => 'Graph template applied.';

  @override
  String get serverConfigConflictTitle => 'Settings changed in both places';

  @override
  String get serverConfigConflictBody =>
      'The settings on this device and on the server were both changed. Which do you want to keep?';

  @override
  String get serverConfigConflictUseDevice => 'Use this device\'s settings';

  @override
  String get serverConfigConflictUseServer => 'Use the server\'s settings';

  @override
  String get serverConfigConflictHelpTitle => 'About this conflict';

  @override
  String serverConfigConflictHelpBody(
    String deviceRevision,
    String serverRevision,
  ) {
    return 'The device was last synced at revision $deviceRevision; the server is at revision $serverRevision. \"Use this device\'s settings\" uploads this device\'s configuration and replaces the server one. \"Use the server\'s settings\" replaces this device\'s configuration with the server one and discards the local changes.';
  }

  @override
  String get serverConfigConflictNoRevision => 'not synced yet';

  @override
  String get settingsHelpSetMode => 'About set mode';

  @override
  String get settingsHelpProviders => 'About AI providers and AI models';

  @override
  String get settingsHelpMcp => 'About MCP servers';

  @override
  String get settingsHelpAccount => 'About the account section';

  @override
  String get settingsHelpAccountBody =>
      'This section manages your recovery key and your server account: register, sign in, get a server token and show the key saved on this device. The account works from the recovery key alone; without a server the app still runs locally.';

  @override
  String get settingsHelpAppearance => 'About appearance and language';

  @override
  String get settingsHelpAppearanceBody =>
      'Choose the theme preset, light or dark mode, density and language, and set the working-area width and threshold. Changes are applied immediately and shown live; an invalid value keeps the last working configuration.';

  @override
  String get settingsHelpServer => 'About server settings';

  @override
  String get settingsHelpServerBody =>
      'The server address is where your aiui-compatible server runs; when it is empty, the page origin is used. Register links your recovery key to an account on that server, and Get token or Refresh token obtain the account token the server panels use. The token is never stored.';

  @override
  String get settingsHelpDanger => 'About the danger zone';

  @override
  String get settingsHelpDangerBody =>
      'This action deletes everything stored on this device: the configuration, the recovery key, the server session and all local data. It cannot be undone. Save the configuration or write down the recovery key first if you may need them.';

  @override
  String get settingsChangesApplied => 'Appearance changes were applied.';

  @override
  String settingsChangeNotStored(String message) {
    return 'The change was not stored: $message';
  }

  @override
  String settingsUnsupportedLocale(String locale) {
    return 'The selected language \"$locale\" is not available; the fallback language is shown.';
  }

  @override
  String get settingsInvalidAppearance =>
      'The appearance draft is invalid; the last working appearance stays active.';

  @override
  String get mcpTitle => 'MCP servers';

  @override
  String get mcpConfigUnavailable =>
      'The configuration is unavailable, so MCP servers cannot be edited.';

  @override
  String get mcpNoServers =>
      'No MCP servers are configured. Add one under tools.mcp.servers in the settings tree, then approve it here.';

  @override
  String get mcpAllTools => 'All tools';

  @override
  String mcpAllowedList(String list) {
    return 'Allowed: $list';
  }

  @override
  String get mcpUseServer => 'Use this server';

  @override
  String get mcpUseServerHint =>
      'Disabled servers are not connected and their tools are not offered to the model.';

  @override
  String get mcpApproved => 'Approved';

  @override
  String get mcpApprovedHint => 'The user approved this server.';

  @override
  String get mcpNotApprovedHint =>
      'Not approved. A new or imported server stays inactive until you approve it.';

  @override
  String get mcpEditAllowedTools => 'Edit allowed tools…';

  @override
  String mcpAllowedToolsTitle(String serverId) {
    return 'Allowed tools — $serverId';
  }

  @override
  String get mcpAllowedToolsHint =>
      'Comma- or newline-separated remote tool names. An empty list loads every tool the server exposes.';

  @override
  String mcpChangeNotStored(String message) {
    return 'The change was not stored: $message';
  }

  @override
  String get chatDemoTitle => 'aiui chat demo';

  @override
  String get chatNoMessages => 'No messages yet';

  @override
  String get chatAttach => 'Attach a file';

  @override
  String get chatTypeMessage => 'Type a message';

  @override
  String get chatStopAnswer => 'Stop the current answer';

  @override
  String get chatChangeCodex => 'Change codex';

  @override
  String get chatCodexSwitched => 'Codex switched.';

  @override
  String get chatCodexSwitchFailed => 'Could not switch codex.';

  @override
  String get chatCodexServerOnly =>
      'Changing the codex is only available with a server connection.';

  @override
  String get chatStartVoice => 'Start voice input';

  @override
  String get chatStopVoice => 'Stop voice input';

  @override
  String get chatListening => 'Listening';

  @override
  String get chatRecording => 'Recording';

  @override
  String get chatStartingMicrophone => 'Starting microphone…';

  @override
  String get chatMicrophoneOff => 'Microphone off';

  @override
  String get chatMicrophoneUnavailable => 'Microphone unavailable';

  @override
  String get chatSend => 'Send';

  @override
  String get chatConfirmationRequired => 'Confirmation required';

  @override
  String chatAttachment(String name) {
    return 'Attachment: $name';
  }

  @override
  String chatStagedAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attachments staged',
      one: '1 attachment staged',
      zero: 'No attachments staged',
    );
    return '$_temp0';
  }

  @override
  String get chatStreaming => 'streaming…';

  @override
  String get chatCancelled => 'cancelled';

  @override
  String chatTranscript(String text) {
    return 'Transcript: $text';
  }

  @override
  String chatTranscriptPartial(String text) {
    return 'Transcript (partial): $text';
  }

  @override
  String chatToolStatus(String tool, String state) {
    return '$tool: $state';
  }

  @override
  String chatTask(String tool, String state) {
    return 'Task $tool: $state';
  }

  @override
  String chatTaskNoTool(String state) {
    return 'Task: $state';
  }

  @override
  String chatConfirmation(String tool) {
    return 'Confirmation: $tool';
  }

  @override
  String get chatAnswered => 'answered';

  @override
  String get chatNote => 'Note';

  @override
  String get chatSessionError => 'Session error';

  @override
  String chatErrorCode(String code) {
    return 'Error code: $code';
  }

  @override
  String get stateRunning => 'running';

  @override
  String get stateComplete => 'complete';

  @override
  String get stateError => 'error';

  @override
  String get statePending => 'pending';

  @override
  String get stateStarted => 'started';

  @override
  String get stateProgress => 'in progress';

  @override
  String get stateCompleted => 'completed';

  @override
  String get stateFailed => 'failed';

  @override
  String get stateCancelled => 'cancelled';

  @override
  String demoAnswer(String text) {
    return 'Demo answer: $text';
  }

  @override
  String get demoAnswerEmpty => 'Demo answer';

  @override
  String demoAttachmentReceived(int bytes) {
    final intl.NumberFormat bytesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String bytesString = bytesNumberFormat.format(bytes);

    return '$bytesString bytes received';
  }

  @override
  String get demoConfirmationAnswered => 'confirmation answered';

  @override
  String get demoSearchedWeb => 'searched the web';

  @override
  String get demoPreparedUser => 'Please remember my name.';

  @override
  String get demoPreparedAssistant => 'Of course — I will remember it.';

  @override
  String get demoPreparedTranscript => 'Remember my name.';

  @override
  String get demoAttachmentText =>
      'Prepared demo attachment (no platform file dialog yet).';

  @override
  String get a11yUserMessage => 'Your message';

  @override
  String get a11yAssistantMessage => 'Assistant message';

  @override
  String get a11yToolStatus => 'Tool status';

  @override
  String get a11yErrorMessage => 'Error message';

  @override
  String get uiContentUnavailable => 'This screen is not available.';

  @override
  String get uiContentNotWidget =>
      'The screen builder returned an unsupported content type.';

  @override
  String get uiContentBuilderFailed => 'The screen could not be built.';

  @override
  String get chatSecondaryPanelTitle => 'Conversation details';

  @override
  String chatMessageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
      zero: 'No messages',
    );
    return '$_temp0';
  }

  @override
  String chatPendingConfirmations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pending confirmations',
      one: '1 pending confirmation',
      zero: 'No pending confirmations',
    );
    return '$_temp0';
  }

  @override
  String get exportLabelConfiguration => 'Configuration';

  @override
  String get exportLabelSecretStripped => 'Secret-stripped configuration copy';

  @override
  String storedConfigurationLine(String state) {
    return 'Stored configuration: $state.';
  }

  @override
  String settingsContrastWarning(String roles) {
    return 'Low text contrast in palette roles: $roles.';
  }

  @override
  String get voiceModelDisconnected => 'Model disconnected';

  @override
  String get voiceModelConnecting => 'Connecting to model…';

  @override
  String get voiceModelConnected => 'Model connected';

  @override
  String get voiceModelError => 'Model connection failed';

  @override
  String get chatHangUp => 'End voice session';

  @override
  String get chatReconnect => 'Connect';

  @override
  String get headerLowBalance => 'Low balance';

  @override
  String get headerBalanceEmpty => 'Balance empty';

  @override
  String chatHeard(String text) {
    return 'Heard: $text';
  }

  @override
  String get a11yAudioSpectrum => 'Live audio spectrum';

  @override
  String get a11yAudioWaveform => 'Live microphone waveform';

  @override
  String a11yVoiceConnection(String status) {
    return 'Model connection: $status';
  }

  @override
  String get voiceModelEvents => 'Model events';

  @override
  String get voiceModelEventsEmpty => 'Waiting for model events…';

  @override
  String get voiceModelEventsCopyAll => 'Copy all';

  @override
  String get voiceModelEventsFilterHint =>
      'Filter: word, +word, -word, \"two words\"';

  @override
  String get voiceModelEventsFilterTooltip =>
      'Space-separated tokens. word or +word includes entries containing it; -word excludes them. Quotes keep spaces; matching ignores case.';

  @override
  String get voiceModelEventsWordWrap => 'Word wrap';

  @override
  String get voiceModelEventsWordWrapTooltip =>
      'Wrap long log lines inside the row';

  @override
  String get voiceModelEventsTruncate => 'Truncate long messages';

  @override
  String get voiceModelEventsTruncateTooltip =>
      'Shorten long payloads in the log. Audio is always elided.';

  @override
  String get voiceModelEventsResizeTooltip => 'Drag to resize the log';

  @override
  String get voiceModelUsageTooltip =>
      'Cumulative model usage for this session';

  @override
  String voiceModelUsage(String value) {
    return 'Model usage: $value';
  }

  @override
  String get panelRecording => 'Recording';

  @override
  String get panelTurnTokens => 'Turn tokens';

  @override
  String get panelTotalTokens => 'Total tokens';

  @override
  String get panelServer => 'aiui.services';

  @override
  String get panelMcp => 'MCP servers';

  @override
  String get panelServerSetup => 'Server setup';

  @override
  String get mcpStatusNotConnected => 'Connect to a server to see MCP status.';

  @override
  String get mcpStatusEmpty => 'No MCP servers.';

  @override
  String get mcpStatusError => 'Could not load MCP status.';

  @override
  String get mcpStatusRetry => 'Retry';

  @override
  String get mcpStatusDetails => 'Details';

  @override
  String get mcpStatusDetailsTitle => 'MCP server error';

  @override
  String get mcpStatusLoading => 'Loading…';

  @override
  String get mcpOriginLocal => 'local';

  @override
  String get mcpOriginServer => 'server';

  @override
  String get panelRecoveryKey => 'Recovery key';

  @override
  String get panelChat => 'Conversation';

  @override
  String get panelDebug => 'Debug';

  @override
  String panelHide(String title) {
    return 'Hide $title';
  }

  @override
  String panelShow(String title) {
    return 'Show $title';
  }

  @override
  String panelDrag(String title) {
    return 'Drag to reorder $title';
  }

  @override
  String panelResize(String title) {
    return 'Drag to resize $title';
  }

  @override
  String tokensInputCount(String count) {
    return 'Input: $count';
  }

  @override
  String tokensOutputCount(String count) {
    return 'Output: $count';
  }

  @override
  String tokensInputTextCount(String count) {
    return 'Input text: $count';
  }

  @override
  String tokensOutputTextCount(String count) {
    return 'Output text: $count';
  }

  @override
  String tokensInputAudioCount(String count) {
    return 'Input audio: $count';
  }

  @override
  String tokensOutputAudioCount(String count) {
    return 'Output audio: $count';
  }

  @override
  String get tokensNoUsage => 'No token usage reported yet';

  @override
  String get tokensTurnHint => 'Tokens used in this turn';

  @override
  String serverBalance(String value) {
    return 'Balance: $value';
  }

  @override
  String serverSpend(String value) {
    return 'Spend: $value';
  }

  @override
  String get serverBalanceUnavailable => 'Balance unavailable';

  @override
  String get serverBalanceHint =>
      'Balance and spending are provided by the aiui.services server.';

  @override
  String get serverRefresh => 'Refresh';

  @override
  String serverIdentity(String name) {
    return 'Server: $name';
  }

  @override
  String serverIdentityVersion(String name, String version) {
    return 'Server: $name · $version';
  }

  @override
  String serverAccountStatus(String status) {
    return 'Status: $status';
  }

  @override
  String get serverNoApiKey => 'No API key';

  @override
  String get serverNoApiKeyHint =>
      'Set AIUI_SERVER_API_TOKEN (or a debug secret) to load the server account.';

  @override
  String get serverRegisterPrompt => 'Not registered on the server.';

  @override
  String get serverRegisterAction => 'Register';

  @override
  String get serverAccountError => 'Account error. Try again from Settings.';

  @override
  String get serverNotConfigured => 'Not connected to aiui.services';

  @override
  String get serverNotConfiguredHint =>
      'Server account data appears when the app runs against an aiui.services server.';

  @override
  String get serverSetupMessage => 'Server not configured.';

  @override
  String get serverSetupAction => 'Setup';

  @override
  String get serverSettingsTitle => 'Server settings';

  @override
  String get serverSettingsAddress => 'Server address';

  @override
  String get serverSettingsToken => 'Token';

  @override
  String get serverSettingsNoToken => 'No token';

  @override
  String get serverSettingsRefreshToken => 'Refresh token';

  @override
  String get serverSettingsGetToken => 'Get token';

  @override
  String get serverOpenSettings => 'Open server settings';

  @override
  String get serverLoading => 'Loading server data…';

  @override
  String get serverErrorNetwork => 'Server unreachable';

  @override
  String get serverErrorUnauthorized => 'Invalid or expired API key';

  @override
  String get serverErrorServer => 'Server error';

  @override
  String get serverErrorProtocol => 'Unexpected server response';

  @override
  String serverErrorDetail(String code, String message) {
    return '$code: $message';
  }

  @override
  String serverRecentSpend(String value) {
    return 'Recent spend: $value';
  }

  @override
  String serverLedgerSummary(String count) {
    return '$count history entries';
  }

  @override
  String serverLedgerLatest(String kind, String amount) {
    return 'Latest $kind: $amount';
  }

  @override
  String get serverLedgerUnavailable => 'Spending history unavailable';

  @override
  String get serverDevicesTitle => 'Connected Xiaozhi devices';

  @override
  String get serverAuthorizeTitle => 'Authorize Xiaozhi device…';

  @override
  String get serverAuthorizeCodeLabel => 'Code';

  @override
  String get serverAuthorizeCodeHint => '123456';

  @override
  String get serverAuthorizeMacLabel => 'MAC';

  @override
  String get serverAuthorizeMacHint => 'xx:xx:xx:xx:xx:xx';

  @override
  String get serverAuthorizeCodeAction => 'Authorize by code';

  @override
  String get serverAuthorizeMacAction => 'Authorize by MAC';

  @override
  String get serverAuthorizeInvalidCode => 'Enter a six-digit code.';

  @override
  String get serverAuthorizeInvalidMac =>
      'Enter a MAC address like xx:xx:xx:xx:xx:xx.';

  @override
  String get serverAuthorizeInvalidInput => 'Invalid code or MAC';

  @override
  String get serverAuthorizeNotFound => 'No request from this device';

  @override
  String get serverAuthorizeSuccess => 'Device authorized.';

  @override
  String get serverAuthorizeTokenExpired =>
      'Your sign-in has expired — sign in again.';

  @override
  String get serverDevicesEmpty => 'No connected devices.';

  @override
  String get serverDevicesNever => 'never';

  @override
  String serverDevicesLastSeen(String time) {
    return 'Last seen: $time';
  }

  @override
  String get serverDevicesRefresh => 'Refresh';

  @override
  String get serverDevicesConnectLog => 'View connection log';

  @override
  String get serverConnectLogTitle => 'Connection log';

  @override
  String get serverConnectLogEmpty => 'No connection attempts yet.';

  @override
  String get serverConnectLogVoiceRecognized => 'Voice recognized';

  @override
  String get serverConnectLogNoVoices => 'No voice recognized';

  @override
  String get serverConnectLogWakeWordNoMatch => 'Wake word not recognized';

  @override
  String get serverConnectLogWakeWordRecognized => 'Wake word recognized';

  @override
  String get serverConnectLogDetectionDisabled => 'Recognition disabled';

  @override
  String get serverConnectLogSttFailed => 'Speech recognition error';

  @override
  String get serverConnectLogTranscript => 'Transcript';

  @override
  String serverConnectLogRouted(String account) {
    return 'Routed to $account';
  }

  @override
  String get serverConnectLogDropped => 'Dropped';

  @override
  String get serverConnectLogCheckedAccounts => 'Checked accounts';

  @override
  String get serverDeviceTokens => 'tokens used';

  @override
  String get serverDevicesNoServerTitle => 'Server is not connected';

  @override
  String get serverDevicesNoServerHint =>
      'Connect to the server and sign in to manage Xiaozhi devices.';

  @override
  String get serverDeviceRemoveAction => 'Remove';

  @override
  String get serverDeviceRemoveTitle => 'Remove device?';

  @override
  String serverDeviceRemoveConfirm(String mac) {
    return 'Remove Xiaozhi device $mac? Its access token will be invalidated.';
  }

  @override
  String get serverDeviceSharedBadge => 'Shared with you';

  @override
  String get serverDeviceSharedHint =>
      'Not your device — shared by another account.';

  @override
  String get serverDeviceDetachAction => 'Detach';

  @override
  String get serverDeviceDetachTitle => 'Detach shared device?';

  @override
  String get serverDeviceDetachConfirm =>
      'This removes the device from your account.';

  @override
  String get serverMusicTitle => 'Uploaded recordings';

  @override
  String get serverMusicUpload => 'Upload recordings';

  @override
  String get serverMusicSelectFiles => 'Select files';

  @override
  String get serverMusicSelectFolder => 'Select folder';

  @override
  String serverMusicUploaded(int count) {
    return 'Uploaded $count recordings';
  }

  @override
  String serverMusicUploadProgress(int done, int total) {
    return 'Uploading $done of $total';
  }

  @override
  String get serverMusicEmpty => 'No recordings uploaded yet.';

  @override
  String get serverMusicDeleteTitle => 'Delete recording?';

  @override
  String get serverMusicDeleteAction => 'Delete';

  @override
  String get accountStartTitle => 'Account setup';

  @override
  String get accountStartNewDeviceMessage =>
      'aiui can use external services: AI models and MCP servers. This requires an electronic recovery key and an account on the server. There is also an offline mode that processes everything locally on this device — for advanced users.';

  @override
  String get accountStartNewUser => 'New user';

  @override
  String get accountStartEnterKey => 'Existing user: enter key';

  @override
  String get accountStartLoadConfig => 'Load configuration from file…';

  @override
  String get accountStartLoadConfigPrefix =>
      'If you already have a saved configuration file, ';

  @override
  String get accountStartLoadConfigLink => 'load it';

  @override
  String get accountStartLoadConfigSuffix => '.';

  @override
  String get accountStartReuseEmailNote =>
      'If you already registered on the server but did not save your recovery key, choose “New user” and use the same e-mail address.';

  @override
  String get accountCopy => 'Copy';

  @override
  String get accountCopied => 'Copied to the clipboard.';

  @override
  String get accountCopyUnavailable =>
      'Copy is not available here — select the words and copy them manually.';

  @override
  String get accountDone => 'Done';

  @override
  String get accountWorking => 'Working…';

  @override
  String get accountKeySaved => 'The recovery key was saved on this device.';

  @override
  String get accountKeySaveFailed => 'The recovery key could not be saved.';

  @override
  String get accountRetry => 'Retry';

  @override
  String get accountNoKeyPanel =>
      'Create a recovery key to save settings, register on the server and move your data.';

  @override
  String get accountCreateKeyNow => 'Create key';

  @override
  String get accountNewUserTitle => 'New recovery key';

  @override
  String get accountNewUserIntro =>
      'A new recovery key was created for this device. It is the only way to restore your account and data.';

  @override
  String get accountNewUserWarning =>
      'Write down these 12 words and keep them in a safe place. Anyone who has them can access your account. You can view them later in Settings.';

  @override
  String get accountNewUserViewNow => 'View now';

  @override
  String get accountNewUserHide => 'Hide';

  @override
  String get accountNewUserNotSavedWarning =>
      'The recovery key is not saved. If you close this window without writing it down, it will be lost.';

  @override
  String get accountNewUserRegisterPrompt =>
      'You can register an account on the server now, or do it later. Registration is optional.';

  @override
  String get accountNewUserRegisterButton => 'Enter an e-mail to register…';

  @override
  String get accountNewUserSkip => 'Continue without registration';

  @override
  String get accountNoServerTitle => 'Not connected to a server';

  @override
  String get accountNoServerMessage =>
      'You created a new recovery key and a local configuration on this device, but you are not connected to any server. Without an aiui-compatible server the app cannot work. You can connect to a server later in Settings.';

  @override
  String get accountNoServerExternal =>
      'Alternatively, you can configure your own external AI models and MCP servers.';

  @override
  String get accountConfigureServerNow => 'Configure server now';

  @override
  String get accountOkClose => 'OK, close this window';

  @override
  String get accountRecoveryEntryTitle => 'Enter recovery key';

  @override
  String get accountRecoveryEntryHint => 'Enter your 12 words in order.';

  @override
  String get accountRecoveryEntryInvalidWord => 'Unknown word';

  @override
  String get accountRecoveryEntryChecksumInvalid =>
      'The words do not form a valid recovery key. Check the order and spelling.';

  @override
  String get accountRecoveryEntryIncomplete => 'Enter all 12 words.';

  @override
  String get accountRecoveryEntryHasAccount =>
      'I have an account on the server';

  @override
  String get accountRecoveryEntryContinue => 'Continue';

  @override
  String get accountRecoveryEntryChecking =>
      'Checking the account on the server…';

  @override
  String get accountRecoveryEntryUnknownKey =>
      'The server does not know this recovery key. You can register it as a new user.';

  @override
  String accountRecoveryEntryWordHint(int number) {
    return 'Word $number';
  }

  @override
  String get accountRegisterTitle => 'Register on the server';

  @override
  String get accountRegisterExplanation =>
      'Enter an e-mail to register this recovery key on the server. You can also do this later.';

  @override
  String get accountRegisterEmailLabel => 'E-mail';

  @override
  String get accountRegisterEmailRequired => 'Enter an e-mail address.';

  @override
  String get accountRegisterEmailInvalid => 'Enter a valid e-mail address.';

  @override
  String get accountRegisterSubmit => 'Register';

  @override
  String get accountAuthActive => 'Signed in to the server.';

  @override
  String get accountAuthEmailSent =>
      'Check your e-mail to confirm the registration.';

  @override
  String get accountEmailSentTitle => 'Check your e-mail';

  @override
  String accountEmailSentBody(String email) {
    return 'We sent a confirmation e-mail to $email. Check your inbox and follow the instructions in the e-mail to complete registration.';
  }

  @override
  String get accountAuthRegistrationRequired =>
      'An e-mail address is required to register this key.';

  @override
  String get accountConfirmedRegistration => 'I\'ve confirmed registration';

  @override
  String get accountAuthConfirmRegistration =>
      'This recovery key is already awaiting confirmation. Check your e-mail.';

  @override
  String accountAuthConfirmRegistrationWait(int seconds) {
    return 'This recovery key is already awaiting confirmation. Try again in $seconds s.';
  }

  @override
  String get accountAuthWaitToChangeEmail =>
      'A different e-mail address was requested for this key recently. Try again later.';

  @override
  String accountAuthWaitToChangeEmailWait(int seconds) {
    return 'A different e-mail address was requested for this key recently. Try again in $seconds s.';
  }

  @override
  String get accountAuthInvalidSignature =>
      'The server rejected the recovery key signature.';

  @override
  String accountAuthRateLimited(int seconds) {
    return 'Too many requests. Try again in $seconds s.';
  }

  @override
  String get accountAuthRateLimitedNoWait =>
      'Too many requests. Try again later.';

  @override
  String get accountAuthEmailKnown =>
      'This e-mail is already known. If it belongs to you, enter this device\'s recovery key instead.';

  @override
  String get accountAuthNonceInvalid =>
      'The security challenge expired. Try again.';

  @override
  String get accountAuthUnauthorized =>
      'The server rejected the request. Try again.';

  @override
  String accountAuthNetwork(String address) {
    return 'The server $address could not be reached. Check the connection and try again.';
  }

  @override
  String get accountAuthProtocol =>
      'The server returned an unexpected response.';

  @override
  String accountAuthHttpError(int status) {
    return 'The server reported an error (HTTP $status).';
  }

  @override
  String get accountAuthUnsupportedAlgorithm =>
      'The server does not support any signing algorithm available on this device.';

  @override
  String get accountAuthNoKey =>
      'No recovery key is configured on this device.';

  @override
  String get accountAuthLimit => 'A server limit was reached. Try again later.';

  @override
  String accountAuthGeneric(String code) {
    return 'The request failed ($code).';
  }

  @override
  String get accountAuthSuspended => 'This account is suspended.';

  @override
  String get accountAuthDeleted => 'This account was deleted.';

  @override
  String get accountStateUnconfigured => 'No recovery key';

  @override
  String get accountStateUnregistered => 'Not registered on the server';

  @override
  String get accountStatePending => 'Awaiting e-mail confirmation';

  @override
  String get accountStateActive => 'Registered';

  @override
  String get accountStateSuspended => 'Suspended';

  @override
  String get accountStateDeleted => 'Deleted';

  @override
  String get accountStateError => 'Error';

  @override
  String get accountSettingsTitle => 'Account';

  @override
  String accountSettingsStateLabel(String state) {
    return 'Account state: $state';
  }

  @override
  String get accountSettingsNameLabel => 'Display name';

  @override
  String get accountSettingsNameRequired => 'Enter a display name.';

  @override
  String get accountSettingsTimezoneLabel => 'Timezone';

  @override
  String get accountSettingsTimezoneUnset => 'Not set';

  @override
  String get accountSettingsLocationLabel => 'Location';

  @override
  String get accountSettingsRegister => 'Register on the server';

  @override
  String get accountSettingsShowKey => 'Show recovery key';

  @override
  String get accountSettingsEnterKey => 'Enter recovery key';

  @override
  String get accountSettingsSignIn => 'Sign in to the server';

  @override
  String get accountReRegisterLink => 'Re-register with other e-mail';

  @override
  String get accountReRegisterTitle => 'Re-register with another e-mail';

  @override
  String get accountReRegisterContinue => 'I understand, continue';

  @override
  String get accountReRegisterWarningPrefix =>
      'You are already registered on the server. Registering again will transfer your account to a new account, but that requires a transfer confirmation from the old account. If you no longer have access to the old e-mail, the transfer will not be possible. In that case you can ';

  @override
  String get accountReRegisterWarningNewKey => 'create a new recovery key';

  @override
  String get accountReRegisterWarningSuffix =>
      ' and register with a new account.';

  @override
  String get accountSettingsShowKeyTitle => 'Your recovery key';

  @override
  String get accountSettingsShowKeyWarning =>
      'These words are the only way to restore your account. Do not show them to anyone.';

  @override
  String get accountSettingsShowKeyMissing =>
      'No recovery key is stored on this device.';

  @override
  String get accountSettingsShowKeyFailed =>
      'The stored recovery key could not be read.';

  @override
  String get settingsDangerZone => 'Danger zone';

  @override
  String get settingsDeleteAll => 'Delete all settings on this device';

  @override
  String get deleteAllTitle => 'Delete all data?';

  @override
  String get deleteAllWarning =>
      'All data will be deleted from this device (settings, keys and everything else).';

  @override
  String get deleteAllNote =>
      'You can save the configuration file first. If you use a server, the configuration is saved there and restored when you enter the recovery key.';

  @override
  String get deleteAllViewKey => 'View key';

  @override
  String get deleteAllConfirm => 'Yes, delete everything';

  @override
  String deleteAllFailed(String message) {
    return 'Some data could not be deleted: $message';
  }

  @override
  String get actionHelp => 'Help';

  @override
  String get helpRegisterTitle => 'About server registration';

  @override
  String get helpRegisterBody =>
      'Registering on an aiui-compatible server links your recovery key to an account identified by your e-mail. The account holds your balance and lets you save your settings to the server and restore them on another device by entering the same recovery key. Registration is optional — without it the app still works locally.';

  @override
  String get helpRecoveryKeyTitle => 'About the recovery key';

  @override
  String get helpRecoveryKeyBody =>
      'The recovery key is a 12-word phrase that identifies your account across devices. Write it down and keep it safe — it is the only way to restore your account and data, and anyone who has it can access your account.';

  @override
  String get helpNewUserTitle => 'About the recovery key';

  @override
  String get helpNoServerTitle => 'About servers';

  @override
  String get helpNoServerBody =>
      'The app can connect to an aiui-compatible server to store settings, register an account and sync across devices. Without a server the app still runs locally.';

  @override
  String get accountRegisterWarningPrefix =>
      'If you already have an account, do not register it again — this detaches all your other devices and their data is lost. Instead, ';

  @override
  String get accountRegisterWarningSuffix => '.';

  @override
  String get accountAuthEmailKnownPrefix =>
      'This e-mail is already known. If it belongs to you, ';

  @override
  String get accountAuthEmailKnownSuffix => ' instead.';

  @override
  String get accountEnterRecoveryKeyLink =>
      'enter your recovery key on this device';

  @override
  String get accountRegisterViewKeyPrefix => 'You can ';

  @override
  String get accountRegisterViewKeyLink => 'view your current recovery key';

  @override
  String get accountRegisterViewKeySuffix => '.';

  @override
  String get settingsSoundTitle => 'Sound';

  @override
  String get settingsSoundSettings => 'Sound settings';

  @override
  String get settingsPlaybackDevice => 'Playback device';

  @override
  String get settingsRecordingDevice => 'Recording device';

  @override
  String get settingsDefaultDevice => 'Default device';

  @override
  String get settingsUnknownDevice => 'Unknown device';

  @override
  String get settingsTestSpeaker => 'Test speaker';

  @override
  String get settingsTestMicrophone => 'Test microphone';

  @override
  String get settingsStopTestMicrophone => 'Stop microphone test';

  @override
  String get settingsMicrophoneLevel => 'Microphone level';

  @override
  String get settingsSoundTestFailed => 'The sound test failed.';

  @override
  String get settingsSoundChangeFailed => 'The sound setting was not saved.';

  @override
  String get settingsNoDevices => 'No devices found';

  @override
  String get settingsSoundSecureContext =>
      'The microphone requires a secure context (HTTPS or localhost).';

  @override
  String get settingsSoundPermissionDenied =>
      'Microphone permission was denied. Allow it in the browser: address-bar lock → Site settings → Microphone → Allow.';

  @override
  String get settingsSoundRequestPermission => 'Request microphone permission';

  @override
  String get recoveryQrShow => 'Show QR code';

  @override
  String get recoveryQrTitle => 'Recovery key QR code';

  @override
  String get recoveryQrHint =>
      'Scan this code on another device to enter the recovery key.';

  @override
  String get recoveryQrScan => 'Scan QR code';

  @override
  String get recoveryQrScanTitle => 'Scan recovery key';

  @override
  String get recoveryQrScanHint =>
      'Point the camera at the recovery key QR code.';

  @override
  String get recoveryQrInvalid => 'This QR code is not a valid recovery key.';

  @override
  String get recoveryQrCameraUnavailable => 'The camera is not available.';

  @override
  String get recoveryQrPickImage => 'Choose image';

  @override
  String get recoveryQrWarning =>
      'This code is secret and gives full access to your account. Only show it to a trusted device.';

  @override
  String get panelFinishSetup => 'Finish setup';

  @override
  String get panelBalance => 'Top up balance';

  @override
  String get finishSetupMessage =>
      'Complete the required setup to start using the app.';

  @override
  String get finishSetupRegister => 'Register on the server';

  @override
  String get finishSetupCheckStatus => 'Check registration status';

  @override
  String get finishSetupRequestNewKey => 'Request new key';

  @override
  String get finishSetupEmailSent =>
      'The letter has been sent — check your e-mail.';

  @override
  String get finishSetupOtherEmailPrefix => 'You can ';

  @override
  String get finishSetupOtherEmailLink => 'set another e-mail';

  @override
  String get finishSetupOtherEmailSuffix => '.';

  @override
  String get finishSetupKeyCreatedTitle => 'Key created';

  @override
  String get finishSetupKeyCreatedBody =>
      'A new recovery key has been created and saved on this device.';

  @override
  String get finishSetupViewKeyPrefix => 'You can ';

  @override
  String get finishSetupViewKeyLink => 'view key';

  @override
  String get finishSetupViewKeySuffix => '.';

  @override
  String get balancePanelEmpty =>
      'Your balance is empty. Top it up to continue using the server.';

  @override
  String get balancePanelLow =>
      'Your balance is low. Top it up to continue using the server.';

  @override
  String get balanceTopUpAction => 'Top up';

  @override
  String get balanceTopUpDebugStub =>
      'The app is currently in debug mode; contact the developer.';

  @override
  String get settingsVadTitle => 'VAD';

  @override
  String get settingsVadMinSpeech => 'Minimum speech duration (ms)';

  @override
  String get settingsVadSilence => 'Silence duration (ms)';

  @override
  String get settingsVadHelpTitle => 'About voice activity detection';

  @override
  String get settingsVadHelpBody =>
      'Minimum speech duration: how long speech must be heard before the system treats it as the start of a message; short noises are filtered out. Silence duration: how long silence must last before the system treats the message as finished; this pause ends a message.';

  @override
  String get menuSpeakers => 'Speaker recognition…';

  @override
  String get speakerTitle => 'Speaker recognition';

  @override
  String get speakerConfigUnavailable =>
      'The configuration is unavailable, so voices cannot be edited.';

  @override
  String get speakerEmpty =>
      'No voices yet. Add a voice to store speaker samples.';

  @override
  String get speakerAddVoice => 'Add voice';

  @override
  String get speakerAddVoiceTitle => 'Add voice';

  @override
  String get speakerRenameTitle => 'Rename voice';

  @override
  String get speakerNameLabel => 'Voice name';

  @override
  String get speakerNameRequired => 'Enter a voice name.';

  @override
  String get speakerRename => 'Rename';

  @override
  String get speakerStorageServer => 'Server';

  @override
  String get speakerStorageLocal => 'Local';

  @override
  String get speakerStorageBoth => 'Server and local';

  @override
  String speakerSampleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count samples',
      one: '1 sample',
      zero: 'No samples',
    );
    return '$_temp0';
  }

  @override
  String get speakerMinSamplesNote =>
      '3 or more samples are needed for recognition.';

  @override
  String get speakerAddSample => 'Add sample';

  @override
  String speakerSampleTitle(String name) {
    return 'Record a sample — $name';
  }

  @override
  String speakerSampleHint(String minSeconds, String maxSeconds) {
    return 'Speak clearly for at least $minSeconds s (maximum $maxSeconds s).';
  }

  @override
  String get speakerSampleStop => 'Stop';

  @override
  String get speakerSampleRetry => 'Record again';

  @override
  String speakerSampleElapsed(String elapsed, String max) {
    return '$elapsed / $max s';
  }

  @override
  String speakerSampleTooShort(String seconds) {
    return 'The sample is too short. Record at least $seconds s.';
  }

  @override
  String get speakerSampleAnalysisFailed => 'The sample could not be analyzed.';

  @override
  String speakerSampleUploadFailed(String message) {
    return 'The sample could not be saved to the server: $message';
  }

  @override
  String get speakerTestButton => 'Test recognition';

  @override
  String get speakerTestTitle => 'Test voice recognition';

  @override
  String get speakerTestHint => 'Press Record, say something, then press Stop.';

  @override
  String get speakerTestRecord => 'Record';

  @override
  String speakerTestRecognized(String name) {
    return 'Recognized: $name';
  }

  @override
  String speakerTestConfidence(int percent) {
    return 'Confidence: $percent%';
  }

  @override
  String speakerTestDuration(String seconds) {
    return 'Duration: $seconds s';
  }

  @override
  String get speakerTestUnknown => 'No voice recognized';

  @override
  String get speakerTestRetry => 'Record again';

  @override
  String get speakerTestTooShort => 'The recording was too short.';

  @override
  String get speakerTestNoVoices => 'Enroll a voice first';

  @override
  String get speakerEraseSamples => 'Erase all samples';

  @override
  String get speakerDelete => 'Delete voice';

  @override
  String get speakerSaveConfigToServer => 'Save configuration to server';

  @override
  String get speakerSampleProcessing => 'Processing sample…';

  @override
  String speakerServerDeleteFailed(String message) {
    return 'The server copy could not be deleted: $message';
  }

  @override
  String get serverDeviceShareAction => 'Share';

  @override
  String get serverDeviceShareTitle => 'Share device';

  @override
  String get serverDeviceShareBody =>
      'Give this 6-digit code to the other account. It expires in 15 minutes.';

  @override
  String get serverDeviceMultiAccount => 'Multi-account';

  @override
  String get serverAuthorizeShareAction => 'Authorize by share code';

  @override
  String get serverRecognitionShareBody =>
      'To share a device, enable voice recognition or use wake-word recognition — configure this on the client.';

  @override
  String get serverRecognitionRecipientBody =>
      'To be recognized on this device, enable voice detection and add voices, and/or add wake words for detection.';

  @override
  String get serverRecognitionOk => 'OK';

  @override
  String get serverRecognitionEnableLink =>
      'enable voice recognition on this account';

  @override
  String get serverRecognitionAddVoicesLink =>
      'enable voice detection and add voices';

  @override
  String get serverRecognitionAddWakeWordsLink =>
      'add wake words for detection';

  @override
  String serverRecognitionEnableFailed(String message) {
    return 'Voice recognition could not be enabled: $message';
  }

  @override
  String get serverRecognitionEnableNotSaved =>
      'The setting was not saved to the server.';

  @override
  String get settingsSpeakerRecognitionTitle => 'Speaker recognition';

  @override
  String get settingsSpeakerRecognitionLocal => 'Local recognition';

  @override
  String get settingsSpeakerRecognitionServer => 'Server recognition';

  @override
  String get settingsSpeakerRecognitionNoServerHint =>
      'Connect to an AIUI server to change this setting.';

  @override
  String get settingsSpeakerRecognitionHelpTitle => 'About speaker recognition';

  @override
  String get settingsSpeakerRecognitionHelpBody =>
      'Local recognition identifies speakers on this device. Server recognition identifies speakers on the AIUI server for shared devices. The two switches are independent.';

  @override
  String settingsSpeakerRecognitionSaveFailed(String message) {
    return 'The server setting could not be saved: $message';
  }

  @override
  String get xiaozhiDetectionTitle => 'Xiaozhi detection';

  @override
  String get xiaozhiDetectByVoice => 'By voice';

  @override
  String get xiaozhiDetectByWakeWord => 'By wake word';

  @override
  String get xiaozhiWakeWordLabel => 'Wake word';

  @override
  String get xiaozhiWakeWordHint => 'Phrase that wakes the device.';

  @override
  String get xiaozhiDetectionNoServer =>
      'Connect to an AIUI server to change these settings.';

  @override
  String get xiaozhiDropUnrecognized =>
      'Close the connection when the client isn\'t recognized';
}
