// ignore_for_file: deprecated_member_use, depend_on_referenced_packages
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_yue.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ru'),
    Locale('yue'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'aiui'**
  String get appTitle;

  /// No description provided for @actionOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get actionOk;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get actionAllow;

  /// No description provided for @actionReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get actionReject;

  /// No description provided for @actionSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get actionSend;

  /// No description provided for @menuSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings…'**
  String get menuSettings;

  /// No description provided for @menuSave.
  ///
  /// In en, this message translates to:
  /// **'Save configuration…'**
  String get menuSave;

  /// No description provided for @menuLoad.
  ///
  /// In en, this message translates to:
  /// **'Load configuration…'**
  String get menuLoad;

  /// No description provided for @menuCodices.
  ///
  /// In en, this message translates to:
  /// **'Codices…'**
  String get menuCodices;

  /// No description provided for @menuMcp.
  ///
  /// In en, this message translates to:
  /// **'MCP servers…'**
  String get menuMcp;

  /// No description provided for @menuServer.
  ///
  /// In en, this message translates to:
  /// **'Server operations…'**
  String get menuServer;

  /// No description provided for @codexTitle.
  ///
  /// In en, this message translates to:
  /// **'Codex editor'**
  String get codexTitle;

  /// No description provided for @codexLocal.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get codexLocal;

  /// No description provided for @codexServer.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get codexServer;

  /// No description provided for @codexDefault.
  ///
  /// In en, this message translates to:
  /// **'Default codex'**
  String get codexDefault;

  /// No description provided for @codexServerDefault.
  ///
  /// In en, this message translates to:
  /// **'Server default codex'**
  String get codexServerDefault;

  /// No description provided for @codexAdd.
  ///
  /// In en, this message translates to:
  /// **'Add codex'**
  String get codexAdd;

  /// No description provided for @codexEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit codex'**
  String get codexEdit;

  /// No description provided for @codexDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get codexDelete;

  /// No description provided for @codexDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete codex?'**
  String get codexDeleteTitle;

  /// No description provided for @codexDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Delete the codex \"{id}\"?'**
  String codexDeleteBody(String id);

  /// No description provided for @codexId.
  ///
  /// In en, this message translates to:
  /// **'ID'**
  String get codexId;

  /// No description provided for @codexDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get codexDescription;

  /// No description provided for @codexBody.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get codexBody;

  /// No description provided for @codexPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get codexPreview;

  /// No description provided for @codexSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get codexSource;

  /// No description provided for @codexCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy body'**
  String get codexCopy;

  /// No description provided for @codexPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste body'**
  String get codexPaste;

  /// No description provided for @codexFromFile.
  ///
  /// In en, this message translates to:
  /// **'Load body from file…'**
  String get codexFromFile;

  /// No description provided for @codexSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get codexSave;

  /// No description provided for @codexDuplicateId.
  ///
  /// In en, this message translates to:
  /// **'This ID is already used.'**
  String get codexDuplicateId;

  /// No description provided for @codexIdRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an ID.'**
  String get codexIdRequired;

  /// No description provided for @codexServerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Connect to a server to edit server codexes.'**
  String get codexServerUnavailable;

  /// No description provided for @codexServerSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the server codexes.'**
  String get codexServerSyncFailed;

  /// No description provided for @codexSaved.
  ///
  /// In en, this message translates to:
  /// **'Codex saved.'**
  String get codexSaved;

  /// No description provided for @codexEmpty.
  ///
  /// In en, this message translates to:
  /// **'No codexes yet.'**
  String get codexEmpty;

  /// No description provided for @codexHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'About codexes'**
  String get codexHelpTitle;

  /// No description provided for @codexHelpBody.
  ///
  /// In en, this message translates to:
  /// **'A codex is the role and initial instructions for the model. The id and description are for you; the body is sent to the model and may use markdown. The model can switch codexes during a conversation.'**
  String get codexHelpBody;

  /// No description provided for @dialogConfigUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration unavailable'**
  String get dialogConfigUnavailableTitle;

  /// No description provided for @dialogConfigUnavailableSaveMessage.
  ///
  /// In en, this message translates to:
  /// **'The stored configuration is not usable; save is disabled.'**
  String get dialogConfigUnavailableSaveMessage;

  /// No description provided for @dialogConfigUnavailableRepairMessage.
  ///
  /// In en, this message translates to:
  /// **'The stored configuration is not usable; repair it from Settings.'**
  String get dialogConfigUnavailableRepairMessage;

  /// No description provided for @dialogConfigNotExportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration not exported'**
  String get dialogConfigNotExportedTitle;

  /// No description provided for @dialogConfigExportFailed.
  ///
  /// In en, this message translates to:
  /// **'The configuration could not be exported.'**
  String get dialogConfigExportFailed;

  /// No description provided for @saveOutcomeSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved through the platform dialog.'**
  String get saveOutcomeSaved;

  /// No description provided for @saveOutcomeCancelled.
  ///
  /// In en, this message translates to:
  /// **'The save dialog was cancelled; nothing changed.'**
  String get saveOutcomeCancelled;

  /// No description provided for @saveOutcomeFailed.
  ///
  /// In en, this message translates to:
  /// **'The platform save dialog failed.'**
  String get saveOutcomeFailed;

  /// No description provided for @saveOutcomeNotRequested.
  ///
  /// In en, this message translates to:
  /// **'No save dialog was requested.'**
  String get saveOutcomeNotRequested;

  /// No description provided for @storedOnlySaved.
  ///
  /// In en, this message translates to:
  /// **'saved file only; the document was not changed'**
  String get storedOnlySaved;

  /// No description provided for @storedUnchanged.
  ///
  /// In en, this message translates to:
  /// **'unchanged'**
  String get storedUnchanged;

  /// No description provided for @appliedUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Applied settings: unchanged. Saving does not apply or activate settings.'**
  String get appliedUnchanged;

  /// No description provided for @documentRevision.
  ///
  /// In en, this message translates to:
  /// **'Document revision: {revision}'**
  String documentRevision(String revision);

  /// No description provided for @dialogConfigSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration saved'**
  String get dialogConfigSavedTitle;

  /// No description provided for @dialogConfigExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration export'**
  String get dialogConfigExportTitle;

  /// No description provided for @dialogImportRefusedTitle.
  ///
  /// In en, this message translates to:
  /// **'Import refused'**
  String get dialogImportRefusedTitle;

  /// No description provided for @importTooLargeMessage.
  ///
  /// In en, this message translates to:
  /// **'The selected file exceeds the configured import size limit. Nothing changed.'**
  String get importTooLargeMessage;

  /// No description provided for @candidateRefused.
  ///
  /// In en, this message translates to:
  /// **'The candidate was refused.'**
  String get candidateRefused;

  /// No description provided for @nothingChangedMessage.
  ///
  /// In en, this message translates to:
  /// **'Nothing changed: the stored document and the active settings were not modified.'**
  String get nothingChangedMessage;

  /// No description provided for @importReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review configuration import'**
  String get importReviewTitle;

  /// No description provided for @importFileLabel.
  ///
  /// In en, this message translates to:
  /// **'File: {fileName}'**
  String importFileLabel(String fileName);

  /// No description provided for @importWholeDocument.
  ///
  /// In en, this message translates to:
  /// **'Whole-document import: this replaces the entire configuration.'**
  String get importWholeDocument;

  /// No description provided for @importMigrated.
  ///
  /// In en, this message translates to:
  /// **'The source was migrated to the current version.'**
  String get importMigrated;

  /// No description provided for @importChangesHeader.
  ///
  /// In en, this message translates to:
  /// **'Changes (paths only; values are never shown):'**
  String get importChangesHeader;

  /// No description provided for @importAddedPaths.
  ///
  /// In en, this message translates to:
  /// **'Added: {paths}'**
  String importAddedPaths(String paths);

  /// No description provided for @importChangedPaths.
  ///
  /// In en, this message translates to:
  /// **'Changed: {paths}'**
  String importChangedPaths(String paths);

  /// No description provided for @importRemovedPaths.
  ///
  /// In en, this message translates to:
  /// **'Removed: {paths}'**
  String importRemovedPaths(String paths);

  /// No description provided for @importNoChanges.
  ///
  /// In en, this message translates to:
  /// **'No effective value changes.'**
  String get importNoChanges;

  /// No description provided for @importPreservedInert.
  ///
  /// In en, this message translates to:
  /// **'Preserved inert extensions (kept, never executed): {paths}'**
  String importPreservedInert(String paths);

  /// No description provided for @importMcpUnapproved.
  ///
  /// In en, this message translates to:
  /// **'MCP servers introduced by this import stay unapproved and are not connected until you approve them.'**
  String get importMcpUnapproved;

  /// No description provided for @importApplyAdvisory.
  ///
  /// In en, this message translates to:
  /// **'The apply policy reported by the library is advisory for a whole-document import: a reload or restart may be required even when the library reports that the configuration was applied.'**
  String get importApplyAdvisory;

  /// No description provided for @importReplaceConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Replace configuration'**
  String get importReplaceConfiguration;

  /// No description provided for @importStoredTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration import stored'**
  String get importStoredTitle;

  /// No description provided for @configNotStored.
  ///
  /// In en, this message translates to:
  /// **'The configuration was not stored.'**
  String get configNotStored;

  /// No description provided for @storedYes.
  ///
  /// In en, this message translates to:
  /// **'Stored: yes.'**
  String get storedYes;

  /// No description provided for @applyHostFailed.
  ///
  /// In en, this message translates to:
  /// **'Applied: the host application handler failed after the write.'**
  String get applyHostFailed;

  /// No description provided for @applyLibraryReports.
  ///
  /// In en, this message translates to:
  /// **'Applied: the library reports {state}; for a whole-document import this report is advisory and a reload or restart may still be required.'**
  String applyLibraryReports(String state);

  /// No description provided for @applyUnknownState.
  ///
  /// In en, this message translates to:
  /// **'an unknown state'**
  String get applyUnknownState;

  /// No description provided for @storedEditorRereadFailed.
  ///
  /// In en, this message translates to:
  /// **'Stored, but the editor could not re-read the document.'**
  String get storedEditorRereadFailed;

  /// No description provided for @preservedInertShort.
  ///
  /// In en, this message translates to:
  /// **'Preserved inert extensions: {paths}'**
  String preservedInertShort(String paths);

  /// No description provided for @screenUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Screen unavailable'**
  String get screenUnavailableTitle;

  /// No description provided for @screenNotRegistered.
  ///
  /// In en, this message translates to:
  /// **'No screen is registered for route \"{route}\".'**
  String screenNotRegistered(String route);

  /// No description provided for @screenBuilderNotWidget.
  ///
  /// In en, this message translates to:
  /// **'The screen builder for \"{route}\" did not return a Flutter widget.'**
  String screenBuilderNotWidget(String route);

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsRepairApplied.
  ///
  /// In en, this message translates to:
  /// **'The configuration was repaired and reopened. Restart the application to apply it to running services.'**
  String get settingsRepairApplied;

  /// No description provided for @settingsStillInvalidTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration still invalid'**
  String get settingsStillInvalidTitle;

  /// No description provided for @settingsValidityViolated.
  ///
  /// In en, this message translates to:
  /// **'Validity rules violated:'**
  String get settingsValidityViolated;

  /// No description provided for @settingsUnknownError.
  ///
  /// In en, this message translates to:
  /// **'Unknown error'**
  String get settingsUnknownError;

  /// No description provided for @settingsRepairFromFile.
  ///
  /// In en, this message translates to:
  /// **'Repair from file…'**
  String get settingsRepairFromFile;

  /// No description provided for @settingsStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage: {label}'**
  String settingsStorage(String label);

  /// No description provided for @settingsRevision.
  ///
  /// In en, this message translates to:
  /// **'Revision {revision}'**
  String settingsRevision(String revision);

  /// No description provided for @settingsStoredUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The stored configuration is unavailable'**
  String get settingsStoredUnavailable;

  /// No description provided for @settingsAppearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance and language'**
  String get settingsAppearanceTitle;

  /// No description provided for @settingsThemeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme mode'**
  String get settingsThemeMode;

  /// No description provided for @themeModeSystem.
  ///
  /// In en, this message translates to:
  /// **'As in system'**
  String get themeModeSystem;

  /// No description provided for @themeModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeModeLight;

  /// No description provided for @themeModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeModeDark;

  /// No description provided for @settingsThemePreset.
  ///
  /// In en, this message translates to:
  /// **'Theme preset'**
  String get settingsThemePreset;

  /// No description provided for @settingsPresetDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get settingsPresetDefault;

  /// No description provided for @themeSignal.
  ///
  /// In en, this message translates to:
  /// **'Signal'**
  String get themeSignal;

  /// No description provided for @themeAurora.
  ///
  /// In en, this message translates to:
  /// **'Aurora'**
  String get themeAurora;

  /// No description provided for @themeEmber.
  ///
  /// In en, this message translates to:
  /// **'Ember'**
  String get themeEmber;

  /// No description provided for @settingsDensity.
  ///
  /// In en, this message translates to:
  /// **'Density'**
  String get settingsDensity;

  /// No description provided for @densityComfortable.
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get densityComfortable;

  /// No description provided for @densityStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get densityStandard;

  /// No description provided for @densityCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get densityCompact;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'As in system'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsWorkingAreaWidth.
  ///
  /// In en, this message translates to:
  /// **'Working-area width share (%)'**
  String get settingsWorkingAreaWidth;

  /// No description provided for @settingsWorkingAreaThreshold.
  ///
  /// In en, this message translates to:
  /// **'Working-area pixel threshold'**
  String get settingsWorkingAreaThreshold;

  /// No description provided for @settingsResetAppearance.
  ///
  /// In en, this message translates to:
  /// **'Reset all appearance'**
  String get settingsResetAppearance;

  /// No description provided for @settingsResetThemeGroup.
  ///
  /// In en, this message translates to:
  /// **'Reset theme'**
  String get settingsResetThemeGroup;

  /// No description provided for @settingsResetLayoutGroup.
  ///
  /// In en, this message translates to:
  /// **'Reset layout'**
  String get settingsResetLayoutGroup;

  /// No description provided for @settingsResetLocalizationGroup.
  ///
  /// In en, this message translates to:
  /// **'Reset language'**
  String get settingsResetLocalizationGroup;

  /// No description provided for @settingsResetConversationGroup.
  ///
  /// In en, this message translates to:
  /// **'Reset conversation'**
  String get settingsResetConversationGroup;

  /// No description provided for @settingsCancelChanges.
  ///
  /// In en, this message translates to:
  /// **'Cancel unsaved appearance changes'**
  String get settingsCancelChanges;

  /// No description provided for @settingsCollapseAll.
  ///
  /// In en, this message translates to:
  /// **'Collapse all'**
  String get settingsCollapseAll;

  /// No description provided for @settingsExpandAll.
  ///
  /// In en, this message translates to:
  /// **'Expand all'**
  String get settingsExpandAll;

  /// No description provided for @settingsAdvancedMode.
  ///
  /// In en, this message translates to:
  /// **'Advanced settings'**
  String get settingsAdvancedMode;

  /// No description provided for @settingsSwitchSimple.
  ///
  /// In en, this message translates to:
  /// **'Switch to simple mode'**
  String get settingsSwitchSimple;

  /// No description provided for @settingsAllSettings.
  ///
  /// In en, this message translates to:
  /// **'All settings'**
  String get settingsAllSettings;

  /// No description provided for @settingsAllSettingsPanel.
  ///
  /// In en, this message translates to:
  /// **'All settings'**
  String get settingsAllSettingsPanel;

  /// No description provided for @settingsReturnSimple.
  ///
  /// In en, this message translates to:
  /// **'Return to simple mode'**
  String get settingsReturnSimple;

  /// No description provided for @settingsAdvancedWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'All settings'**
  String get settingsAdvancedWarningTitle;

  /// No description provided for @settingsAdvancedWarningBody.
  ///
  /// In en, this message translates to:
  /// **'This mode shows every setting, including dangerous ones. Changing them can break the application or cause loss of data and access.'**
  String get settingsAdvancedWarningBody;

  /// No description provided for @settingsAdvancedWarningConfirm.
  ///
  /// In en, this message translates to:
  /// **'OK, I understand the risk'**
  String get settingsAdvancedWarningConfirm;

  /// No description provided for @settingsAdvancedWarningCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsAdvancedWarningCancel;

  /// No description provided for @settingsSetModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Set mode'**
  String get settingsSetModeTitle;

  /// No description provided for @settingsModeIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose where sound and text are processed. A preset changes the graph and/or the MCP settings; the current mode is highlighted.'**
  String get settingsModeIntro;

  /// No description provided for @settingsModeOfflineWarning.
  ///
  /// In en, this message translates to:
  /// **'Offline work is a professional mode: you must add your own AI providers and models, otherwise the app cannot process sound or text.'**
  String get settingsModeOfflineWarning;

  /// No description provided for @settingsModeOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline work, own AI models'**
  String get settingsModeOffline;

  /// No description provided for @settingsModeLocalServer.
  ///
  /// In en, this message translates to:
  /// **'Local processing, model on the server'**
  String get settingsModeLocalServer;

  /// No description provided for @settingsModeServerFull.
  ///
  /// In en, this message translates to:
  /// **'All processing on the server'**
  String get settingsModeServerFull;

  /// No description provided for @settingsModeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Apply the \"{mode}\" mode?'**
  String settingsModeConfirmTitle(String mode);

  /// No description provided for @settingsModeConfirmBodyOffline.
  ///
  /// In en, this message translates to:
  /// **'The graph is kept as it is. The AIUI MCP is disabled and the server model node is switched off if present, so any manual graph edits are preserved.'**
  String get settingsModeConfirmBodyOffline;

  /// No description provided for @settingsModeConfirmBodyLocalServer.
  ///
  /// In en, this message translates to:
  /// **'The graph is replaced with the basic local graph (one server model node and one tool caller). The AIUI MCP is enabled and your other MCP servers are left unchanged; any manual graph edits may be lost.'**
  String get settingsModeConfirmBodyLocalServer;

  /// No description provided for @settingsModeConfirmBodyServerFull.
  ///
  /// In en, this message translates to:
  /// **'The whole graph is replaced with the server node, the sound device and the chat. The AIUI MCP and every configured MCP server are disabled, so any manual graph edits may be lost.'**
  String get settingsModeConfirmBodyServerFull;

  /// No description provided for @settingsModeHelpOffline.
  ///
  /// In en, this message translates to:
  /// **'The app runs entirely on this device with your own AI providers and models. The graph is kept as it is; the server model node is switched off and the AIUI MCP is disabled. Add providers and models, then adjust the graph yourself. This is an advanced, professional mode.'**
  String get settingsModeHelpOffline;

  /// No description provided for @settingsModeHelpLocalServer.
  ///
  /// In en, this message translates to:
  /// **'The graph runs on this device, but the voice model runs on the AIUI server. The basic graph with one server model node and one tool caller is written, the AIUI MCP is enabled, and your other MCP servers are left unchanged.'**
  String get settingsModeHelpLocalServer;

  /// No description provided for @settingsModeHelpServerFull.
  ///
  /// In en, this message translates to:
  /// **'All sound and text processing runs on the AIUI server; the app works as a terminal. The graph is reduced to the server node, the sound device and the chat, the AIUI MCP is disabled, and every configured MCP server is switched off.'**
  String get settingsModeHelpServerFull;

  /// No description provided for @settingsModeApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get settingsModeApply;

  /// No description provided for @settingsModeCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsModeCancel;

  /// No description provided for @settingsModeResultOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline mode applied. Add your own AI providers and models, then adjust the graph.'**
  String get settingsModeResultOffline;

  /// No description provided for @settingsModeResultLocalServer.
  ///
  /// In en, this message translates to:
  /// **'Local processing applied. The graph runs on this device and the model on the server.'**
  String get settingsModeResultLocalServer;

  /// No description provided for @settingsModeResultServerFull.
  ///
  /// In en, this message translates to:
  /// **'Server mode applied. All sound and text processing now runs on the server; the app works as a terminal.'**
  String get settingsModeResultServerFull;

  /// No description provided for @settingsProvidersTitle.
  ///
  /// In en, this message translates to:
  /// **'AI providers and AI models'**
  String get settingsProvidersTitle;

  /// No description provided for @settingsProvidersHelp.
  ///
  /// In en, this message translates to:
  /// **'A provider is an AI service the app connects to for speech and text models. Add one from a template, then edit its address, the secret entry name that holds its API key and its model. Other settings are a JSON object merged into the provider entry.'**
  String get settingsProvidersHelp;

  /// No description provided for @settingsProvidersAdd.
  ///
  /// In en, this message translates to:
  /// **'Add provider'**
  String get settingsProvidersAdd;

  /// No description provided for @settingsProvidersAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add provider'**
  String get settingsProvidersAddTitle;

  /// No description provided for @settingsProvidersTemplate.
  ///
  /// In en, this message translates to:
  /// **'Template'**
  String get settingsProvidersTemplate;

  /// No description provided for @settingsProvidersTemplateQwen.
  ///
  /// In en, this message translates to:
  /// **'Qwen audio'**
  String get settingsProvidersTemplateQwen;

  /// No description provided for @settingsProvidersTemplateQwenInternational.
  ///
  /// In en, this message translates to:
  /// **'Qwen audio international'**
  String get settingsProvidersTemplateQwenInternational;

  /// No description provided for @settingsProvidersTemplateOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get settingsProvidersTemplateOther;

  /// No description provided for @settingsProvidersId.
  ///
  /// In en, this message translates to:
  /// **'ID'**
  String get settingsProvidersId;

  /// No description provided for @settingsProvidersIdRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a provider ID.'**
  String get settingsProvidersIdRequired;

  /// No description provided for @settingsProvidersIdFixed.
  ///
  /// In en, this message translates to:
  /// **'The provider ID is the key in the configuration and cannot be changed.'**
  String get settingsProvidersIdFixed;

  /// No description provided for @settingsProvidersUrl.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get settingsProvidersUrl;

  /// No description provided for @settingsProvidersApiKey.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get settingsProvidersApiKey;

  /// No description provided for @settingsProvidersApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Name of the secret entry that holds the key; the key value is never stored in the configuration.'**
  String get settingsProvidersApiKeyHint;

  /// No description provided for @settingsProvidersModel.
  ///
  /// In en, this message translates to:
  /// **'Realtime model'**
  String get settingsProvidersModel;

  /// No description provided for @settingsModelVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get settingsModelVoice;

  /// No description provided for @settingsProvidersRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get settingsProvidersRegion;

  /// No description provided for @settingsProvidersWorkspaceId.
  ///
  /// In en, this message translates to:
  /// **'Workspace ID'**
  String get settingsProvidersWorkspaceId;

  /// No description provided for @settingsProvidersOtherSettings.
  ///
  /// In en, this message translates to:
  /// **'Other settings (JSON)'**
  String get settingsProvidersOtherSettings;

  /// No description provided for @settingsProvidersOtherHint.
  ///
  /// In en, this message translates to:
  /// **'A JSON object merged into this provider. Invalid JSON is not applied.'**
  String get settingsProvidersOtherHint;

  /// No description provided for @settingsProvidersOtherInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid JSON: {message}'**
  String settingsProvidersOtherInvalid(String message);

  /// No description provided for @settingsProvidersOtherNotObject.
  ///
  /// In en, this message translates to:
  /// **'The value must be a JSON object.'**
  String get settingsProvidersOtherNotObject;

  /// No description provided for @settingsProvidersSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get settingsProvidersSave;

  /// No description provided for @settingsProvidersSaved.
  ///
  /// In en, this message translates to:
  /// **'Provider settings were applied.'**
  String get settingsProvidersSaved;

  /// No description provided for @settingsProvidersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No providers are configured. Add one.'**
  String get settingsProvidersEmpty;

  /// No description provided for @settingsProvidersEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get settingsProvidersEnabled;

  /// No description provided for @settingsMcpTitle.
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get settingsMcpTitle;

  /// No description provided for @settingsMcpHelp.
  ///
  /// In en, this message translates to:
  /// **'MCP servers provide extra tools to the app over the MCP protocol. You can use the tools from the AIUI server, or manage individual servers. Server management will be available in a later version.'**
  String get settingsMcpHelp;

  /// No description provided for @settingsMcpUseAiui.
  ///
  /// In en, this message translates to:
  /// **'Use MCP from the AIUI server'**
  String get settingsMcpUseAiui;

  /// No description provided for @settingsMcpNoServerHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to an AIUI server to use its MCP tools.'**
  String get settingsMcpNoServerHint;

  /// No description provided for @settingsMcpEmpty.
  ///
  /// In en, this message translates to:
  /// **'No MCP servers are configured.'**
  String get settingsMcpEmpty;

  /// No description provided for @settingsMcpAddServer.
  ///
  /// In en, this message translates to:
  /// **'Add MCP server'**
  String get settingsMcpAddServer;

  /// No description provided for @settingsMcpComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Managing individual MCP servers will be available in a later version.'**
  String get settingsMcpComingSoon;

  /// No description provided for @settingsMcpSaved.
  ///
  /// In en, this message translates to:
  /// **'MCP settings were applied.'**
  String get settingsMcpSaved;

  /// No description provided for @settingsServerConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'Server configuration'**
  String get settingsServerConfigTitle;

  /// No description provided for @settingsServerConfigHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'About server configuration'**
  String get settingsServerConfigHelpTitle;

  /// No description provided for @settingsServerConfigHelpBody.
  ///
  /// In en, this message translates to:
  /// **'This section shows the configuration stored on the account server: the server graph and related settings. The panel is a placeholder for now; editing will be available in a later version. The config is synced automatically at startup and on first connection.'**
  String get settingsServerConfigHelpBody;

  /// No description provided for @settingsServerConfigPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Editing the server configuration will be available in a later version.'**
  String get settingsServerConfigPlaceholder;

  /// No description provided for @settingsServerConfigNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Connect to a server to configure it.'**
  String get settingsServerConfigNotConnected;

  /// No description provided for @settingsServerConfigEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit server configuration'**
  String get settingsServerConfigEdit;

  /// No description provided for @serverConfigMcpSection.
  ///
  /// In en, this message translates to:
  /// **'External MCP servers'**
  String get serverConfigMcpSection;

  /// No description provided for @serverConfigMcpSectionHelp.
  ///
  /// In en, this message translates to:
  /// **'These are your account\'s own MCP servers stored on the AIUI server. Add or remove them here and upload the settings to apply the change.'**
  String get serverConfigMcpSectionHelp;

  /// No description provided for @serverConfigMcpAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get serverConfigMcpAddress;

  /// No description provided for @serverConfigMcpAddressHint.
  ///
  /// In en, this message translates to:
  /// **'https://host[:port][/path]'**
  String get serverConfigMcpAddressHint;

  /// No description provided for @serverConfigMcpAddressInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid http(s) URL'**
  String get serverConfigMcpAddressInvalid;

  /// No description provided for @serverConfigMcpToken.
  ///
  /// In en, this message translates to:
  /// **'Token'**
  String get serverConfigMcpToken;

  /// No description provided for @serverConfigMcpTokenHint.
  ///
  /// In en, this message translates to:
  /// **'Leave “...” unchanged to keep the stored secret'**
  String get serverConfigMcpTokenHint;

  /// No description provided for @serverConfigMcpTimeout.
  ///
  /// In en, this message translates to:
  /// **'Timeout (s)'**
  String get serverConfigMcpTimeout;

  /// No description provided for @serverConfigMcpTimeoutHint.
  ///
  /// In en, this message translates to:
  /// **'seconds, optional'**
  String get serverConfigMcpTimeoutHint;

  /// No description provided for @serverConfigMcpTimeoutInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number of seconds (1–3600)'**
  String get serverConfigMcpTimeoutInvalid;

  /// No description provided for @serverConfigMcpRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get serverConfigMcpRemove;

  /// No description provided for @serverConfigMcpAdd.
  ///
  /// In en, this message translates to:
  /// **'Add server'**
  String get serverConfigMcpAdd;

  /// No description provided for @serverConfigMcpEmpty.
  ///
  /// In en, this message translates to:
  /// **'No external MCP servers.'**
  String get serverConfigMcpEmpty;

  /// No description provided for @serverConfigUpload.
  ///
  /// In en, this message translates to:
  /// **'Update server settings'**
  String get serverConfigUpload;

  /// No description provided for @serverConfigReset.
  ///
  /// In en, this message translates to:
  /// **'Reset server settings to default'**
  String get serverConfigReset;

  /// No description provided for @serverConfigUploaded.
  ///
  /// In en, this message translates to:
  /// **'Server configuration saved.'**
  String get serverConfigUploaded;

  /// No description provided for @settingsStoreOnServer.
  ///
  /// In en, this message translates to:
  /// **'Store settings on server'**
  String get settingsStoreOnServer;

  /// No description provided for @settingsStoreOnServerHint.
  ///
  /// In en, this message translates to:
  /// **'All settings are saved to the server and can be loaded later.'**
  String get settingsStoreOnServerHint;

  /// No description provided for @settingsRestoreFromServer.
  ///
  /// In en, this message translates to:
  /// **'Restore settings from server'**
  String get settingsRestoreFromServer;

  /// No description provided for @settingsRestoreConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore settings from server?'**
  String get settingsRestoreConfirmTitle;

  /// No description provided for @settingsRestoreConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The current settings on this device will be replaced by the copy saved on the server.'**
  String get settingsRestoreConfirmBody;

  /// No description provided for @settingsRestoreConfirmApply.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get settingsRestoreConfirmApply;

  /// No description provided for @settingsStoredOnServer.
  ///
  /// In en, this message translates to:
  /// **'Settings stored on the server.'**
  String get settingsStoredOnServer;

  /// No description provided for @settingsStoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not store the settings on the server.'**
  String get settingsStoreFailed;

  /// No description provided for @settingsRestoredFromServer.
  ///
  /// In en, this message translates to:
  /// **'Settings restored from the server.'**
  String get settingsRestoredFromServer;

  /// No description provided for @settingsRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore the settings from the server.'**
  String get settingsRestoreFailed;

  /// No description provided for @settingsRestoreNoFile.
  ///
  /// In en, this message translates to:
  /// **'No stored settings were found on the server.'**
  String get settingsRestoreNoFile;

  /// No description provided for @settingsLoadFromServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Load settings from server?'**
  String get settingsLoadFromServerTitle;

  /// No description provided for @settingsLoadFromServerBody.
  ///
  /// In en, this message translates to:
  /// **'Settings saved on the server were found for this account. Replace the current settings with them?'**
  String get settingsLoadFromServerBody;

  /// No description provided for @settingsLoadFromServerApply.
  ///
  /// In en, this message translates to:
  /// **'Load settings'**
  String get settingsLoadFromServerApply;

  /// No description provided for @settingsLoadFromServerNewerTimestampTitle.
  ///
  /// In en, this message translates to:
  /// **'Load newer settings from server?'**
  String get settingsLoadFromServerNewerTimestampTitle;

  /// No description provided for @settingsLoadFromServerNewerTimestampBody.
  ///
  /// In en, this message translates to:
  /// **'The server copy is more recent but has the same version as this device. Replace the current settings with it?'**
  String get settingsLoadFromServerNewerTimestampBody;

  /// No description provided for @configSyncConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Configuration changed on another device'**
  String get configSyncConflictTitle;

  /// No description provided for @configSyncConflictBody.
  ///
  /// In en, this message translates to:
  /// **'Another device changed this configuration (for example, you edited settings on another device).'**
  String get configSyncConflictBody;

  /// No description provided for @configSyncConflictTakeServer.
  ///
  /// In en, this message translates to:
  /// **'Take from server'**
  String get configSyncConflictTakeServer;

  /// No description provided for @configSyncConflictReplaceServer.
  ///
  /// In en, this message translates to:
  /// **'Replace the server copy'**
  String get configSyncConflictReplaceServer;

  /// No description provided for @settingsStoreOverwriteTitle.
  ///
  /// In en, this message translates to:
  /// **'Overwrite newer server settings?'**
  String get settingsStoreOverwriteTitle;

  /// No description provided for @settingsStoreOverwriteBody.
  ///
  /// In en, this message translates to:
  /// **'Another device has already saved the same or a newer version of the settings on the server. Overwrite the server copy anyway?'**
  String get settingsStoreOverwriteBody;

  /// No description provided for @settingsStoreOverwriteProceed.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get settingsStoreOverwriteProceed;

  /// No description provided for @settingsRestoreStatusNewer.
  ///
  /// In en, this message translates to:
  /// **'The server copy is newer than the settings on this device.'**
  String get settingsRestoreStatusNewer;

  /// No description provided for @settingsRestoreStatusSameRevisionNewer.
  ///
  /// In en, this message translates to:
  /// **'The server copy is more recent but has the same version as this device.'**
  String get settingsRestoreStatusSameRevisionNewer;

  /// No description provided for @settingsRestoreStatusNotNewer.
  ///
  /// In en, this message translates to:
  /// **'The server copy is not newer than the settings on this device.'**
  String get settingsRestoreStatusNotNewer;

  /// No description provided for @serverConfigResetDone.
  ///
  /// In en, this message translates to:
  /// **'Server configuration reset to default.'**
  String get serverConfigResetDone;

  /// No description provided for @serverConfigResetConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset server config?'**
  String get serverConfigResetConfirmTitle;

  /// No description provided for @serverConfigResetConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes the configuration stored on the server and restores the defaults.'**
  String get serverConfigResetConfirmBody;

  /// No description provided for @serverConfigResetConfirmCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get serverConfigResetConfirmCancel;

  /// No description provided for @serverConfigResetConfirmApply.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get serverConfigResetConfirmApply;

  /// No description provided for @serverConfigUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the server configuration.'**
  String get serverConfigUploadFailed;

  /// No description provided for @serverConfigModelSettings.
  ///
  /// In en, this message translates to:
  /// **'Model settings'**
  String get serverConfigModelSettings;

  /// No description provided for @serverConfigModelSettingsHelp.
  ///
  /// In en, this message translates to:
  /// **'Set the server model\'s voice. Leave it empty to use the server default.'**
  String get serverConfigModelSettingsHelp;

  /// No description provided for @serverConfigTemplatesSection.
  ///
  /// In en, this message translates to:
  /// **'Graph templates'**
  String get serverConfigTemplatesSection;

  /// No description provided for @serverConfigTemplatesSectionHelp.
  ///
  /// In en, this message translates to:
  /// **'Operator-defined presets that switch your server-side graph (model, codices, tools) in one action. Selecting one overwrites those sections on the server; other settings stay unchanged.'**
  String get serverConfigTemplatesSectionHelp;

  /// No description provided for @serverConfigTemplateLabel.
  ///
  /// In en, this message translates to:
  /// **'Template'**
  String get serverConfigTemplateLabel;

  /// No description provided for @serverConfigTemplateEmpty.
  ///
  /// In en, this message translates to:
  /// **'No graph templates are available on this server.'**
  String get serverConfigTemplateEmpty;

  /// No description provided for @serverConfigTemplateLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the graph templates.'**
  String get serverConfigTemplateLoadFailed;

  /// No description provided for @serverConfigTemplateSelect.
  ///
  /// In en, this message translates to:
  /// **'Select this template'**
  String get serverConfigTemplateSelect;

  /// No description provided for @serverConfigTemplateConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Apply this graph template?'**
  String get serverConfigTemplateConfirmTitle;

  /// No description provided for @serverConfigTemplateConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This overwrites part of your server configuration (for example the graph, codices, tools or MCP servers) with the template\'s content. Other settings stay unchanged.'**
  String get serverConfigTemplateConfirmBody;

  /// No description provided for @serverConfigTemplateConfirmCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get serverConfigTemplateConfirmCancel;

  /// No description provided for @serverConfigTemplateConfirmApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get serverConfigTemplateConfirmApply;

  /// No description provided for @serverConfigTemplateDone.
  ///
  /// In en, this message translates to:
  /// **'Graph template applied.'**
  String get serverConfigTemplateDone;

  /// No description provided for @serverConfigConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings changed in both places'**
  String get serverConfigConflictTitle;

  /// No description provided for @serverConfigConflictBody.
  ///
  /// In en, this message translates to:
  /// **'The settings on this device and on the server were both changed. Which do you want to keep?'**
  String get serverConfigConflictBody;

  /// No description provided for @serverConfigConflictUseDevice.
  ///
  /// In en, this message translates to:
  /// **'Use this device\'s settings'**
  String get serverConfigConflictUseDevice;

  /// No description provided for @serverConfigConflictUseServer.
  ///
  /// In en, this message translates to:
  /// **'Use the server\'s settings'**
  String get serverConfigConflictUseServer;

  /// No description provided for @serverConfigConflictHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'About this conflict'**
  String get serverConfigConflictHelpTitle;

  /// No description provided for @serverConfigConflictHelpBody.
  ///
  /// In en, this message translates to:
  /// **'The device was last synced at revision {deviceRevision}; the server is at revision {serverRevision}. \"Use this device\'s settings\" uploads this device\'s configuration and replaces the server one. \"Use the server\'s settings\" replaces this device\'s configuration with the server one and discards the local changes.'**
  String serverConfigConflictHelpBody(
    String deviceRevision,
    String serverRevision,
  );

  /// No description provided for @serverConfigConflictNoRevision.
  ///
  /// In en, this message translates to:
  /// **'not synced yet'**
  String get serverConfigConflictNoRevision;

  /// No description provided for @settingsHelpSetMode.
  ///
  /// In en, this message translates to:
  /// **'About set mode'**
  String get settingsHelpSetMode;

  /// No description provided for @settingsHelpProviders.
  ///
  /// In en, this message translates to:
  /// **'About AI providers and AI models'**
  String get settingsHelpProviders;

  /// No description provided for @settingsHelpMcp.
  ///
  /// In en, this message translates to:
  /// **'About MCP servers'**
  String get settingsHelpMcp;

  /// No description provided for @settingsHelpAccount.
  ///
  /// In en, this message translates to:
  /// **'About the account section'**
  String get settingsHelpAccount;

  /// No description provided for @settingsHelpAccountBody.
  ///
  /// In en, this message translates to:
  /// **'This section manages your recovery key and your server account: register, sign in, get a server token and show the key saved on this device. The account works from the recovery key alone; without a server the app still runs locally.'**
  String get settingsHelpAccountBody;

  /// No description provided for @settingsHelpAppearance.
  ///
  /// In en, this message translates to:
  /// **'About appearance and language'**
  String get settingsHelpAppearance;

  /// No description provided for @settingsHelpAppearanceBody.
  ///
  /// In en, this message translates to:
  /// **'Choose the theme preset, light or dark mode, density and language, and set the working-area width and threshold. Changes are applied immediately and shown live; an invalid value keeps the last working configuration.'**
  String get settingsHelpAppearanceBody;

  /// No description provided for @settingsHelpServer.
  ///
  /// In en, this message translates to:
  /// **'About server settings'**
  String get settingsHelpServer;

  /// No description provided for @settingsHelpServerBody.
  ///
  /// In en, this message translates to:
  /// **'The server address is where your aiui-compatible server runs; when it is empty, the page origin is used. Register links your recovery key to an account on that server, and Get token or Refresh token obtain the account token the server panels use. The token is never stored.'**
  String get settingsHelpServerBody;

  /// No description provided for @settingsHelpDanger.
  ///
  /// In en, this message translates to:
  /// **'About the danger zone'**
  String get settingsHelpDanger;

  /// No description provided for @settingsHelpDangerBody.
  ///
  /// In en, this message translates to:
  /// **'This action deletes everything stored on this device: the configuration, the recovery key, the server session and all local data. It cannot be undone. Save the configuration or write down the recovery key first if you may need them.'**
  String get settingsHelpDangerBody;

  /// No description provided for @settingsChangesApplied.
  ///
  /// In en, this message translates to:
  /// **'Appearance changes were applied.'**
  String get settingsChangesApplied;

  /// No description provided for @settingsChangeNotStored.
  ///
  /// In en, this message translates to:
  /// **'The change was not stored: {message}'**
  String settingsChangeNotStored(String message);

  /// No description provided for @settingsUnsupportedLocale.
  ///
  /// In en, this message translates to:
  /// **'The selected language \"{locale}\" is not available; the fallback language is shown.'**
  String settingsUnsupportedLocale(String locale);

  /// No description provided for @settingsInvalidAppearance.
  ///
  /// In en, this message translates to:
  /// **'The appearance draft is invalid; the last working appearance stays active.'**
  String get settingsInvalidAppearance;

  /// No description provided for @mcpTitle.
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get mcpTitle;

  /// No description provided for @mcpConfigUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The configuration is unavailable, so MCP servers cannot be edited.'**
  String get mcpConfigUnavailable;

  /// No description provided for @mcpNoServers.
  ///
  /// In en, this message translates to:
  /// **'No MCP servers are configured. Add one under tools.mcp.servers in the settings tree, then approve it here.'**
  String get mcpNoServers;

  /// No description provided for @mcpAllTools.
  ///
  /// In en, this message translates to:
  /// **'All tools'**
  String get mcpAllTools;

  /// No description provided for @mcpAllowedList.
  ///
  /// In en, this message translates to:
  /// **'Allowed: {list}'**
  String mcpAllowedList(String list);

  /// No description provided for @mcpUseServer.
  ///
  /// In en, this message translates to:
  /// **'Use this server'**
  String get mcpUseServer;

  /// No description provided for @mcpUseServerHint.
  ///
  /// In en, this message translates to:
  /// **'Disabled servers are not connected and their tools are not offered to the model.'**
  String get mcpUseServerHint;

  /// No description provided for @mcpApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get mcpApproved;

  /// No description provided for @mcpApprovedHint.
  ///
  /// In en, this message translates to:
  /// **'The user approved this server.'**
  String get mcpApprovedHint;

  /// No description provided for @mcpNotApprovedHint.
  ///
  /// In en, this message translates to:
  /// **'Not approved. A new or imported server stays inactive until you approve it.'**
  String get mcpNotApprovedHint;

  /// No description provided for @mcpEditAllowedTools.
  ///
  /// In en, this message translates to:
  /// **'Edit allowed tools…'**
  String get mcpEditAllowedTools;

  /// No description provided for @mcpAllowedToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Allowed tools — {serverId}'**
  String mcpAllowedToolsTitle(String serverId);

  /// No description provided for @mcpAllowedToolsHint.
  ///
  /// In en, this message translates to:
  /// **'Comma- or newline-separated remote tool names. An empty list loads every tool the server exposes.'**
  String get mcpAllowedToolsHint;

  /// No description provided for @mcpChangeNotStored.
  ///
  /// In en, this message translates to:
  /// **'The change was not stored: {message}'**
  String mcpChangeNotStored(String message);

  /// No description provided for @chatDemoTitle.
  ///
  /// In en, this message translates to:
  /// **'aiui chat demo'**
  String get chatDemoTitle;

  /// No description provided for @chatNoMessages.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get chatNoMessages;

  /// No description provided for @chatAttach.
  ///
  /// In en, this message translates to:
  /// **'Attach a file'**
  String get chatAttach;

  /// No description provided for @chatTypeMessage.
  ///
  /// In en, this message translates to:
  /// **'Type a message'**
  String get chatTypeMessage;

  /// No description provided for @chatStopAnswer.
  ///
  /// In en, this message translates to:
  /// **'Stop the current answer'**
  String get chatStopAnswer;

  /// No description provided for @chatChangeCodex.
  ///
  /// In en, this message translates to:
  /// **'Change codex'**
  String get chatChangeCodex;

  /// No description provided for @chatCodexSwitched.
  ///
  /// In en, this message translates to:
  /// **'Codex switched.'**
  String get chatCodexSwitched;

  /// No description provided for @chatCodexSwitchFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not switch codex.'**
  String get chatCodexSwitchFailed;

  /// No description provided for @chatCodexServerOnly.
  ///
  /// In en, this message translates to:
  /// **'Changing the codex is only available with a server connection.'**
  String get chatCodexServerOnly;

  /// No description provided for @chatStartVoice.
  ///
  /// In en, this message translates to:
  /// **'Start voice input'**
  String get chatStartVoice;

  /// No description provided for @chatStopVoice.
  ///
  /// In en, this message translates to:
  /// **'Stop voice input'**
  String get chatStopVoice;

  /// No description provided for @chatListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get chatListening;

  /// No description provided for @chatRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get chatRecording;

  /// No description provided for @chatStartingMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Starting microphone…'**
  String get chatStartingMicrophone;

  /// No description provided for @chatMicrophoneOff.
  ///
  /// In en, this message translates to:
  /// **'Microphone off'**
  String get chatMicrophoneOff;

  /// No description provided for @chatMicrophoneUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Microphone unavailable'**
  String get chatMicrophoneUnavailable;

  /// No description provided for @chatSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get chatSend;

  /// No description provided for @chatConfirmationRequired.
  ///
  /// In en, this message translates to:
  /// **'Confirmation required'**
  String get chatConfirmationRequired;

  /// No description provided for @chatAttachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment: {name}'**
  String chatAttachment(String name);

  /// No description provided for @chatStagedAttachments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No attachments staged} =1{1 attachment staged} other{{count} attachments staged}}'**
  String chatStagedAttachments(int count);

  /// No description provided for @chatStreaming.
  ///
  /// In en, this message translates to:
  /// **'streaming…'**
  String get chatStreaming;

  /// No description provided for @chatCancelled.
  ///
  /// In en, this message translates to:
  /// **'cancelled'**
  String get chatCancelled;

  /// No description provided for @chatTranscript.
  ///
  /// In en, this message translates to:
  /// **'Transcript: {text}'**
  String chatTranscript(String text);

  /// No description provided for @chatTranscriptPartial.
  ///
  /// In en, this message translates to:
  /// **'Transcript (partial): {text}'**
  String chatTranscriptPartial(String text);

  /// No description provided for @chatToolStatus.
  ///
  /// In en, this message translates to:
  /// **'{tool}: {state}'**
  String chatToolStatus(String tool, String state);

  /// No description provided for @chatTask.
  ///
  /// In en, this message translates to:
  /// **'Task {tool}: {state}'**
  String chatTask(String tool, String state);

  /// No description provided for @chatTaskNoTool.
  ///
  /// In en, this message translates to:
  /// **'Task: {state}'**
  String chatTaskNoTool(String state);

  /// No description provided for @chatConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Confirmation: {tool}'**
  String chatConfirmation(String tool);

  /// No description provided for @chatAnswered.
  ///
  /// In en, this message translates to:
  /// **'answered'**
  String get chatAnswered;

  /// No description provided for @chatNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get chatNote;

  /// No description provided for @chatSessionError.
  ///
  /// In en, this message translates to:
  /// **'Session error'**
  String get chatSessionError;

  /// No description provided for @chatErrorCode.
  ///
  /// In en, this message translates to:
  /// **'Error code: {code}'**
  String chatErrorCode(String code);

  /// No description provided for @stateRunning.
  ///
  /// In en, this message translates to:
  /// **'running'**
  String get stateRunning;

  /// No description provided for @stateComplete.
  ///
  /// In en, this message translates to:
  /// **'complete'**
  String get stateComplete;

  /// No description provided for @stateError.
  ///
  /// In en, this message translates to:
  /// **'error'**
  String get stateError;

  /// No description provided for @statePending.
  ///
  /// In en, this message translates to:
  /// **'pending'**
  String get statePending;

  /// No description provided for @stateStarted.
  ///
  /// In en, this message translates to:
  /// **'started'**
  String get stateStarted;

  /// No description provided for @stateProgress.
  ///
  /// In en, this message translates to:
  /// **'in progress'**
  String get stateProgress;

  /// No description provided for @stateCompleted.
  ///
  /// In en, this message translates to:
  /// **'completed'**
  String get stateCompleted;

  /// No description provided for @stateFailed.
  ///
  /// In en, this message translates to:
  /// **'failed'**
  String get stateFailed;

  /// No description provided for @stateCancelled.
  ///
  /// In en, this message translates to:
  /// **'cancelled'**
  String get stateCancelled;

  /// No description provided for @demoAnswer.
  ///
  /// In en, this message translates to:
  /// **'Demo answer: {text}'**
  String demoAnswer(String text);

  /// No description provided for @demoAnswerEmpty.
  ///
  /// In en, this message translates to:
  /// **'Demo answer'**
  String get demoAnswerEmpty;

  /// No description provided for @demoAttachmentReceived.
  ///
  /// In en, this message translates to:
  /// **'{bytes} bytes received'**
  String demoAttachmentReceived(int bytes);

  /// No description provided for @demoConfirmationAnswered.
  ///
  /// In en, this message translates to:
  /// **'confirmation answered'**
  String get demoConfirmationAnswered;

  /// No description provided for @demoSearchedWeb.
  ///
  /// In en, this message translates to:
  /// **'searched the web'**
  String get demoSearchedWeb;

  /// No description provided for @demoPreparedUser.
  ///
  /// In en, this message translates to:
  /// **'Please remember my name.'**
  String get demoPreparedUser;

  /// No description provided for @demoPreparedAssistant.
  ///
  /// In en, this message translates to:
  /// **'Of course — I will remember it.'**
  String get demoPreparedAssistant;

  /// No description provided for @demoPreparedTranscript.
  ///
  /// In en, this message translates to:
  /// **'Remember my name.'**
  String get demoPreparedTranscript;

  /// No description provided for @demoAttachmentText.
  ///
  /// In en, this message translates to:
  /// **'Prepared demo attachment (no platform file dialog yet).'**
  String get demoAttachmentText;

  /// No description provided for @a11yUserMessage.
  ///
  /// In en, this message translates to:
  /// **'Your message'**
  String get a11yUserMessage;

  /// No description provided for @a11yAssistantMessage.
  ///
  /// In en, this message translates to:
  /// **'Assistant message'**
  String get a11yAssistantMessage;

  /// No description provided for @a11yToolStatus.
  ///
  /// In en, this message translates to:
  /// **'Tool status'**
  String get a11yToolStatus;

  /// No description provided for @a11yErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Error message'**
  String get a11yErrorMessage;

  /// No description provided for @uiContentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This screen is not available.'**
  String get uiContentUnavailable;

  /// No description provided for @uiContentNotWidget.
  ///
  /// In en, this message translates to:
  /// **'The screen builder returned an unsupported content type.'**
  String get uiContentNotWidget;

  /// No description provided for @uiContentBuilderFailed.
  ///
  /// In en, this message translates to:
  /// **'The screen could not be built.'**
  String get uiContentBuilderFailed;

  /// No description provided for @chatSecondaryPanelTitle.
  ///
  /// In en, this message translates to:
  /// **'Conversation details'**
  String get chatSecondaryPanelTitle;

  /// No description provided for @chatMessageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No messages} =1{1 message} other{{count} messages}}'**
  String chatMessageCount(int count);

  /// No description provided for @chatPendingConfirmations.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No pending confirmations} =1{1 pending confirmation} other{{count} pending confirmations}}'**
  String chatPendingConfirmations(int count);

  /// No description provided for @exportLabelConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Configuration'**
  String get exportLabelConfiguration;

  /// No description provided for @exportLabelSecretStripped.
  ///
  /// In en, this message translates to:
  /// **'Secret-stripped configuration copy'**
  String get exportLabelSecretStripped;

  /// No description provided for @storedConfigurationLine.
  ///
  /// In en, this message translates to:
  /// **'Stored configuration: {state}.'**
  String storedConfigurationLine(String state);

  /// No description provided for @settingsContrastWarning.
  ///
  /// In en, this message translates to:
  /// **'Low text contrast in palette roles: {roles}.'**
  String settingsContrastWarning(String roles);

  /// No description provided for @voiceModelDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Model disconnected'**
  String get voiceModelDisconnected;

  /// No description provided for @voiceModelConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to model…'**
  String get voiceModelConnecting;

  /// No description provided for @voiceModelConnected.
  ///
  /// In en, this message translates to:
  /// **'Model connected'**
  String get voiceModelConnected;

  /// No description provided for @voiceModelError.
  ///
  /// In en, this message translates to:
  /// **'Model connection failed'**
  String get voiceModelError;

  /// No description provided for @chatHangUp.
  ///
  /// In en, this message translates to:
  /// **'End voice session'**
  String get chatHangUp;

  /// No description provided for @chatReconnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get chatReconnect;

  /// No description provided for @headerLowBalance.
  ///
  /// In en, this message translates to:
  /// **'Low balance'**
  String get headerLowBalance;

  /// No description provided for @headerBalanceEmpty.
  ///
  /// In en, this message translates to:
  /// **'Balance empty'**
  String get headerBalanceEmpty;

  /// No description provided for @chatHeard.
  ///
  /// In en, this message translates to:
  /// **'Heard: {text}'**
  String chatHeard(String text);

  /// No description provided for @a11yAudioSpectrum.
  ///
  /// In en, this message translates to:
  /// **'Live audio spectrum'**
  String get a11yAudioSpectrum;

  /// No description provided for @a11yAudioWaveform.
  ///
  /// In en, this message translates to:
  /// **'Live microphone waveform'**
  String get a11yAudioWaveform;

  /// No description provided for @a11yVoiceConnection.
  ///
  /// In en, this message translates to:
  /// **'Model connection: {status}'**
  String a11yVoiceConnection(String status);

  /// No description provided for @voiceModelEvents.
  ///
  /// In en, this message translates to:
  /// **'Model events'**
  String get voiceModelEvents;

  /// No description provided for @voiceModelEventsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Waiting for model events…'**
  String get voiceModelEventsEmpty;

  /// No description provided for @voiceModelEventsCopyAll.
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get voiceModelEventsCopyAll;

  /// No description provided for @voiceModelEventsFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Filter: word, +word, -word, \"two words\"'**
  String get voiceModelEventsFilterHint;

  /// No description provided for @voiceModelEventsFilterTooltip.
  ///
  /// In en, this message translates to:
  /// **'Space-separated tokens. word or +word includes entries containing it; -word excludes them. Quotes keep spaces; matching ignores case.'**
  String get voiceModelEventsFilterTooltip;

  /// No description provided for @voiceModelEventsWordWrap.
  ///
  /// In en, this message translates to:
  /// **'Word wrap'**
  String get voiceModelEventsWordWrap;

  /// No description provided for @voiceModelEventsWordWrapTooltip.
  ///
  /// In en, this message translates to:
  /// **'Wrap long log lines inside the row'**
  String get voiceModelEventsWordWrapTooltip;

  /// No description provided for @voiceModelEventsTruncate.
  ///
  /// In en, this message translates to:
  /// **'Truncate long messages'**
  String get voiceModelEventsTruncate;

  /// No description provided for @voiceModelEventsTruncateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Shorten long payloads in the log. Audio is always elided.'**
  String get voiceModelEventsTruncateTooltip;

  /// No description provided for @voiceModelEventsResizeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Drag to resize the log'**
  String get voiceModelEventsResizeTooltip;

  /// No description provided for @voiceModelUsageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cumulative model usage for this session'**
  String get voiceModelUsageTooltip;

  /// No description provided for @voiceModelUsage.
  ///
  /// In en, this message translates to:
  /// **'Model usage: {value}'**
  String voiceModelUsage(String value);

  /// No description provided for @panelRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get panelRecording;

  /// No description provided for @panelTurnTokens.
  ///
  /// In en, this message translates to:
  /// **'Turn tokens'**
  String get panelTurnTokens;

  /// No description provided for @panelTotalTokens.
  ///
  /// In en, this message translates to:
  /// **'Total tokens'**
  String get panelTotalTokens;

  /// No description provided for @panelServer.
  ///
  /// In en, this message translates to:
  /// **'aiui.services'**
  String get panelServer;

  /// No description provided for @panelMcp.
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get panelMcp;

  /// No description provided for @panelServerSetup.
  ///
  /// In en, this message translates to:
  /// **'Server setup'**
  String get panelServerSetup;

  /// No description provided for @mcpStatusNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Connect to a server to see MCP status.'**
  String get mcpStatusNotConnected;

  /// No description provided for @mcpStatusEmpty.
  ///
  /// In en, this message translates to:
  /// **'No MCP servers.'**
  String get mcpStatusEmpty;

  /// No description provided for @mcpStatusError.
  ///
  /// In en, this message translates to:
  /// **'Could not load MCP status.'**
  String get mcpStatusError;

  /// No description provided for @mcpStatusRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get mcpStatusRetry;

  /// No description provided for @mcpStatusDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get mcpStatusDetails;

  /// No description provided for @mcpStatusDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'MCP server error'**
  String get mcpStatusDetailsTitle;

  /// No description provided for @mcpStatusLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get mcpStatusLoading;

  /// No description provided for @mcpOriginLocal.
  ///
  /// In en, this message translates to:
  /// **'local'**
  String get mcpOriginLocal;

  /// No description provided for @mcpOriginServer.
  ///
  /// In en, this message translates to:
  /// **'server'**
  String get mcpOriginServer;

  /// No description provided for @panelRecoveryKey.
  ///
  /// In en, this message translates to:
  /// **'Recovery key'**
  String get panelRecoveryKey;

  /// No description provided for @panelChat.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get panelChat;

  /// No description provided for @panelDebug.
  ///
  /// In en, this message translates to:
  /// **'Debug'**
  String get panelDebug;

  /// No description provided for @panelHide.
  ///
  /// In en, this message translates to:
  /// **'Hide {title}'**
  String panelHide(String title);

  /// No description provided for @panelShow.
  ///
  /// In en, this message translates to:
  /// **'Show {title}'**
  String panelShow(String title);

  /// No description provided for @panelDrag.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder {title}'**
  String panelDrag(String title);

  /// No description provided for @panelResize.
  ///
  /// In en, this message translates to:
  /// **'Drag to resize {title}'**
  String panelResize(String title);

  /// No description provided for @tokensInputCount.
  ///
  /// In en, this message translates to:
  /// **'Input: {count}'**
  String tokensInputCount(String count);

  /// No description provided for @tokensOutputCount.
  ///
  /// In en, this message translates to:
  /// **'Output: {count}'**
  String tokensOutputCount(String count);

  /// No description provided for @tokensInputTextCount.
  ///
  /// In en, this message translates to:
  /// **'Input text: {count}'**
  String tokensInputTextCount(String count);

  /// No description provided for @tokensOutputTextCount.
  ///
  /// In en, this message translates to:
  /// **'Output text: {count}'**
  String tokensOutputTextCount(String count);

  /// No description provided for @tokensInputAudioCount.
  ///
  /// In en, this message translates to:
  /// **'Input audio: {count}'**
  String tokensInputAudioCount(String count);

  /// No description provided for @tokensOutputAudioCount.
  ///
  /// In en, this message translates to:
  /// **'Output audio: {count}'**
  String tokensOutputAudioCount(String count);

  /// No description provided for @tokensNoUsage.
  ///
  /// In en, this message translates to:
  /// **'No token usage reported yet'**
  String get tokensNoUsage;

  /// No description provided for @tokensTurnHint.
  ///
  /// In en, this message translates to:
  /// **'Tokens used in this turn'**
  String get tokensTurnHint;

  /// No description provided for @serverBalance.
  ///
  /// In en, this message translates to:
  /// **'Balance: {value}'**
  String serverBalance(String value);

  /// No description provided for @serverSpend.
  ///
  /// In en, this message translates to:
  /// **'Spend: {value}'**
  String serverSpend(String value);

  /// No description provided for @serverBalanceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Balance unavailable'**
  String get serverBalanceUnavailable;

  /// No description provided for @serverBalanceHint.
  ///
  /// In en, this message translates to:
  /// **'Balance and spending are provided by the aiui.services server.'**
  String get serverBalanceHint;

  /// No description provided for @serverRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get serverRefresh;

  /// No description provided for @serverIdentity.
  ///
  /// In en, this message translates to:
  /// **'Server: {name}'**
  String serverIdentity(String name);

  /// No description provided for @serverIdentityVersion.
  ///
  /// In en, this message translates to:
  /// **'Server: {name} · {version}'**
  String serverIdentityVersion(String name, String version);

  /// No description provided for @serverAccountStatus.
  ///
  /// In en, this message translates to:
  /// **'Status: {status}'**
  String serverAccountStatus(String status);

  /// No description provided for @serverNoApiKey.
  ///
  /// In en, this message translates to:
  /// **'No API key'**
  String get serverNoApiKey;

  /// No description provided for @serverNoApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Set AIUI_SERVER_API_TOKEN (or a debug secret) to load the server account.'**
  String get serverNoApiKeyHint;

  /// No description provided for @serverRegisterPrompt.
  ///
  /// In en, this message translates to:
  /// **'Not registered on the server.'**
  String get serverRegisterPrompt;

  /// No description provided for @serverRegisterAction.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get serverRegisterAction;

  /// No description provided for @serverAccountError.
  ///
  /// In en, this message translates to:
  /// **'Account error. Try again from Settings.'**
  String get serverAccountError;

  /// No description provided for @serverNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Not connected to aiui.services'**
  String get serverNotConfigured;

  /// No description provided for @serverNotConfiguredHint.
  ///
  /// In en, this message translates to:
  /// **'Server account data appears when the app runs against an aiui.services server.'**
  String get serverNotConfiguredHint;

  /// No description provided for @serverSetupMessage.
  ///
  /// In en, this message translates to:
  /// **'Server not configured.'**
  String get serverSetupMessage;

  /// No description provided for @serverSetupAction.
  ///
  /// In en, this message translates to:
  /// **'Setup'**
  String get serverSetupAction;

  /// No description provided for @serverSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Server settings'**
  String get serverSettingsTitle;

  /// No description provided for @serverSettingsAddress.
  ///
  /// In en, this message translates to:
  /// **'Server address'**
  String get serverSettingsAddress;

  /// No description provided for @serverSettingsToken.
  ///
  /// In en, this message translates to:
  /// **'Token'**
  String get serverSettingsToken;

  /// No description provided for @serverSettingsNoToken.
  ///
  /// In en, this message translates to:
  /// **'No token'**
  String get serverSettingsNoToken;

  /// No description provided for @serverSettingsRefreshToken.
  ///
  /// In en, this message translates to:
  /// **'Refresh token'**
  String get serverSettingsRefreshToken;

  /// No description provided for @serverSettingsGetToken.
  ///
  /// In en, this message translates to:
  /// **'Get token'**
  String get serverSettingsGetToken;

  /// No description provided for @serverOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open server settings'**
  String get serverOpenSettings;

  /// No description provided for @serverLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading server data…'**
  String get serverLoading;

  /// No description provided for @serverErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Server unreachable'**
  String get serverErrorNetwork;

  /// No description provided for @serverErrorUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'Invalid or expired API key'**
  String get serverErrorUnauthorized;

  /// No description provided for @serverErrorServer.
  ///
  /// In en, this message translates to:
  /// **'Server error'**
  String get serverErrorServer;

  /// No description provided for @serverErrorProtocol.
  ///
  /// In en, this message translates to:
  /// **'Unexpected server response'**
  String get serverErrorProtocol;

  /// No description provided for @serverErrorDetail.
  ///
  /// In en, this message translates to:
  /// **'{code}: {message}'**
  String serverErrorDetail(String code, String message);

  /// No description provided for @serverRecentSpend.
  ///
  /// In en, this message translates to:
  /// **'Recent spend: {value}'**
  String serverRecentSpend(String value);

  /// No description provided for @serverLedgerSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} history entries'**
  String serverLedgerSummary(String count);

  /// No description provided for @serverLedgerLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest {kind}: {amount}'**
  String serverLedgerLatest(String kind, String amount);

  /// No description provided for @serverLedgerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Spending history unavailable'**
  String get serverLedgerUnavailable;

  /// No description provided for @serverDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Connected Xiaozhi devices'**
  String get serverDevicesTitle;

  /// No description provided for @serverAuthorizeTitle.
  ///
  /// In en, this message translates to:
  /// **'Authorize Xiaozhi device…'**
  String get serverAuthorizeTitle;

  /// No description provided for @serverAuthorizeCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get serverAuthorizeCodeLabel;

  /// No description provided for @serverAuthorizeCodeHint.
  ///
  /// In en, this message translates to:
  /// **'123456'**
  String get serverAuthorizeCodeHint;

  /// No description provided for @serverAuthorizeMacLabel.
  ///
  /// In en, this message translates to:
  /// **'MAC'**
  String get serverAuthorizeMacLabel;

  /// No description provided for @serverAuthorizeMacHint.
  ///
  /// In en, this message translates to:
  /// **'xx:xx:xx:xx:xx:xx'**
  String get serverAuthorizeMacHint;

  /// No description provided for @serverAuthorizeCodeAction.
  ///
  /// In en, this message translates to:
  /// **'Authorize by code'**
  String get serverAuthorizeCodeAction;

  /// No description provided for @serverAuthorizeMacAction.
  ///
  /// In en, this message translates to:
  /// **'Authorize by MAC'**
  String get serverAuthorizeMacAction;

  /// No description provided for @serverAuthorizeInvalidCode.
  ///
  /// In en, this message translates to:
  /// **'Enter a six-digit code.'**
  String get serverAuthorizeInvalidCode;

  /// No description provided for @serverAuthorizeInvalidMac.
  ///
  /// In en, this message translates to:
  /// **'Enter a MAC address like xx:xx:xx:xx:xx:xx.'**
  String get serverAuthorizeInvalidMac;

  /// No description provided for @serverAuthorizeInvalidInput.
  ///
  /// In en, this message translates to:
  /// **'Invalid code or MAC'**
  String get serverAuthorizeInvalidInput;

  /// No description provided for @serverAuthorizeNotFound.
  ///
  /// In en, this message translates to:
  /// **'No request from this device'**
  String get serverAuthorizeNotFound;

  /// No description provided for @serverAuthorizeSuccess.
  ///
  /// In en, this message translates to:
  /// **'Device authorized.'**
  String get serverAuthorizeSuccess;

  /// No description provided for @serverAuthorizeTokenExpired.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in has expired — sign in again.'**
  String get serverAuthorizeTokenExpired;

  /// No description provided for @serverDevicesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No connected devices.'**
  String get serverDevicesEmpty;

  /// No description provided for @serverDevicesNever.
  ///
  /// In en, this message translates to:
  /// **'never'**
  String get serverDevicesNever;

  /// No description provided for @serverDevicesLastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last seen: {time}'**
  String serverDevicesLastSeen(String time);

  /// No description provided for @serverDevicesRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get serverDevicesRefresh;

  /// No description provided for @serverDevicesConnectLog.
  ///
  /// In en, this message translates to:
  /// **'View connection log'**
  String get serverDevicesConnectLog;

  /// No description provided for @serverConnectLogTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection log'**
  String get serverConnectLogTitle;

  /// No description provided for @serverConnectLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No connection attempts yet.'**
  String get serverConnectLogEmpty;

  /// No description provided for @serverConnectLogVoiceRecognized.
  ///
  /// In en, this message translates to:
  /// **'Voice recognized'**
  String get serverConnectLogVoiceRecognized;

  /// No description provided for @serverConnectLogNoVoices.
  ///
  /// In en, this message translates to:
  /// **'No voice recognized'**
  String get serverConnectLogNoVoices;

  /// No description provided for @serverConnectLogWakeWordNoMatch.
  ///
  /// In en, this message translates to:
  /// **'Wake word not recognized'**
  String get serverConnectLogWakeWordNoMatch;

  /// No description provided for @serverConnectLogWakeWordRecognized.
  ///
  /// In en, this message translates to:
  /// **'Wake word recognized'**
  String get serverConnectLogWakeWordRecognized;

  /// No description provided for @serverConnectLogDetectionDisabled.
  ///
  /// In en, this message translates to:
  /// **'Recognition disabled'**
  String get serverConnectLogDetectionDisabled;

  /// No description provided for @serverConnectLogSttFailed.
  ///
  /// In en, this message translates to:
  /// **'Speech recognition error'**
  String get serverConnectLogSttFailed;

  /// No description provided for @serverConnectLogTranscript.
  ///
  /// In en, this message translates to:
  /// **'Transcript'**
  String get serverConnectLogTranscript;

  /// No description provided for @serverConnectLogRouted.
  ///
  /// In en, this message translates to:
  /// **'Routed to {account}'**
  String serverConnectLogRouted(String account);

  /// No description provided for @serverConnectLogDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get serverConnectLogDropped;

  /// No description provided for @serverConnectLogCheckedAccounts.
  ///
  /// In en, this message translates to:
  /// **'Checked accounts'**
  String get serverConnectLogCheckedAccounts;

  /// No description provided for @serverDeviceTokens.
  ///
  /// In en, this message translates to:
  /// **'tokens used'**
  String get serverDeviceTokens;

  /// No description provided for @serverDevicesNoServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Server is not connected'**
  String get serverDevicesNoServerTitle;

  /// No description provided for @serverDevicesNoServerHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to the server and sign in to manage Xiaozhi devices.'**
  String get serverDevicesNoServerHint;

  /// No description provided for @serverDeviceRemoveAction.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get serverDeviceRemoveAction;

  /// No description provided for @serverDeviceRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove device?'**
  String get serverDeviceRemoveTitle;

  /// No description provided for @serverDeviceRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove Xiaozhi device {mac}? Its access token will be invalidated.'**
  String serverDeviceRemoveConfirm(String mac);

  /// No description provided for @serverDeviceSharedBadge.
  ///
  /// In en, this message translates to:
  /// **'Shared with you'**
  String get serverDeviceSharedBadge;

  /// No description provided for @serverDeviceSharedHint.
  ///
  /// In en, this message translates to:
  /// **'Not your device — shared by another account.'**
  String get serverDeviceSharedHint;

  /// No description provided for @serverDeviceDetachAction.
  ///
  /// In en, this message translates to:
  /// **'Detach'**
  String get serverDeviceDetachAction;

  /// No description provided for @serverDeviceDetachTitle.
  ///
  /// In en, this message translates to:
  /// **'Detach shared device?'**
  String get serverDeviceDetachTitle;

  /// No description provided for @serverDeviceDetachConfirm.
  ///
  /// In en, this message translates to:
  /// **'This removes the device from your account.'**
  String get serverDeviceDetachConfirm;

  /// No description provided for @serverMusicTitle.
  ///
  /// In en, this message translates to:
  /// **'Uploaded recordings'**
  String get serverMusicTitle;

  /// No description provided for @serverMusicUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload recordings'**
  String get serverMusicUpload;

  /// No description provided for @serverMusicSelectFiles.
  ///
  /// In en, this message translates to:
  /// **'Select files'**
  String get serverMusicSelectFiles;

  /// No description provided for @serverMusicSelectFolder.
  ///
  /// In en, this message translates to:
  /// **'Select folder'**
  String get serverMusicSelectFolder;

  /// No description provided for @serverMusicUploaded.
  ///
  /// In en, this message translates to:
  /// **'Uploaded {count} recordings'**
  String serverMusicUploaded(int count);

  /// No description provided for @serverMusicUploadProgress.
  ///
  /// In en, this message translates to:
  /// **'Uploading {done} of {total}'**
  String serverMusicUploadProgress(int done, int total);

  /// No description provided for @serverMusicEmpty.
  ///
  /// In en, this message translates to:
  /// **'No recordings uploaded yet.'**
  String get serverMusicEmpty;

  /// No description provided for @serverMusicDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete recording?'**
  String get serverMusicDeleteTitle;

  /// No description provided for @serverMusicDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get serverMusicDeleteAction;

  /// No description provided for @accountStartTitle.
  ///
  /// In en, this message translates to:
  /// **'Account setup'**
  String get accountStartTitle;

  /// No description provided for @accountStartNewDeviceMessage.
  ///
  /// In en, this message translates to:
  /// **'aiui can use external services: AI models and MCP servers. This requires an electronic recovery key and an account on the server. There is also an offline mode that processes everything locally on this device — for advanced users.'**
  String get accountStartNewDeviceMessage;

  /// No description provided for @accountStartNewUser.
  ///
  /// In en, this message translates to:
  /// **'New user'**
  String get accountStartNewUser;

  /// No description provided for @accountStartEnterKey.
  ///
  /// In en, this message translates to:
  /// **'Existing user: enter key'**
  String get accountStartEnterKey;

  /// No description provided for @accountStartLoadConfig.
  ///
  /// In en, this message translates to:
  /// **'Load configuration from file…'**
  String get accountStartLoadConfig;

  /// No description provided for @accountStartLoadConfigPrefix.
  ///
  /// In en, this message translates to:
  /// **'If you already have a saved configuration file, '**
  String get accountStartLoadConfigPrefix;

  /// No description provided for @accountStartLoadConfigLink.
  ///
  /// In en, this message translates to:
  /// **'load it'**
  String get accountStartLoadConfigLink;

  /// No description provided for @accountStartLoadConfigSuffix.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get accountStartLoadConfigSuffix;

  /// No description provided for @accountStartReuseEmailNote.
  ///
  /// In en, this message translates to:
  /// **'If you already registered on the server but did not save your recovery key, choose “New user” and use the same e-mail address.'**
  String get accountStartReuseEmailNote;

  /// No description provided for @accountCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get accountCopy;

  /// No description provided for @accountCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied to the clipboard.'**
  String get accountCopied;

  /// No description provided for @accountCopyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Copy is not available here — select the words and copy them manually.'**
  String get accountCopyUnavailable;

  /// No description provided for @accountDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get accountDone;

  /// No description provided for @accountWorking.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get accountWorking;

  /// No description provided for @accountKeySaved.
  ///
  /// In en, this message translates to:
  /// **'The recovery key was saved on this device.'**
  String get accountKeySaved;

  /// No description provided for @accountKeySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The recovery key could not be saved.'**
  String get accountKeySaveFailed;

  /// No description provided for @accountRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get accountRetry;

  /// No description provided for @accountNoKeyPanel.
  ///
  /// In en, this message translates to:
  /// **'Create a recovery key to save settings, register on the server and move your data.'**
  String get accountNoKeyPanel;

  /// No description provided for @accountCreateKeyNow.
  ///
  /// In en, this message translates to:
  /// **'Create key'**
  String get accountCreateKeyNow;

  /// No description provided for @accountNewUserTitle.
  ///
  /// In en, this message translates to:
  /// **'New recovery key'**
  String get accountNewUserTitle;

  /// No description provided for @accountNewUserIntro.
  ///
  /// In en, this message translates to:
  /// **'A new recovery key was created for this device. It is the only way to restore your account and data.'**
  String get accountNewUserIntro;

  /// No description provided for @accountNewUserWarning.
  ///
  /// In en, this message translates to:
  /// **'Write down these 12 words and keep them in a safe place. Anyone who has them can access your account. You can view them later in Settings.'**
  String get accountNewUserWarning;

  /// No description provided for @accountNewUserViewNow.
  ///
  /// In en, this message translates to:
  /// **'View now'**
  String get accountNewUserViewNow;

  /// No description provided for @accountNewUserHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get accountNewUserHide;

  /// No description provided for @accountNewUserNotSavedWarning.
  ///
  /// In en, this message translates to:
  /// **'The recovery key is not saved. If you close this window without writing it down, it will be lost.'**
  String get accountNewUserNotSavedWarning;

  /// No description provided for @accountNewUserRegisterPrompt.
  ///
  /// In en, this message translates to:
  /// **'You can register an account on the server now, or do it later. Registration is optional.'**
  String get accountNewUserRegisterPrompt;

  /// No description provided for @accountNewUserRegisterButton.
  ///
  /// In en, this message translates to:
  /// **'Enter an e-mail to register…'**
  String get accountNewUserRegisterButton;

  /// No description provided for @accountNewUserSkip.
  ///
  /// In en, this message translates to:
  /// **'Continue without registration'**
  String get accountNewUserSkip;

  /// No description provided for @accountNoServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Not connected to a server'**
  String get accountNoServerTitle;

  /// No description provided for @accountNoServerMessage.
  ///
  /// In en, this message translates to:
  /// **'You created a new recovery key and a local configuration on this device, but you are not connected to any server. Without an aiui-compatible server the app cannot work. You can connect to a server later in Settings.'**
  String get accountNoServerMessage;

  /// No description provided for @accountNoServerExternal.
  ///
  /// In en, this message translates to:
  /// **'Alternatively, you can configure your own external AI models and MCP servers.'**
  String get accountNoServerExternal;

  /// No description provided for @accountConfigureServerNow.
  ///
  /// In en, this message translates to:
  /// **'Configure server now'**
  String get accountConfigureServerNow;

  /// No description provided for @accountOkClose.
  ///
  /// In en, this message translates to:
  /// **'OK, close this window'**
  String get accountOkClose;

  /// No description provided for @accountRecoveryEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter recovery key'**
  String get accountRecoveryEntryTitle;

  /// No description provided for @accountRecoveryEntryHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your 12 words in order.'**
  String get accountRecoveryEntryHint;

  /// No description provided for @accountRecoveryEntryInvalidWord.
  ///
  /// In en, this message translates to:
  /// **'Unknown word'**
  String get accountRecoveryEntryInvalidWord;

  /// No description provided for @accountRecoveryEntryChecksumInvalid.
  ///
  /// In en, this message translates to:
  /// **'The words do not form a valid recovery key. Check the order and spelling.'**
  String get accountRecoveryEntryChecksumInvalid;

  /// No description provided for @accountRecoveryEntryIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Enter all 12 words.'**
  String get accountRecoveryEntryIncomplete;

  /// No description provided for @accountRecoveryEntryHasAccount.
  ///
  /// In en, this message translates to:
  /// **'I have an account on the server'**
  String get accountRecoveryEntryHasAccount;

  /// No description provided for @accountRecoveryEntryContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get accountRecoveryEntryContinue;

  /// No description provided for @accountRecoveryEntryChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the account on the server…'**
  String get accountRecoveryEntryChecking;

  /// No description provided for @accountRecoveryEntryUnknownKey.
  ///
  /// In en, this message translates to:
  /// **'The server does not know this recovery key. You can register it as a new user.'**
  String get accountRecoveryEntryUnknownKey;

  /// No description provided for @accountRecoveryEntryWordHint.
  ///
  /// In en, this message translates to:
  /// **'Word {number}'**
  String accountRecoveryEntryWordHint(int number);

  /// No description provided for @accountRegisterTitle.
  ///
  /// In en, this message translates to:
  /// **'Register on the server'**
  String get accountRegisterTitle;

  /// No description provided for @accountRegisterExplanation.
  ///
  /// In en, this message translates to:
  /// **'Enter an e-mail to register this recovery key on the server. You can also do this later.'**
  String get accountRegisterExplanation;

  /// No description provided for @accountRegisterEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'E-mail'**
  String get accountRegisterEmailLabel;

  /// No description provided for @accountRegisterEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an e-mail address.'**
  String get accountRegisterEmailRequired;

  /// No description provided for @accountRegisterEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid e-mail address.'**
  String get accountRegisterEmailInvalid;

  /// No description provided for @accountRegisterSubmit.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get accountRegisterSubmit;

  /// No description provided for @accountAuthActive.
  ///
  /// In en, this message translates to:
  /// **'Signed in to the server.'**
  String get accountAuthActive;

  /// No description provided for @accountAuthEmailSent.
  ///
  /// In en, this message translates to:
  /// **'Check your e-mail to confirm the registration.'**
  String get accountAuthEmailSent;

  /// No description provided for @accountEmailSentTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your e-mail'**
  String get accountEmailSentTitle;

  /// No description provided for @accountEmailSentBody.
  ///
  /// In en, this message translates to:
  /// **'We sent a confirmation e-mail to {email}. Check your inbox and follow the instructions in the e-mail to complete registration.'**
  String accountEmailSentBody(String email);

  /// No description provided for @accountAuthRegistrationRequired.
  ///
  /// In en, this message translates to:
  /// **'An e-mail address is required to register this key.'**
  String get accountAuthRegistrationRequired;

  /// No description provided for @accountConfirmedRegistration.
  ///
  /// In en, this message translates to:
  /// **'I\'ve confirmed registration'**
  String get accountConfirmedRegistration;

  /// No description provided for @accountAuthConfirmRegistration.
  ///
  /// In en, this message translates to:
  /// **'This recovery key is already awaiting confirmation. Check your e-mail.'**
  String get accountAuthConfirmRegistration;

  /// No description provided for @accountAuthConfirmRegistrationWait.
  ///
  /// In en, this message translates to:
  /// **'This recovery key is already awaiting confirmation. Try again in {seconds} s.'**
  String accountAuthConfirmRegistrationWait(int seconds);

  /// No description provided for @accountAuthWaitToChangeEmail.
  ///
  /// In en, this message translates to:
  /// **'A different e-mail address was requested for this key recently. Try again later.'**
  String get accountAuthWaitToChangeEmail;

  /// No description provided for @accountAuthWaitToChangeEmailWait.
  ///
  /// In en, this message translates to:
  /// **'A different e-mail address was requested for this key recently. Try again in {seconds} s.'**
  String accountAuthWaitToChangeEmailWait(int seconds);

  /// No description provided for @accountAuthInvalidSignature.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the recovery key signature.'**
  String get accountAuthInvalidSignature;

  /// No description provided for @accountAuthRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again in {seconds} s.'**
  String accountAuthRateLimited(int seconds);

  /// No description provided for @accountAuthRateLimitedNoWait.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again later.'**
  String get accountAuthRateLimitedNoWait;

  /// No description provided for @accountAuthEmailKnown.
  ///
  /// In en, this message translates to:
  /// **'This e-mail is already known. If it belongs to you, enter this device\'s recovery key instead.'**
  String get accountAuthEmailKnown;

  /// No description provided for @accountAuthNonceInvalid.
  ///
  /// In en, this message translates to:
  /// **'The security challenge expired. Try again.'**
  String get accountAuthNonceInvalid;

  /// No description provided for @accountAuthUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the request. Try again.'**
  String get accountAuthUnauthorized;

  /// No description provided for @accountAuthNetwork.
  ///
  /// In en, this message translates to:
  /// **'The server {address} could not be reached. Check the connection and try again.'**
  String accountAuthNetwork(String address);

  /// No description provided for @accountAuthProtocol.
  ///
  /// In en, this message translates to:
  /// **'The server returned an unexpected response.'**
  String get accountAuthProtocol;

  /// No description provided for @accountAuthHttpError.
  ///
  /// In en, this message translates to:
  /// **'The server reported an error (HTTP {status}).'**
  String accountAuthHttpError(int status);

  /// No description provided for @accountAuthUnsupportedAlgorithm.
  ///
  /// In en, this message translates to:
  /// **'The server does not support any signing algorithm available on this device.'**
  String get accountAuthUnsupportedAlgorithm;

  /// No description provided for @accountAuthNoKey.
  ///
  /// In en, this message translates to:
  /// **'No recovery key is configured on this device.'**
  String get accountAuthNoKey;

  /// No description provided for @accountAuthLimit.
  ///
  /// In en, this message translates to:
  /// **'A server limit was reached. Try again later.'**
  String get accountAuthLimit;

  /// No description provided for @accountAuthGeneric.
  ///
  /// In en, this message translates to:
  /// **'The request failed ({code}).'**
  String accountAuthGeneric(String code);

  /// No description provided for @accountAuthSuspended.
  ///
  /// In en, this message translates to:
  /// **'This account is suspended.'**
  String get accountAuthSuspended;

  /// No description provided for @accountAuthDeleted.
  ///
  /// In en, this message translates to:
  /// **'This account was deleted.'**
  String get accountAuthDeleted;

  /// No description provided for @accountStateUnconfigured.
  ///
  /// In en, this message translates to:
  /// **'No recovery key'**
  String get accountStateUnconfigured;

  /// No description provided for @accountStateUnregistered.
  ///
  /// In en, this message translates to:
  /// **'Not registered on the server'**
  String get accountStateUnregistered;

  /// No description provided for @accountStatePending.
  ///
  /// In en, this message translates to:
  /// **'Awaiting e-mail confirmation'**
  String get accountStatePending;

  /// No description provided for @accountStateActive.
  ///
  /// In en, this message translates to:
  /// **'Registered'**
  String get accountStateActive;

  /// No description provided for @accountStateSuspended.
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get accountStateSuspended;

  /// No description provided for @accountStateDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get accountStateDeleted;

  /// No description provided for @accountStateError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get accountStateError;

  /// No description provided for @accountSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountSettingsTitle;

  /// No description provided for @accountSettingsStateLabel.
  ///
  /// In en, this message translates to:
  /// **'Account state: {state}'**
  String accountSettingsStateLabel(String state);

  /// No description provided for @accountSettingsNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get accountSettingsNameLabel;

  /// No description provided for @accountSettingsNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a display name.'**
  String get accountSettingsNameRequired;

  /// No description provided for @accountSettingsTimezoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Timezone'**
  String get accountSettingsTimezoneLabel;

  /// No description provided for @accountSettingsTimezoneUnset.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get accountSettingsTimezoneUnset;

  /// No description provided for @accountSettingsLocationLabel.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get accountSettingsLocationLabel;

  /// No description provided for @accountSettingsRegister.
  ///
  /// In en, this message translates to:
  /// **'Register on the server'**
  String get accountSettingsRegister;

  /// No description provided for @accountSettingsShowKey.
  ///
  /// In en, this message translates to:
  /// **'Show recovery key'**
  String get accountSettingsShowKey;

  /// No description provided for @accountSettingsEnterKey.
  ///
  /// In en, this message translates to:
  /// **'Enter recovery key'**
  String get accountSettingsEnterKey;

  /// No description provided for @accountSettingsSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to the server'**
  String get accountSettingsSignIn;

  /// No description provided for @accountReRegisterLink.
  ///
  /// In en, this message translates to:
  /// **'Re-register with other e-mail'**
  String get accountReRegisterLink;

  /// No description provided for @accountReRegisterTitle.
  ///
  /// In en, this message translates to:
  /// **'Re-register with another e-mail'**
  String get accountReRegisterTitle;

  /// No description provided for @accountReRegisterContinue.
  ///
  /// In en, this message translates to:
  /// **'I understand, continue'**
  String get accountReRegisterContinue;

  /// No description provided for @accountReRegisterWarningPrefix.
  ///
  /// In en, this message translates to:
  /// **'You are already registered on the server. Registering again will transfer your account to a new account, but that requires a transfer confirmation from the old account. If you no longer have access to the old e-mail, the transfer will not be possible. In that case you can '**
  String get accountReRegisterWarningPrefix;

  /// No description provided for @accountReRegisterWarningNewKey.
  ///
  /// In en, this message translates to:
  /// **'create a new recovery key'**
  String get accountReRegisterWarningNewKey;

  /// No description provided for @accountReRegisterWarningSuffix.
  ///
  /// In en, this message translates to:
  /// **' and register with a new account.'**
  String get accountReRegisterWarningSuffix;

  /// No description provided for @accountSettingsShowKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your recovery key'**
  String get accountSettingsShowKeyTitle;

  /// No description provided for @accountSettingsShowKeyWarning.
  ///
  /// In en, this message translates to:
  /// **'These words are the only way to restore your account. Do not show them to anyone.'**
  String get accountSettingsShowKeyWarning;

  /// No description provided for @accountSettingsShowKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'No recovery key is stored on this device.'**
  String get accountSettingsShowKeyMissing;

  /// No description provided for @accountSettingsShowKeyFailed.
  ///
  /// In en, this message translates to:
  /// **'The stored recovery key could not be read.'**
  String get accountSettingsShowKeyFailed;

  /// No description provided for @settingsDangerZone.
  ///
  /// In en, this message translates to:
  /// **'Danger zone'**
  String get settingsDangerZone;

  /// No description provided for @settingsDeleteAll.
  ///
  /// In en, this message translates to:
  /// **'Delete all settings on this device'**
  String get settingsDeleteAll;

  /// No description provided for @deleteAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete all data?'**
  String get deleteAllTitle;

  /// No description provided for @deleteAllWarning.
  ///
  /// In en, this message translates to:
  /// **'All data will be deleted from this device (settings, keys and everything else).'**
  String get deleteAllWarning;

  /// No description provided for @deleteAllNote.
  ///
  /// In en, this message translates to:
  /// **'You can save the configuration file first. If you use a server, the configuration is saved there and restored when you enter the recovery key.'**
  String get deleteAllNote;

  /// No description provided for @deleteAllViewKey.
  ///
  /// In en, this message translates to:
  /// **'View key'**
  String get deleteAllViewKey;

  /// No description provided for @deleteAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'Yes, delete everything'**
  String get deleteAllConfirm;

  /// No description provided for @deleteAllFailed.
  ///
  /// In en, this message translates to:
  /// **'Some data could not be deleted: {message}'**
  String deleteAllFailed(String message);

  /// No description provided for @actionHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get actionHelp;

  /// No description provided for @helpRegisterTitle.
  ///
  /// In en, this message translates to:
  /// **'About server registration'**
  String get helpRegisterTitle;

  /// No description provided for @helpRegisterBody.
  ///
  /// In en, this message translates to:
  /// **'Registering on an aiui-compatible server links your recovery key to an account identified by your e-mail. The account holds your balance and lets you save your settings to the server and restore them on another device by entering the same recovery key. Registration is optional — without it the app still works locally.'**
  String get helpRegisterBody;

  /// No description provided for @helpRecoveryKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'About the recovery key'**
  String get helpRecoveryKeyTitle;

  /// No description provided for @helpRecoveryKeyBody.
  ///
  /// In en, this message translates to:
  /// **'The recovery key is a 12-word phrase that identifies your account across devices. Write it down and keep it safe — it is the only way to restore your account and data, and anyone who has it can access your account.'**
  String get helpRecoveryKeyBody;

  /// No description provided for @helpNewUserTitle.
  ///
  /// In en, this message translates to:
  /// **'About the recovery key'**
  String get helpNewUserTitle;

  /// No description provided for @helpNoServerTitle.
  ///
  /// In en, this message translates to:
  /// **'About servers'**
  String get helpNoServerTitle;

  /// No description provided for @helpNoServerBody.
  ///
  /// In en, this message translates to:
  /// **'The app can connect to an aiui-compatible server to store settings, register an account and sync across devices. Without a server the app still runs locally.'**
  String get helpNoServerBody;

  /// No description provided for @accountRegisterWarningPrefix.
  ///
  /// In en, this message translates to:
  /// **'If you already have an account, do not register it again — this detaches all your other devices and their data is lost. Instead, '**
  String get accountRegisterWarningPrefix;

  /// No description provided for @accountRegisterWarningSuffix.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get accountRegisterWarningSuffix;

  /// No description provided for @accountAuthEmailKnownPrefix.
  ///
  /// In en, this message translates to:
  /// **'This e-mail is already known. If it belongs to you, '**
  String get accountAuthEmailKnownPrefix;

  /// No description provided for @accountAuthEmailKnownSuffix.
  ///
  /// In en, this message translates to:
  /// **' instead.'**
  String get accountAuthEmailKnownSuffix;

  /// No description provided for @accountEnterRecoveryKeyLink.
  ///
  /// In en, this message translates to:
  /// **'enter your recovery key on this device'**
  String get accountEnterRecoveryKeyLink;

  /// No description provided for @accountRegisterViewKeyPrefix.
  ///
  /// In en, this message translates to:
  /// **'You can '**
  String get accountRegisterViewKeyPrefix;

  /// No description provided for @accountRegisterViewKeyLink.
  ///
  /// In en, this message translates to:
  /// **'view your current recovery key'**
  String get accountRegisterViewKeyLink;

  /// No description provided for @accountRegisterViewKeySuffix.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get accountRegisterViewKeySuffix;

  /// No description provided for @settingsSoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get settingsSoundTitle;

  /// No description provided for @settingsSoundSettings.
  ///
  /// In en, this message translates to:
  /// **'Sound settings'**
  String get settingsSoundSettings;

  /// No description provided for @settingsPlaybackDevice.
  ///
  /// In en, this message translates to:
  /// **'Playback device'**
  String get settingsPlaybackDevice;

  /// No description provided for @settingsRecordingDevice.
  ///
  /// In en, this message translates to:
  /// **'Recording device'**
  String get settingsRecordingDevice;

  /// No description provided for @settingsDefaultDevice.
  ///
  /// In en, this message translates to:
  /// **'Default device'**
  String get settingsDefaultDevice;

  /// No description provided for @settingsUnknownDevice.
  ///
  /// In en, this message translates to:
  /// **'Unknown device'**
  String get settingsUnknownDevice;

  /// No description provided for @settingsTestSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Test speaker'**
  String get settingsTestSpeaker;

  /// No description provided for @settingsTestMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Test microphone'**
  String get settingsTestMicrophone;

  /// No description provided for @settingsStopTestMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Stop microphone test'**
  String get settingsStopTestMicrophone;

  /// No description provided for @settingsMicrophoneLevel.
  ///
  /// In en, this message translates to:
  /// **'Microphone level'**
  String get settingsMicrophoneLevel;

  /// No description provided for @settingsSoundTestFailed.
  ///
  /// In en, this message translates to:
  /// **'The sound test failed.'**
  String get settingsSoundTestFailed;

  /// No description provided for @settingsSoundChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'The sound setting was not saved.'**
  String get settingsSoundChangeFailed;

  /// No description provided for @settingsNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No devices found'**
  String get settingsNoDevices;

  /// No description provided for @settingsSoundSecureContext.
  ///
  /// In en, this message translates to:
  /// **'The microphone requires a secure context (HTTPS or localhost).'**
  String get settingsSoundSecureContext;

  /// No description provided for @settingsSoundPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission was denied. Allow it in the browser: address-bar lock → Site settings → Microphone → Allow.'**
  String get settingsSoundPermissionDenied;

  /// No description provided for @settingsSoundRequestPermission.
  ///
  /// In en, this message translates to:
  /// **'Request microphone permission'**
  String get settingsSoundRequestPermission;

  /// No description provided for @recoveryQrShow.
  ///
  /// In en, this message translates to:
  /// **'Show QR code'**
  String get recoveryQrShow;

  /// No description provided for @recoveryQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Recovery key QR code'**
  String get recoveryQrTitle;

  /// No description provided for @recoveryQrHint.
  ///
  /// In en, this message translates to:
  /// **'Scan this code on another device to enter the recovery key.'**
  String get recoveryQrHint;

  /// No description provided for @recoveryQrScan.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get recoveryQrScan;

  /// No description provided for @recoveryQrScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan recovery key'**
  String get recoveryQrScanTitle;

  /// No description provided for @recoveryQrScanHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the recovery key QR code.'**
  String get recoveryQrScanHint;

  /// No description provided for @recoveryQrInvalid.
  ///
  /// In en, this message translates to:
  /// **'This QR code is not a valid recovery key.'**
  String get recoveryQrInvalid;

  /// No description provided for @recoveryQrCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera is not available.'**
  String get recoveryQrCameraUnavailable;

  /// No description provided for @recoveryQrPickImage.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get recoveryQrPickImage;

  /// No description provided for @recoveryQrWarning.
  ///
  /// In en, this message translates to:
  /// **'This code is secret and gives full access to your account. Only show it to a trusted device.'**
  String get recoveryQrWarning;

  /// No description provided for @panelFinishSetup.
  ///
  /// In en, this message translates to:
  /// **'Finish setup'**
  String get panelFinishSetup;

  /// No description provided for @panelBalance.
  ///
  /// In en, this message translates to:
  /// **'Top up balance'**
  String get panelBalance;

  /// No description provided for @finishSetupMessage.
  ///
  /// In en, this message translates to:
  /// **'Complete the required setup to start using the app.'**
  String get finishSetupMessage;

  /// No description provided for @finishSetupRegister.
  ///
  /// In en, this message translates to:
  /// **'Register on the server'**
  String get finishSetupRegister;

  /// No description provided for @finishSetupCheckStatus.
  ///
  /// In en, this message translates to:
  /// **'Check registration status'**
  String get finishSetupCheckStatus;

  /// No description provided for @finishSetupRequestNewKey.
  ///
  /// In en, this message translates to:
  /// **'Request new key'**
  String get finishSetupRequestNewKey;

  /// No description provided for @finishSetupEmailSent.
  ///
  /// In en, this message translates to:
  /// **'The letter has been sent — check your e-mail.'**
  String get finishSetupEmailSent;

  /// No description provided for @finishSetupOtherEmailPrefix.
  ///
  /// In en, this message translates to:
  /// **'You can '**
  String get finishSetupOtherEmailPrefix;

  /// No description provided for @finishSetupOtherEmailLink.
  ///
  /// In en, this message translates to:
  /// **'set another e-mail'**
  String get finishSetupOtherEmailLink;

  /// No description provided for @finishSetupOtherEmailSuffix.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get finishSetupOtherEmailSuffix;

  /// No description provided for @finishSetupKeyCreatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Key created'**
  String get finishSetupKeyCreatedTitle;

  /// No description provided for @finishSetupKeyCreatedBody.
  ///
  /// In en, this message translates to:
  /// **'A new recovery key has been created and saved on this device.'**
  String get finishSetupKeyCreatedBody;

  /// No description provided for @finishSetupViewKeyPrefix.
  ///
  /// In en, this message translates to:
  /// **'You can '**
  String get finishSetupViewKeyPrefix;

  /// No description provided for @finishSetupViewKeyLink.
  ///
  /// In en, this message translates to:
  /// **'view key'**
  String get finishSetupViewKeyLink;

  /// No description provided for @finishSetupViewKeySuffix.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get finishSetupViewKeySuffix;

  /// No description provided for @balancePanelEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your balance is empty. Top it up to continue using the server.'**
  String get balancePanelEmpty;

  /// No description provided for @balancePanelLow.
  ///
  /// In en, this message translates to:
  /// **'Your balance is low. Top it up to continue using the server.'**
  String get balancePanelLow;

  /// No description provided for @balanceTopUpAction.
  ///
  /// In en, this message translates to:
  /// **'Top up'**
  String get balanceTopUpAction;

  /// No description provided for @balanceTopUpDebugStub.
  ///
  /// In en, this message translates to:
  /// **'The app is currently in debug mode; contact the developer.'**
  String get balanceTopUpDebugStub;

  /// No description provided for @settingsVadTitle.
  ///
  /// In en, this message translates to:
  /// **'VAD'**
  String get settingsVadTitle;

  /// No description provided for @settingsVadMinSpeech.
  ///
  /// In en, this message translates to:
  /// **'Minimum speech duration (ms)'**
  String get settingsVadMinSpeech;

  /// No description provided for @settingsVadSilence.
  ///
  /// In en, this message translates to:
  /// **'Silence duration (ms)'**
  String get settingsVadSilence;

  /// No description provided for @settingsVadHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'About voice activity detection'**
  String get settingsVadHelpTitle;

  /// No description provided for @settingsVadHelpBody.
  ///
  /// In en, this message translates to:
  /// **'Minimum speech duration: how long speech must be heard before the system treats it as the start of a message; short noises are filtered out. Silence duration: how long silence must last before the system treats the message as finished; this pause ends a message.'**
  String get settingsVadHelpBody;

  /// No description provided for @menuSpeakers.
  ///
  /// In en, this message translates to:
  /// **'Speaker recognition…'**
  String get menuSpeakers;

  /// No description provided for @speakerTitle.
  ///
  /// In en, this message translates to:
  /// **'Speaker recognition'**
  String get speakerTitle;

  /// No description provided for @speakerConfigUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The configuration is unavailable, so voices cannot be edited.'**
  String get speakerConfigUnavailable;

  /// No description provided for @speakerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No voices yet. Add a voice to store speaker samples.'**
  String get speakerEmpty;

  /// No description provided for @speakerAddVoice.
  ///
  /// In en, this message translates to:
  /// **'Add voice'**
  String get speakerAddVoice;

  /// No description provided for @speakerAddVoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Add voice'**
  String get speakerAddVoiceTitle;

  /// No description provided for @speakerRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename voice'**
  String get speakerRenameTitle;

  /// No description provided for @speakerNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Voice name'**
  String get speakerNameLabel;

  /// No description provided for @speakerNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a voice name.'**
  String get speakerNameRequired;

  /// No description provided for @speakerRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get speakerRename;

  /// No description provided for @speakerStorageServer.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get speakerStorageServer;

  /// No description provided for @speakerStorageLocal.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get speakerStorageLocal;

  /// No description provided for @speakerStorageBoth.
  ///
  /// In en, this message translates to:
  /// **'Server and local'**
  String get speakerStorageBoth;

  /// No description provided for @speakerSampleCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No samples} =1{1 sample} other{{count} samples}}'**
  String speakerSampleCount(int count);

  /// No description provided for @speakerMinSamplesNote.
  ///
  /// In en, this message translates to:
  /// **'3 or more samples are needed for recognition.'**
  String get speakerMinSamplesNote;

  /// No description provided for @speakerAddSample.
  ///
  /// In en, this message translates to:
  /// **'Add sample'**
  String get speakerAddSample;

  /// No description provided for @speakerSampleTitle.
  ///
  /// In en, this message translates to:
  /// **'Record a sample — {name}'**
  String speakerSampleTitle(String name);

  /// No description provided for @speakerSampleHint.
  ///
  /// In en, this message translates to:
  /// **'Speak clearly for at least {minSeconds} s (maximum {maxSeconds} s).'**
  String speakerSampleHint(String minSeconds, String maxSeconds);

  /// No description provided for @speakerSampleStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get speakerSampleStop;

  /// No description provided for @speakerSampleRetry.
  ///
  /// In en, this message translates to:
  /// **'Record again'**
  String get speakerSampleRetry;

  /// No description provided for @speakerSampleElapsed.
  ///
  /// In en, this message translates to:
  /// **'{elapsed} / {max} s'**
  String speakerSampleElapsed(String elapsed, String max);

  /// No description provided for @speakerSampleTooShort.
  ///
  /// In en, this message translates to:
  /// **'The sample is too short. Record at least {seconds} s.'**
  String speakerSampleTooShort(String seconds);

  /// No description provided for @speakerSampleAnalysisFailed.
  ///
  /// In en, this message translates to:
  /// **'The sample could not be analyzed.'**
  String get speakerSampleAnalysisFailed;

  /// No description provided for @speakerSampleUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'The sample could not be saved to the server: {message}'**
  String speakerSampleUploadFailed(String message);

  /// No description provided for @speakerTestButton.
  ///
  /// In en, this message translates to:
  /// **'Test recognition'**
  String get speakerTestButton;

  /// No description provided for @speakerTestTitle.
  ///
  /// In en, this message translates to:
  /// **'Test voice recognition'**
  String get speakerTestTitle;

  /// No description provided for @speakerTestHint.
  ///
  /// In en, this message translates to:
  /// **'Press Record, say something, then press Stop.'**
  String get speakerTestHint;

  /// No description provided for @speakerTestRecord.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get speakerTestRecord;

  /// No description provided for @speakerTestRecognized.
  ///
  /// In en, this message translates to:
  /// **'Recognized: {name}'**
  String speakerTestRecognized(String name);

  /// No description provided for @speakerTestConfidence.
  ///
  /// In en, this message translates to:
  /// **'Confidence: {percent}%'**
  String speakerTestConfidence(int percent);

  /// No description provided for @speakerTestDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration: {seconds} s'**
  String speakerTestDuration(String seconds);

  /// No description provided for @speakerTestUnknown.
  ///
  /// In en, this message translates to:
  /// **'No voice recognized'**
  String get speakerTestUnknown;

  /// No description provided for @speakerTestRetry.
  ///
  /// In en, this message translates to:
  /// **'Record again'**
  String get speakerTestRetry;

  /// No description provided for @speakerTestTooShort.
  ///
  /// In en, this message translates to:
  /// **'The recording was too short.'**
  String get speakerTestTooShort;

  /// No description provided for @speakerTestNoVoices.
  ///
  /// In en, this message translates to:
  /// **'Enroll a voice first'**
  String get speakerTestNoVoices;

  /// No description provided for @speakerEraseSamples.
  ///
  /// In en, this message translates to:
  /// **'Erase all samples'**
  String get speakerEraseSamples;

  /// No description provided for @speakerDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete voice'**
  String get speakerDelete;

  /// No description provided for @speakerSaveConfigToServer.
  ///
  /// In en, this message translates to:
  /// **'Save configuration to server'**
  String get speakerSaveConfigToServer;

  /// No description provided for @speakerSampleProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing sample…'**
  String get speakerSampleProcessing;

  /// No description provided for @speakerServerDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'The server copy could not be deleted: {message}'**
  String speakerServerDeleteFailed(String message);

  /// No description provided for @serverDeviceShareAction.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get serverDeviceShareAction;

  /// No description provided for @serverDeviceShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share device'**
  String get serverDeviceShareTitle;

  /// No description provided for @serverDeviceShareBody.
  ///
  /// In en, this message translates to:
  /// **'Give this 6-digit code to the other account. It expires in 15 minutes.'**
  String get serverDeviceShareBody;

  /// No description provided for @serverDeviceMultiAccount.
  ///
  /// In en, this message translates to:
  /// **'Multi-account'**
  String get serverDeviceMultiAccount;

  /// No description provided for @serverAuthorizeShareAction.
  ///
  /// In en, this message translates to:
  /// **'Authorize by share code'**
  String get serverAuthorizeShareAction;

  /// No description provided for @serverRecognitionShareBody.
  ///
  /// In en, this message translates to:
  /// **'To share a device, enable voice recognition or use wake-word recognition — configure this on the client.'**
  String get serverRecognitionShareBody;

  /// No description provided for @serverRecognitionRecipientBody.
  ///
  /// In en, this message translates to:
  /// **'To be recognized on this device, enable voice detection and add voices, and/or add wake words for detection.'**
  String get serverRecognitionRecipientBody;

  /// No description provided for @serverRecognitionOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get serverRecognitionOk;

  /// No description provided for @serverRecognitionEnableLink.
  ///
  /// In en, this message translates to:
  /// **'enable voice recognition on this account'**
  String get serverRecognitionEnableLink;

  /// No description provided for @serverRecognitionAddVoicesLink.
  ///
  /// In en, this message translates to:
  /// **'enable voice detection and add voices'**
  String get serverRecognitionAddVoicesLink;

  /// No description provided for @serverRecognitionAddWakeWordsLink.
  ///
  /// In en, this message translates to:
  /// **'add wake words for detection'**
  String get serverRecognitionAddWakeWordsLink;

  /// No description provided for @serverRecognitionEnableFailed.
  ///
  /// In en, this message translates to:
  /// **'Voice recognition could not be enabled: {message}'**
  String serverRecognitionEnableFailed(String message);

  /// No description provided for @serverRecognitionEnableNotSaved.
  ///
  /// In en, this message translates to:
  /// **'The setting was not saved to the server.'**
  String get serverRecognitionEnableNotSaved;

  /// No description provided for @settingsSpeakerRecognitionTitle.
  ///
  /// In en, this message translates to:
  /// **'Speaker recognition'**
  String get settingsSpeakerRecognitionTitle;

  /// No description provided for @settingsSpeakerRecognitionLocal.
  ///
  /// In en, this message translates to:
  /// **'Local recognition'**
  String get settingsSpeakerRecognitionLocal;

  /// No description provided for @settingsSpeakerRecognitionServer.
  ///
  /// In en, this message translates to:
  /// **'Server recognition'**
  String get settingsSpeakerRecognitionServer;

  /// No description provided for @settingsSpeakerRecognitionNoServerHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to an AIUI server to change this setting.'**
  String get settingsSpeakerRecognitionNoServerHint;

  /// No description provided for @settingsSpeakerRecognitionHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'About speaker recognition'**
  String get settingsSpeakerRecognitionHelpTitle;

  /// No description provided for @settingsSpeakerRecognitionHelpBody.
  ///
  /// In en, this message translates to:
  /// **'Local recognition identifies speakers on this device. Server recognition identifies speakers on the AIUI server for shared devices. The two switches are independent.'**
  String get settingsSpeakerRecognitionHelpBody;

  /// No description provided for @settingsSpeakerRecognitionSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The server setting could not be saved: {message}'**
  String settingsSpeakerRecognitionSaveFailed(String message);

  /// No description provided for @xiaozhiDetectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Xiaozhi detection'**
  String get xiaozhiDetectionTitle;

  /// No description provided for @xiaozhiDetectByVoice.
  ///
  /// In en, this message translates to:
  /// **'By voice'**
  String get xiaozhiDetectByVoice;

  /// No description provided for @xiaozhiDetectByWakeWord.
  ///
  /// In en, this message translates to:
  /// **'By wake word'**
  String get xiaozhiDetectByWakeWord;

  /// No description provided for @xiaozhiWakeWordLabel.
  ///
  /// In en, this message translates to:
  /// **'Wake word'**
  String get xiaozhiWakeWordLabel;

  /// No description provided for @xiaozhiWakeWordHint.
  ///
  /// In en, this message translates to:
  /// **'Phrase that wakes the device.'**
  String get xiaozhiWakeWordHint;

  /// No description provided for @xiaozhiDetectionNoServer.
  ///
  /// In en, this message translates to:
  /// **'Connect to an AIUI server to change these settings.'**
  String get xiaozhiDetectionNoServer;

  /// No description provided for @xiaozhiDropUnrecognized.
  ///
  /// In en, this message translates to:
  /// **'Close the connection when the client isn\'t recognized'**
  String get xiaozhiDropUnrecognized;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ru', 'yue', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hans':
            return AppLocalizationsZhHans();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ru':
      return AppLocalizationsRu();
    case 'yue':
      return AppLocalizationsYue();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
