// ignore_for_file: deprecated_member_use, depend_on_referenced_packages

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Yue Chinese Cantonese (`yue`).
class AppLocalizationsYue extends AppLocalizations {
  AppLocalizationsYue([String locale = 'yue']) : super(locale);

  @override
  String get appTitle => 'aiui';

  @override
  String get actionOk => '確定';

  @override
  String get actionClose => '閂';

  @override
  String get actionCancel => '取消';

  @override
  String get actionSave => '儲存';

  @override
  String get actionAllow => '允許';

  @override
  String get actionReject => '拒絕';

  @override
  String get actionSend => '傳送';

  @override
  String get menuSettings => '設定…';

  @override
  String get menuSave => '儲存設定…';

  @override
  String get menuLoad => '載入設定…';

  @override
  String get menuCodices => '法典…';

  @override
  String get menuMcp => 'MCP 伺服器…';

  @override
  String get menuServer => '伺服器操作…';

  @override
  String get codexTitle => '法典編輯器';

  @override
  String get codexLocal => '本機';

  @override
  String get codexServer => '伺服器';

  @override
  String get codexDefault => '預設法典';

  @override
  String get codexServerDefault => '伺服器預設法典';

  @override
  String get codexAdd => '新增法典';

  @override
  String get codexEdit => '編輯法典';

  @override
  String get codexDelete => '刪除';

  @override
  String get codexDeleteTitle => '刪除法典？';

  @override
  String codexDeleteBody(String id) {
    return '刪除法典「$id」？';
  }

  @override
  String get codexId => 'ID';

  @override
  String get codexDescription => '描述';

  @override
  String get codexBody => '內容';

  @override
  String get codexPreview => '預覽';

  @override
  String get codexSource => '原始碼';

  @override
  String get codexCopy => '複製內容';

  @override
  String get codexPaste => '貼上內容';

  @override
  String get codexFromFile => '由檔案載入內容…';

  @override
  String get codexSave => '儲存';

  @override
  String get codexDuplicateId => '呢個 ID 已經用咗。';

  @override
  String get codexIdRequired => '請輸入 ID。';

  @override
  String get codexServerUnavailable => '連接到伺服器先可以編輯伺服器法典。';

  @override
  String get codexServerSyncFailed => '載入唔到伺服器法典。';

  @override
  String get codexSaved => '法典已儲存。';

  @override
  String get codexEmpty => '仲未有法典。';

  @override
  String get codexHelpTitle => '關於法典';

  @override
  String get codexHelpBody =>
      '法典係模型嘅角色同初始指示。ID 同描述係俾你睇；內容會傳送俾模型，可以用 markdown。模型可以喺對話中切換法典。';

  @override
  String get dialogConfigUnavailableTitle => '設定不可用';

  @override
  String get dialogConfigUnavailableSaveMessage => '已儲存嘅設定唔可用；儲存已停用。';

  @override
  String get dialogConfigUnavailableRepairMessage => '已儲存嘅設定唔可用；請喺設定度修復。';

  @override
  String get dialogConfigNotExportedTitle => '設定未匯出';

  @override
  String get dialogConfigExportFailed => '匯出唔到設定。';

  @override
  String get saveOutcomeSaved => '已經由平台對話框儲存。';

  @override
  String get saveOutcomeCancelled => '儲存對話框已取消；冇嘢改變。';

  @override
  String get saveOutcomeFailed => '平台儲存對話框失敗。';

  @override
  String get saveOutcomeNotRequested => '冇要求儲存對話框。';

  @override
  String get storedOnlySaved => '只係儲存咗檔案；文件冇改變';

  @override
  String get storedUnchanged => '冇改變';

  @override
  String get appliedUnchanged => '已套用嘅設定：冇改變。儲存唔會套用或者啟用設定。';

  @override
  String documentRevision(String revision) {
    return '文件修訂：$revision';
  }

  @override
  String get dialogConfigSavedTitle => '設定已儲存';

  @override
  String get dialogConfigExportTitle => '設定匯出';

  @override
  String get dialogImportRefusedTitle => '匯入被拒絕';

  @override
  String get importTooLargeMessage => '揀咗嘅檔案超過設定嘅匯入大小上限。冇嘢改變。';

  @override
  String get candidateRefused => '候選設定被拒絕。';

  @override
  String get nothingChangedMessage => '冇嘢改變：已儲存嘅文件同生效設定都冇改。';

  @override
  String get importReviewTitle => '審查設定匯入';

  @override
  String importFileLabel(String fileName) {
    return '檔案：$fileName';
  }

  @override
  String get importWholeDocument => '整份文件匯入：會取代成個設定。';

  @override
  String get importMigrated => '來源已升級到目前版本。';

  @override
  String get importChangesHeader => '改動（只顯示路徑；唔會顯示值）：';

  @override
  String importAddedPaths(String paths) {
    return '新增：$paths';
  }

  @override
  String importChangedPaths(String paths) {
    return '改咗：$paths';
  }

  @override
  String importRemovedPaths(String paths) {
    return '移除：$paths';
  }

  @override
  String get importNoChanges => '生效值冇改變。';

  @override
  String importPreservedInert(String paths) {
    return '保留嘅惰性擴展（保留，永遠唔執行）：$paths';
  }

  @override
  String get importMcpUnapproved => '呢次匯入帶入嘅 MCP 伺服器會保持未批准，喺你批准之前唔會連線。';

  @override
  String get importApplyAdvisory =>
      '程式庫報告嘅套用政策對整份文件匯入只係參考：就算程式庫話設定已套用，都可能要重新載入或者重啟。';

  @override
  String get importReplaceConfiguration => '取代設定';

  @override
  String get importStoredTitle => '設定匯入已儲存';

  @override
  String get configNotStored => '設定未儲存。';

  @override
  String get storedYes => '已儲存：係。';

  @override
  String get applyHostFailed => '已套用：寫入之後宿主應用程式處理器失敗。';

  @override
  String applyLibraryReports(String state) {
    return '已套用：程式庫報告「$state」；對整份文件匯入只係參考，仍然可能要重新載入或者重啟。';
  }

  @override
  String get applyUnknownState => '未知狀態';

  @override
  String get storedEditorRereadFailed => '已儲存，但編輯器重新讀取唔到文件。';

  @override
  String preservedInertShort(String paths) {
    return '保留嘅惰性擴展：$paths';
  }

  @override
  String get screenUnavailableTitle => '畫面不可用';

  @override
  String screenNotRegistered(String route) {
    return '路由「$route」冇註冊畫面。';
  }

  @override
  String screenBuilderNotWidget(String route) {
    return '路由「$route」嘅畫面建構器冇回傳 Flutter 元件。';
  }

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsRepairApplied => '設定已修復並重新打開。請重啟應用程式，套用到運行緊嘅服務。';

  @override
  String get settingsStillInvalidTitle => '設定仍然無效';

  @override
  String get settingsValidityViolated => '違反咗嘅有效規則：';

  @override
  String get settingsUnknownError => '未知錯誤';

  @override
  String get settingsRepairFromFile => '由檔案修復…';

  @override
  String settingsStorage(String label) {
    return '儲存：$label';
  }

  @override
  String settingsRevision(String revision) {
    return '修訂 $revision';
  }

  @override
  String get settingsStoredUnavailable => '已儲存嘅設定不可用';

  @override
  String get settingsAppearanceTitle => '外觀同語言';

  @override
  String get settingsThemeMode => '主題模式';

  @override
  String get themeModeSystem => '跟隨系統';

  @override
  String get themeModeLight => '淺色';

  @override
  String get themeModeDark => '深色';

  @override
  String get settingsThemePreset => '主題預設';

  @override
  String get settingsPresetDefault => '預設';

  @override
  String get themeSignal => '訊號';

  @override
  String get themeAurora => '極光';

  @override
  String get themeEmber => '餘燼';

  @override
  String get settingsDensity => '密度';

  @override
  String get densityComfortable => '舒適';

  @override
  String get densityStandard => '標準';

  @override
  String get densityCompact => '緊湊';

  @override
  String get settingsLanguage => '語言';

  @override
  String get settingsLanguageSystem => '跟隨系統';

  @override
  String get settingsWorkingAreaWidth => '工作區闊度佔比（%）';

  @override
  String get settingsWorkingAreaThreshold => '工作區闊度像素門檻';

  @override
  String get settingsResetAppearance => '重設所有外觀';

  @override
  String get settingsResetThemeGroup => '重設主題';

  @override
  String get settingsResetLayoutGroup => '重設版面';

  @override
  String get settingsResetLocalizationGroup => '重設語言';

  @override
  String get settingsResetConversationGroup => '重設對話';

  @override
  String get settingsCancelChanges => '取消未儲存嘅外觀改動';

  @override
  String get settingsCollapseAll => '全部摺疊';

  @override
  String get settingsExpandAll => '全部展開';

  @override
  String get settingsAdvancedMode => '進階設定';

  @override
  String get settingsSwitchSimple => '切換去簡單模式';

  @override
  String get settingsAllSettings => '所有設定';

  @override
  String get settingsAllSettingsPanel => '所有設定';

  @override
  String get settingsReturnSimple => '返去簡單模式';

  @override
  String get settingsAdvancedWarningTitle => '所有設定';

  @override
  String get settingsAdvancedWarningBody =>
      '呢個模式會顯示所有設定，包括危險嘅設定。改咗佢哋可能會整壞應用程式，或者令資料同存取權流失。';

  @override
  String get settingsAdvancedWarningConfirm => '好，我明白風險';

  @override
  String get settingsAdvancedWarningCancel => '取消';

  @override
  String get settingsSetModeTitle => '設定模式';

  @override
  String get settingsModeIntro => '揀邊度處理聲音同文字。預設會改圖同／或 MCP 設定；目前模式會高亮顯示。';

  @override
  String get settingsModeOfflineWarning =>
      '離線工作係專業模式：要自己加 AI 供應商同模型，否則應用程式處理唔到聲音同文字。';

  @override
  String get settingsModeOffline => '離線工作，用自己嘅 AI 模型';

  @override
  String get settingsModeLocalServer => '本地處理，模型喺伺服器';

  @override
  String get settingsModeServerFull => '全部喺伺服器處理';

  @override
  String settingsModeConfirmTitle(String mode) {
    return '套用「$mode」模式？';
  }

  @override
  String get settingsModeConfirmBodyOffline =>
      '圖會保持原樣。AIUI MCP 會停用，伺服器模型節點（如果有）會關閉，所以手動改嘅圖會保留。';

  @override
  String get settingsModeConfirmBodyLocalServer =>
      '圖會換成基本本機圖（一個伺服器模型節點同一個工具呼叫器）。AIUI MCP 會啟用，其他 MCP 伺服器唔變；手動改嘅圖可能會唔見。';

  @override
  String get settingsModeConfirmBodyServerFull =>
      '成個圖會換成伺服器節點、音訊裝置同聊天。AIUI MCP 同所有已設定嘅 MCP 伺服器都會停用，所以手動改嘅圖可能會唔見。';

  @override
  String get settingsModeHelpOffline =>
      '應用程式完全喺呢部裝置用你自己嘅 AI 供應商同模型運行。圖維持不變；伺服器模型節點會關閉，AIUI MCP 會停用。請加供應商同模型，然後自己調整圖。呢個係進階專業模式。';

  @override
  String get settingsModeHelpLocalServer =>
      '圖喺呢部裝置運行，但語音模型喺 AIUI 伺服器運行。會寫入一個有伺服器模型節點同工具呼叫器嘅基本圖，啟用 AIUI MCP，其他 MCP 伺服器維持不變。';

  @override
  String get settingsModeHelpServerFull =>
      '所有聲音同文字處理都喺 AIUI 伺服器運行；應用程式當終端使用。圖會縮到得伺服器節點、聲音裝置同聊天，AIUI MCP 會停用，所有已設定嘅 MCP 伺服器都會關閉。';

  @override
  String get settingsModeApply => '套用';

  @override
  String get settingsModeCancel => '取消';

  @override
  String get settingsModeResultOffline => '已套用離線模式。請加自己嘅 AI 供應商同模型，然後調整圖。';

  @override
  String get settingsModeResultLocalServer => '已套用本地處理。圖喺呢部裝置運行，模型喺伺服器。';

  @override
  String get settingsModeResultServerFull =>
      '已套用伺服器模式。所有聲音同文字處理而家都喺伺服器運行；應用程式當終端使用。';

  @override
  String get settingsProvidersTitle => 'AI 供應商同 AI 模型';

  @override
  String get settingsProvidersHelp =>
      '供應商係應用程式連接嚟攞語音同文字模型嘅 AI 服務。可以由範本加入供應商，然後編輯位址、存放 API 金鑰嘅秘密項目名稱同模型。其他設定係會合併到供應商項目嘅 JSON 物件。';

  @override
  String get settingsProvidersAdd => '加入供應商';

  @override
  String get settingsProvidersAddTitle => '加入供應商';

  @override
  String get settingsProvidersTemplate => '範本';

  @override
  String get settingsProvidersTemplateQwen => 'Qwen 語音';

  @override
  String get settingsProvidersTemplateQwenInternational => 'Qwen 語音（國際）';

  @override
  String get settingsProvidersTemplateOther => '其他';

  @override
  String get settingsProvidersId => 'ID';

  @override
  String get settingsProvidersIdRequired => '請輸入供應商 ID。';

  @override
  String get settingsProvidersIdFixed => '供應商 ID 係設定入面嘅鍵，唔可以更改。';

  @override
  String get settingsProvidersUrl => 'URL';

  @override
  String get settingsProvidersApiKey => 'API 金鑰';

  @override
  String get settingsProvidersApiKeyHint => '存放金鑰嘅秘密項目名稱；金鑰值永遠唔會寫入設定。';

  @override
  String get settingsProvidersModel => '即時模型';

  @override
  String get settingsModelVoice => '聲線';

  @override
  String get settingsProvidersRegion => '區域';

  @override
  String get settingsProvidersWorkspaceId => 'Workspace ID';

  @override
  String get settingsProvidersOtherSettings => '其他設定（JSON）';

  @override
  String get settingsProvidersOtherHint => '會合併到呢個供應商嘅 JSON 物件。無效 JSON 唔會套用。';

  @override
  String settingsProvidersOtherInvalid(String message) {
    return '無效 JSON：$message';
  }

  @override
  String get settingsProvidersOtherNotObject => '值必須係 JSON 物件。';

  @override
  String get settingsProvidersSave => '儲存';

  @override
  String get settingsProvidersSaved => '供應商設定已套用。';

  @override
  String get settingsProvidersEmpty => '未設定任何供應商。請加入一個。';

  @override
  String get settingsProvidersEnabled => '已啟用';

  @override
  String get settingsMcpTitle => 'MCP 伺服器';

  @override
  String get settingsMcpHelp =>
      'MCP 伺服器透過 MCP 協定為應用程式提供額外工具。你可以使用 AIUI 伺服器嘅工具，亦可以逐個伺服器管理。伺服器管理會喺之後嘅版本提供。';

  @override
  String get settingsMcpUseAiui => '使用 AIUI 伺服器嘅 MCP';

  @override
  String get settingsMcpNoServerHint => '連接到 AIUI 伺服器後就可以用佢嘅 MCP 工具。';

  @override
  String get settingsMcpEmpty => '未設定任何 MCP 伺服器。';

  @override
  String get settingsMcpAddServer => '加入 MCP 伺服器';

  @override
  String get settingsMcpComingSoon => '逐個管理 MCP 伺服器會喺之後嘅版本提供。';

  @override
  String get settingsMcpSaved => 'MCP 設定已套用。';

  @override
  String get settingsServerConfigTitle => '伺服器設定';

  @override
  String get settingsServerConfigHelpTitle => '關於伺服器設定';

  @override
  String get settingsServerConfigHelpBody =>
      '呢一區顯示儲存在帳戶伺服器上嘅設定：伺服器圖同相關設定。而家係預留位置；編輯功能會喺之後版本提供。設定會喺啟動同首次連線時自動同步。';

  @override
  String get settingsServerConfigPlaceholder => '編輯伺服器設定會喺之後版本提供。';

  @override
  String get settingsServerConfigNotConnected => '連線到伺服器就可以設定。';

  @override
  String get settingsServerConfigEdit => '編輯伺服器設定';

  @override
  String get serverConfigMcpSection => '外部 MCP 伺服器';

  @override
  String get serverConfigMcpSectionHelp =>
      '呢啲係儲存在 AIUI 伺服器上、屬於你帳戶嘅 MCP 伺服器。喺呢度加入或移除，然後上傳設定去套用改動。';

  @override
  String get serverConfigMcpAddress => '位址';

  @override
  String get serverConfigMcpAddressHint => 'https://host[:port][/path]';

  @override
  String get serverConfigMcpAddressInvalid => '請輸入有效嘅 http(s) URL';

  @override
  String get serverConfigMcpToken => '權杖';

  @override
  String get serverConfigMcpTokenHint => '保留「...」唔改就保留已儲存嘅密鑰';

  @override
  String get serverConfigMcpTimeout => '逾時（秒）';

  @override
  String get serverConfigMcpTimeoutHint => '秒，可以唔填';

  @override
  String get serverConfigMcpTimeoutInvalid => '請輸入整數秒數（1–3600）';

  @override
  String get serverConfigMcpRemove => '移除';

  @override
  String get serverConfigMcpAdd => '加入伺服器';

  @override
  String get serverConfigMcpEmpty => '冇外部 MCP 伺服器。';

  @override
  String get serverConfigUpload => '更新伺服器設定';

  @override
  String get serverConfigReset => '將伺服器設定重設為預設';

  @override
  String get serverConfigUploaded => '伺服器設定已儲存。';

  @override
  String get settingsStoreOnServer => '將設定儲存到伺服器';

  @override
  String get settingsStoreOnServerHint => '所有設定都會儲存到伺服器，之後可以載入。';

  @override
  String get settingsRestoreFromServer => '從伺服器還原設定';

  @override
  String get settingsRestoreConfirmTitle => '要從伺服器還原設定嗎？';

  @override
  String get settingsRestoreConfirmBody => '呢部裝置而家嘅設定會被伺服器上儲存嘅副本取代。';

  @override
  String get settingsRestoreConfirmApply => '還原';

  @override
  String get settingsStoredOnServer => '設定已儲存到伺服器。';

  @override
  String get settingsStoreFailed => '儲存唔到設定到伺服器。';

  @override
  String get settingsRestoredFromServer => '設定已從伺服器還原。';

  @override
  String get settingsRestoreFailed => '還原唔到伺服器上嘅設定。';

  @override
  String get settingsRestoreNoFile => '伺服器上冇已儲存嘅設定。';

  @override
  String get settingsLoadFromServerTitle => '要從伺服器載入設定嗎？';

  @override
  String get settingsLoadFromServerBody => '喺伺服器搵到呢個帳戶儲存嘅設定。要用佢哋取代而家嘅設定嗎？';

  @override
  String get settingsLoadFromServerApply => '載入設定';

  @override
  String get settingsLoadFromServerNewerTimestampTitle => '要從伺服器載入較新嘅設定嗎？';

  @override
  String get settingsLoadFromServerNewerTimestampBody =>
      '伺服器上嘅副本時間較新，但版本同呢部裝置相同。要用佢取代而家嘅設定嗎？';

  @override
  String get configSyncConflictTitle => '設定喺另一部裝置改咗';

  @override
  String get configSyncConflictBody => '另一部裝置改咗呢個設定（例如你喺另一部裝置編輯咗設定）。';

  @override
  String get configSyncConflictTakeServer => '由伺服器攞';

  @override
  String get configSyncConflictReplaceServer => '取代伺服器上嘅副本';

  @override
  String get settingsStoreOverwriteTitle => '要覆蓋伺服器上較新嘅設定嗎？';

  @override
  String get settingsStoreOverwriteBody =>
      '另一部裝置已經喺伺服器儲存咗相同或較新版本嘅設定。仍然要覆蓋伺服器上嘅副本嗎？';

  @override
  String get settingsStoreOverwriteProceed => '覆蓋';

  @override
  String get settingsRestoreStatusNewer => '伺服器上嘅副本比呢部裝置嘅設定較新。';

  @override
  String get settingsRestoreStatusSameRevisionNewer =>
      '伺服器上嘅副本時間較新，但版本同呢部裝置相同。';

  @override
  String get settingsRestoreStatusNotNewer => '伺服器上嘅副本唔比呢部裝置嘅設定較新。';

  @override
  String get serverConfigResetDone => '伺服器設定已重設為預設。';

  @override
  String get serverConfigResetConfirmTitle => '重設伺服器設定？';

  @override
  String get serverConfigResetConfirmBody => '呢個會刪除儲存在伺服器上嘅設定並還原預設值。';

  @override
  String get serverConfigResetConfirmCancel => '取消';

  @override
  String get serverConfigResetConfirmApply => '重設';

  @override
  String get serverConfigUploadFailed => '儲存唔到伺服器設定。';

  @override
  String get serverConfigModelSettings => '模型設定';

  @override
  String get serverConfigModelSettingsHelp => '設定伺服器模型嘅聲線。留空就用伺服器預設值。';

  @override
  String get serverConfigTemplatesSection => '圖範本';

  @override
  String get serverConfigTemplatesSectionHelp =>
      '由營運者定義嘅預設，可以一個動作切換伺服器端嘅圖（模型、法典、工具）。揀咗之後會覆寫伺服器上呢啲區段；其他設定維持不變。';

  @override
  String get serverConfigTemplateLabel => '範本';

  @override
  String get serverConfigTemplateEmpty => '呢個伺服器冇可用嘅圖範本。';

  @override
  String get serverConfigTemplateLoadFailed => '載入唔到圖範本。';

  @override
  String get serverConfigTemplateSelect => '揀呢個範本';

  @override
  String get serverConfigTemplateConfirmTitle => '要套用呢個圖範本嗎？';

  @override
  String get serverConfigTemplateConfirmBody =>
      '呢個會用範本內容覆寫部分伺服器設定（例如圖、法典、工具或 MCP 伺服器）。其他設定維持不變。';

  @override
  String get serverConfigTemplateConfirmCancel => '取消';

  @override
  String get serverConfigTemplateConfirmApply => '套用';

  @override
  String get serverConfigTemplateDone => '已套用圖範本。';

  @override
  String get serverConfigConflictTitle => '兩邊嘅設定都改咗';

  @override
  String get serverConfigConflictBody => '呢部裝置同伺服器上嘅設定都改咗。想保留邊一份？';

  @override
  String get serverConfigConflictUseDevice => '用呢部裝置嘅設定';

  @override
  String get serverConfigConflictUseServer => '用伺服器嘅設定';

  @override
  String get serverConfigConflictHelpTitle => '關於呢個衝突';

  @override
  String serverConfigConflictHelpBody(
    String deviceRevision,
    String serverRevision,
  ) {
    return '裝置上次同步嘅修訂係 $deviceRevision；伺服器而家嘅修訂係 $serverRevision。「用呢部裝置嘅設定」會上傳呢部裝置嘅設定並取代伺服器嘅設定。「用伺服器嘅設定」會用伺服器設定取代呢部裝置嘅設定，並丟棄本機改動。';
  }

  @override
  String get serverConfigConflictNoRevision => '仲未同步';

  @override
  String get settingsHelpSetMode => '關於設定模式';

  @override
  String get settingsHelpProviders => '關於 AI 供應商同 AI 模型';

  @override
  String get settingsHelpMcp => '關於 MCP 伺服器';

  @override
  String get settingsHelpAccount => '關於帳戶部分';

  @override
  String get settingsHelpAccountBody =>
      '呢部分管理復原金鑰同伺服器帳戶：註冊、登入、攞伺服器權杖，同埋顯示喺呢部裝置儲存嘅金鑰。帳戶淨係靠復原金鑰運作；冇伺服器時，應用程式一樣可以本機用。';

  @override
  String get settingsHelpAppearance => '關於外觀同語言';

  @override
  String get settingsHelpAppearanceBody =>
      '揀主題預設、淺色或者深色模式、密度同語言，再設定工作區闊度同臨界值。改動會即刻套用同即時顯示；無效嘅值會保留最後可用嘅設定。';

  @override
  String get settingsHelpServer => '關於伺服器設定';

  @override
  String get settingsHelpServerBody =>
      '伺服器地址係你嘅 aiui 相容伺服器運行嘅地方；留空就用頁面來源。註冊會將復原金鑰連結到嗰個伺服器上嘅帳戶，攞權杖或者更新權杖會取得伺服器面板所用嘅帳戶權杖。權杖唔會儲存。';

  @override
  String get settingsHelpDanger => '關於危險地帶';

  @override
  String get settingsHelpDangerBody =>
      '呢個動作會刪除喺呢部裝置儲存嘅所有嘢：設定、復原金鑰、伺服器工作階段同所有本機資料。冇得復原。如果之後可能需要，請先儲存設定或者抄低復原金鑰。';

  @override
  String get settingsChangesApplied => '外觀改動已套用。';

  @override
  String settingsChangeNotStored(String message) {
    return '改動未儲存：$message';
  }

  @override
  String settingsUnsupportedLocale(String locale) {
    return '揀咗嘅語言「$locale」唔可用；已顯示後備語言。';
  }

  @override
  String get settingsInvalidAppearance => '外觀草稿無效；最後可用嘅外觀會繼續生效。';

  @override
  String get mcpTitle => 'MCP 伺服器';

  @override
  String get mcpConfigUnavailable => '設定不可用，所以改唔到 MCP 伺服器。';

  @override
  String get mcpNoServers => '未設定 MCP 伺服器。請喺設定樹嘅 tools.mcp.servers 加一個，然後喺度批准。';

  @override
  String get mcpAllTools => '所有工具';

  @override
  String mcpAllowedList(String list) {
    return '已允許：$list';
  }

  @override
  String get mcpUseServer => '使用呢個伺服器';

  @override
  String get mcpUseServerHint => '停用咗嘅伺服器唔會連線，佢哋嘅工具亦唔會提供畀模型。';

  @override
  String get mcpApproved => '已批准';

  @override
  String get mcpApprovedHint => '用戶已批准呢個伺服器。';

  @override
  String get mcpNotApprovedHint => '未批准。新加或者匯入嘅伺服器喺你批准之前會保持唔活躍。';

  @override
  String get mcpEditAllowedTools => '編輯允許嘅工具…';

  @override
  String mcpAllowedToolsTitle(String serverId) {
    return '允許嘅工具 — $serverId';
  }

  @override
  String get mcpAllowedToolsHint => '用逗號或者換行分隔嘅遠端工具名。空白清單會載入伺服器提供嘅所有工具。';

  @override
  String mcpChangeNotStored(String message) {
    return '改動未儲存：$message';
  }

  @override
  String get chatDemoTitle => 'aiui 對話示範';

  @override
  String get chatNoMessages => '仲未有訊息';

  @override
  String get chatAttach => '附加檔案';

  @override
  String get chatTypeMessage => '輸入訊息';

  @override
  String get chatStopAnswer => '停止目前回答';

  @override
  String get chatChangeCodex => '轉換法典';

  @override
  String get chatCodexSwitched => '已轉換法典。';

  @override
  String get chatCodexSwitchFailed => '轉換法典失敗。';

  @override
  String get chatCodexServerOnly => '只有連線伺服器時先可以轉換法典。';

  @override
  String get chatStartVoice => '開始語音輸入';

  @override
  String get chatStopVoice => '停止語音輸入';

  @override
  String get chatListening => '聽緊';

  @override
  String get chatRecording => '錄音中';

  @override
  String get chatStartingMicrophone => '正在啟動麥克風…';

  @override
  String get chatMicrophoneOff => '麥克風已關閉';

  @override
  String get chatMicrophoneUnavailable => '麥克風無法使用';

  @override
  String get chatSend => '傳送';

  @override
  String get chatConfirmationRequired => '需要確認';

  @override
  String chatAttachment(String name) {
    return '附件：$name';
  }

  @override
  String chatStagedAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已準備 $count 個附件',
      zero: '冇準備好嘅附件',
    );
    return '$_temp0';
  }

  @override
  String get chatStreaming => '串流緊…';

  @override
  String get chatCancelled => '已取消';

  @override
  String chatTranscript(String text) {
    return '轉錄：$text';
  }

  @override
  String chatTranscriptPartial(String text) {
    return '轉錄（部分）：$text';
  }

  @override
  String chatToolStatus(String tool, String state) {
    return '$tool：$state';
  }

  @override
  String chatTask(String tool, String state) {
    return '任務 $tool：$state';
  }

  @override
  String chatTaskNoTool(String state) {
    return '任務：$state';
  }

  @override
  String chatConfirmation(String tool) {
    return '確認：$tool';
  }

  @override
  String get chatAnswered => '已回答';

  @override
  String get chatNote => '備註';

  @override
  String get chatSessionError => '工作階段錯誤';

  @override
  String chatErrorCode(String code) {
    return '錯誤代碼：$code';
  }

  @override
  String get stateRunning => '運行緊';

  @override
  String get stateComplete => '完成';

  @override
  String get stateError => '錯誤';

  @override
  String get statePending => '等待中';

  @override
  String get stateStarted => '已開始';

  @override
  String get stateProgress => '進行緊';

  @override
  String get stateCompleted => '已完成';

  @override
  String get stateFailed => '失敗';

  @override
  String get stateCancelled => '已取消';

  @override
  String demoAnswer(String text) {
    return '示範回答：$text';
  }

  @override
  String get demoAnswerEmpty => '示範回答';

  @override
  String demoAttachmentReceived(int bytes) {
    final intl.NumberFormat bytesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String bytesString = bytesNumberFormat.format(bytes);

    return '已收到 $bytesString 位元組';
  }

  @override
  String get demoConfirmationAnswered => '確認已回答';

  @override
  String get demoSearchedWeb => '搜尋咗網絡';

  @override
  String get demoPreparedUser => '請記住我個名。';

  @override
  String get demoPreparedAssistant => '當然——我會記住。';

  @override
  String get demoPreparedTranscript => '記住我個名。';

  @override
  String get demoAttachmentText => '準備好嘅示範附件（仲未有平台檔案對話框）。';

  @override
  String get a11yUserMessage => '你嘅訊息';

  @override
  String get a11yAssistantMessage => '助理訊息';

  @override
  String get a11yToolStatus => '工具狀態';

  @override
  String get a11yErrorMessage => '錯誤訊息';

  @override
  String get uiContentUnavailable => '呢個畫面唔可用。';

  @override
  String get uiContentNotWidget => '畫面建構器回傳咗唔支援嘅內容類型。';

  @override
  String get uiContentBuilderFailed => '建構唔到畫面。';

  @override
  String get chatSecondaryPanelTitle => '對話詳情';

  @override
  String chatMessageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 條訊息',
      zero: '冇訊息',
    );
    return '$_temp0';
  }

  @override
  String chatPendingConfirmations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 個待確認項目',
      zero: '冇待確認項目',
    );
    return '$_temp0';
  }

  @override
  String get exportLabelConfiguration => '設定';

  @override
  String get exportLabelSecretStripped => '已移除密鑰嘅設定副本';

  @override
  String storedConfigurationLine(String state) {
    return '已儲存嘅設定：$state。';
  }

  @override
  String settingsContrastWarning(String roles) {
    return '調色板角色嘅文字對比度偏低：$roles。';
  }

  @override
  String get voiceModelDisconnected => '模型未連接';

  @override
  String get voiceModelConnecting => '正連接模型…';

  @override
  String get voiceModelConnected => '模型已連接';

  @override
  String get voiceModelError => '模型連接失敗';

  @override
  String get chatHangUp => '結束語音會話';

  @override
  String get chatReconnect => '連接';

  @override
  String get headerLowBalance => '餘額不足';

  @override
  String get headerBalanceEmpty => '餘額為空';

  @override
  String chatHeard(String text) {
    return '聽到：$text';
  }

  @override
  String get a11yAudioSpectrum => '即時音頻頻譜';

  @override
  String get a11yAudioWaveform => '即時麥克風波形';

  @override
  String a11yVoiceConnection(String status) {
    return '模型連接：$status';
  }

  @override
  String get voiceModelEvents => '模型事件';

  @override
  String get voiceModelEventsEmpty => '等待模型事件…';

  @override
  String get voiceModelEventsCopyAll => '全部複製';

  @override
  String get voiceModelEventsFilterHint => '過濾：字、+字、-字、\"兩個 字\"';

  @override
  String get voiceModelEventsFilterTooltip =>
      '用空格分隔標記。字或 +字 會顯示包含佢嘅記錄；-字 會隱藏呢啲記錄。引號保留空格；唔分大細楷。';

  @override
  String get voiceModelEventsWordWrap => '自動換行';

  @override
  String get voiceModelEventsWordWrapTooltip => '喺行內換行長日誌行';

  @override
  String get voiceModelEventsTruncate => '截短長訊息';

  @override
  String get voiceModelEventsTruncateTooltip => '縮短日誌入面嘅長內容。音訊永遠省略。';

  @override
  String get voiceModelEventsResizeTooltip => '拖動嚟調整日誌高度';

  @override
  String get voiceModelUsageTooltip => '呢個工作階段累計嘅模型用量';

  @override
  String voiceModelUsage(String value) {
    return '模型用量：$value';
  }

  @override
  String get panelRecording => '錄音';

  @override
  String get panelTurnTokens => '本輪 token';

  @override
  String get panelTotalTokens => 'Token 總計';

  @override
  String get panelServer => 'aiui.services';

  @override
  String get panelMcp => 'MCP 伺服器';

  @override
  String get panelServerSetup => '伺服器設定';

  @override
  String get mcpStatusNotConnected => '連接到伺服器先睇到 MCP 狀態。';

  @override
  String get mcpStatusEmpty => '冇 MCP 伺服器。';

  @override
  String get mcpStatusError => '載入唔到 MCP 狀態。';

  @override
  String get mcpStatusRetry => '再試';

  @override
  String get mcpStatusDetails => '詳細資料';

  @override
  String get mcpStatusDetailsTitle => 'MCP 伺服器錯誤';

  @override
  String get mcpStatusLoading => '載入緊…';

  @override
  String get mcpOriginLocal => '本機';

  @override
  String get mcpOriginServer => '伺服器';

  @override
  String get panelRecoveryKey => '復原金鑰';

  @override
  String get panelChat => '對話';

  @override
  String get panelDebug => '偵錯';

  @override
  String panelHide(String title) {
    return '隱藏$title';
  }

  @override
  String panelShow(String title) {
    return '顯示$title';
  }

  @override
  String panelDrag(String title) {
    return '拖曳以重新排序$title';
  }

  @override
  String panelResize(String title) {
    return '拖曳以調整$title高度';
  }

  @override
  String tokensInputCount(String count) {
    return '輸入：$count';
  }

  @override
  String tokensOutputCount(String count) {
    return '輸出：$count';
  }

  @override
  String tokensInputTextCount(String count) {
    return '輸入文字：$count';
  }

  @override
  String tokensOutputTextCount(String count) {
    return '輸出文字：$count';
  }

  @override
  String tokensInputAudioCount(String count) {
    return '輸入音訊：$count';
  }

  @override
  String tokensOutputAudioCount(String count) {
    return '輸出音訊：$count';
  }

  @override
  String get tokensNoUsage => '仲未有 token 用量';

  @override
  String get tokensTurnHint => '本輪用咗嘅 token';

  @override
  String serverBalance(String value) {
    return '餘額：$value';
  }

  @override
  String serverSpend(String value) {
    return '支出：$value';
  }

  @override
  String get serverBalanceUnavailable => '餘額不可用';

  @override
  String get serverBalanceHint => '餘額同支出由 aiui.services 伺服器提供。';

  @override
  String get serverRefresh => '重新整理';

  @override
  String serverIdentity(String name) {
    return '伺服器：$name';
  }

  @override
  String serverIdentityVersion(String name, String version) {
    return '伺服器：$name · $version';
  }

  @override
  String serverAccountStatus(String status) {
    return '狀態：$status';
  }

  @override
  String get serverNoApiKey => '未設定 API 金鑰';

  @override
  String get serverNoApiKeyHint =>
      '請設定 AIUI_SERVER_API_TOKEN（或除錯密鑰）先可以載入伺服器帳戶。';

  @override
  String get serverRegisterPrompt => '未喺伺服器度註冊。';

  @override
  String get serverRegisterAction => '註冊';

  @override
  String get serverAccountError => '帳戶錯誤。請喺設定度再試。';

  @override
  String get serverNotConfigured => '未連線到 aiui.services';

  @override
  String get serverNotConfiguredHint => '當應用程式連線到 aiui.services 伺服器時會顯示帳戶資料。';

  @override
  String get serverSetupMessage => '伺服器未設定。';

  @override
  String get serverSetupAction => '設定';

  @override
  String get serverSettingsTitle => '伺服器設定';

  @override
  String get serverSettingsAddress => '伺服器位址';

  @override
  String get serverSettingsToken => '權杖';

  @override
  String get serverSettingsNoToken => '冇權杖';

  @override
  String get serverSettingsRefreshToken => '更新權杖';

  @override
  String get serverSettingsGetToken => '攞權杖';

  @override
  String get serverOpenSettings => '打開伺服器設定';

  @override
  String get serverLoading => '正在載入伺服器資料…';

  @override
  String get serverErrorNetwork => '伺服器連唔到';

  @override
  String get serverErrorUnauthorized => 'API 金鑰無效或者過期咗';

  @override
  String get serverErrorServer => '伺服器錯誤';

  @override
  String get serverErrorProtocol => '伺服器回應有啲唔對路';

  @override
  String serverErrorDetail(String code, String message) {
    return '$code：$message';
  }

  @override
  String serverRecentSpend(String value) {
    return '最近支出：$value';
  }

  @override
  String serverLedgerSummary(String count) {
    return '歷史記錄：$count';
  }

  @override
  String serverLedgerLatest(String kind, String amount) {
    return '最近 $kind：$amount';
  }

  @override
  String get serverLedgerUnavailable => '支出歷史用唔到';

  @override
  String get serverDevicesTitle => '已連接嘅 xiaozhi 裝置';

  @override
  String get serverAuthorizeTitle => '授權 xiaozhi 裝置…';

  @override
  String get serverAuthorizeCodeLabel => '代碼';

  @override
  String get serverAuthorizeCodeHint => '123456';

  @override
  String get serverAuthorizeMacLabel => 'MAC';

  @override
  String get serverAuthorizeMacHint => 'xx:xx:xx:xx:xx:xx';

  @override
  String get serverAuthorizeCodeAction => '按代碼授權';

  @override
  String get serverAuthorizeMacAction => '按 MAC 授權';

  @override
  String get serverAuthorizeInvalidCode => '請輸入六位數字代碼。';

  @override
  String get serverAuthorizeInvalidMac => '請輸入 xx:xx:xx:xx:xx:xx 格式嘅 MAC 位址。';

  @override
  String get serverAuthorizeInvalidInput => '代碼或 MAC 唔啱';

  @override
  String get serverAuthorizeNotFound => '未收到呢部裝置嘅請求';

  @override
  String get serverAuthorizeSuccess => '裝置已授權。';

  @override
  String get serverAuthorizeTokenExpired => '登入已經過期，請重新登入。';

  @override
  String get serverDevicesEmpty => '冇已連接嘅裝置。';

  @override
  String get serverDevicesNever => '從未';

  @override
  String serverDevicesLastSeen(String time) {
    return '最後上線：$time';
  }

  @override
  String get serverDevicesRefresh => '重新整理';

  @override
  String get serverDevicesConnectLog => '睇連線日誌';

  @override
  String get serverConnectLogTitle => '連線日誌';

  @override
  String get serverConnectLogEmpty => '仲未有連線嘗試。';

  @override
  String get serverConnectLogVoiceRecognized => '已辨識聲紋';

  @override
  String get serverConnectLogNoVoices => '未辨識到聲紋';

  @override
  String get serverConnectLogWakeWordNoMatch => '未辨識到喚醒詞';

  @override
  String get serverConnectLogWakeWordRecognized => '已辨識喚醒詞';

  @override
  String get serverConnectLogDetectionDisabled => '辨識已停用';

  @override
  String get serverConnectLogSttFailed => '語音辨識錯誤';

  @override
  String get serverConnectLogTranscript => '辨識文字';

  @override
  String serverConnectLogRouted(String account) {
    return '已路由至 $account';
  }

  @override
  String get serverConnectLogDropped => '已丟棄';

  @override
  String get serverConnectLogCheckedAccounts => '檢查咗嘅帳戶';

  @override
  String get serverDeviceTokens => '用咗權杖';

  @override
  String get serverDevicesNoServerTitle => '未連接伺服器';

  @override
  String get serverDevicesNoServerHint => '連接伺服器並登入後就可以管理 xiaozhi 裝置。';

  @override
  String get serverDeviceRemoveAction => '刪除';

  @override
  String get serverDeviceRemoveTitle => '刪除裝置？';

  @override
  String serverDeviceRemoveConfirm(String mac) {
    return '刪除 xiaozhi 裝置 $mac？佢嘅存取權杖會失效。';
  }

  @override
  String get serverDeviceSharedBadge => '與你共享';

  @override
  String get serverDeviceSharedHint => '唔係你嘅裝置 — 由其他帳號分享俾你。';

  @override
  String get serverDeviceDetachAction => '解除分享';

  @override
  String get serverDeviceDetachTitle => '解除分享裝置？';

  @override
  String get serverDeviceDetachConfirm => '呢個會將裝置由你嘅帳號度移除。';

  @override
  String get serverMusicTitle => '已上傳嘅錄音';

  @override
  String get serverMusicUpload => '上傳錄音';

  @override
  String get serverMusicSelectFiles => '揀檔案';

  @override
  String get serverMusicSelectFolder => '揀資料夾';

  @override
  String serverMusicUploaded(int count) {
    return '已上傳 $count 段錄音';
  }

  @override
  String serverMusicUploadProgress(int done, int total) {
    return '上傳緊 $done / $total';
  }

  @override
  String get serverMusicEmpty => '仲未上傳任何錄音。';

  @override
  String get serverMusicDeleteTitle => '刪除錄音？';

  @override
  String get serverMusicDeleteAction => '刪除';

  @override
  String get accountStartTitle => '帳戶設定';

  @override
  String get accountStartNewDeviceMessage =>
      'aiui 可以用外部服務：AI 模型同 MCP 伺服器。咁樣就需要電子復原鎖匙同伺服器帳戶。另外有離線模式，所有處理都喺呢部裝置本機進行，適合進階用家。';

  @override
  String get accountStartNewUser => '新用戶';

  @override
  String get accountStartEnterKey => '現有用戶：輸入金鑰';

  @override
  String get accountStartLoadConfig => '由檔案載入設定…';

  @override
  String get accountStartLoadConfigPrefix => '如果你已經有儲存嘅設定檔，';

  @override
  String get accountStartLoadConfigLink => '載入佢';

  @override
  String get accountStartLoadConfigSuffix => '。';

  @override
  String get accountStartReuseEmailNote =>
      '如果你之前喺伺服器登記過但冇儲存復原鎖匙，請揀「新使用者」並用返同一個電郵。';

  @override
  String get accountCopy => '複製';

  @override
  String get accountCopied => '已複製到剪貼簿。';

  @override
  String get accountCopyUnavailable => '呢度複製唔到 — 請選取文字再手動複製。';

  @override
  String get accountDone => '搞掂';

  @override
  String get accountWorking => '處理緊…';

  @override
  String get accountKeySaved => '復原鎖匙已經儲存喺呢部裝置。';

  @override
  String get accountKeySaveFailed => '儲存唔到復原鎖匙。';

  @override
  String get accountRetry => '再試';

  @override
  String get accountNoKeyPanel => '建立復原金鑰以儲存設定、喺伺服器度註冊同搬移你嘅資料。';

  @override
  String get accountCreateKeyNow => '建立金鑰';

  @override
  String get accountNewUserTitle => '新復原鎖匙';

  @override
  String get accountNewUserIntro => '已經為呢部裝置建立新復原鎖匙。呢個係還原帳戶同資料嘅唯一方法。';

  @override
  String get accountNewUserWarning =>
      '請抄低呢 12 個字詞，好好保管。任何人攞到呢啲字詞都可以進入你嘅帳戶。之後可以喺設定度睇返。';

  @override
  String get accountNewUserViewNow => '而家睇';

  @override
  String get accountNewUserHide => '收埋';

  @override
  String get accountNewUserNotSavedWarning => '復原鎖匙未儲存。如果未抄低就閂咗呢個窗，鎖匙就會唔見。';

  @override
  String get accountNewUserRegisterPrompt => '你可以而家喺伺服器登記帳戶，或者遲啲先做。登記係自由嘅。';

  @override
  String get accountNewUserRegisterButton => '輸入 e-mail 去登記…';

  @override
  String get accountNewUserSkip => '唔登記，繼續';

  @override
  String get accountNoServerTitle => '未連接到伺服器';

  @override
  String get accountNoServerMessage =>
      '你已經喺呢部裝置建立咗新復原鎖匙同本機設定，但未連接到任何伺服器。冇 aiui 相容嘅伺服器，個 app 就運作唔到。你可以之後喺設定度連接伺服器。';

  @override
  String get accountNoServerExternal => '或者，你可以設定自己嘅外部 AI 模型同 MCP 伺服器。';

  @override
  String get accountConfigureServerNow => '而家設定伺服器';

  @override
  String get accountOkClose => '好，閂咗呢個窗';

  @override
  String get accountRecoveryEntryTitle => '輸入復原鎖匙';

  @override
  String get accountRecoveryEntryHint => '請順序輸入 12 個字詞。';

  @override
  String get accountRecoveryEntryInvalidWord => '唔識呢個字詞';

  @override
  String get accountRecoveryEntryChecksumInvalid => '呢啲字詞組成唔到有效嘅復原鎖匙。請檢查次序同串法。';

  @override
  String get accountRecoveryEntryIncomplete => '請輸入晒全部 12 個字詞。';

  @override
  String get accountRecoveryEntryHasAccount => '我喺伺服器已經有帳戶';

  @override
  String get accountRecoveryEntryContinue => '繼續';

  @override
  String get accountRecoveryEntryChecking => '正喺伺服器核對帳戶…';

  @override
  String get accountRecoveryEntryUnknownKey => '伺服器唔識呢條復原鎖匙。你可以將佢登記做新用戶。';

  @override
  String accountRecoveryEntryWordHint(int number) {
    return '第 $number 個字詞';
  }

  @override
  String get accountRegisterTitle => '喺伺服器登記';

  @override
  String get accountRegisterExplanation => '輸入 e-mail 去喺伺服器登記呢條復原鎖匙。都可以遲啲先做。';

  @override
  String get accountRegisterEmailLabel => 'E-mail';

  @override
  String get accountRegisterEmailRequired => '請輸入 e-mail 地址。';

  @override
  String get accountRegisterEmailInvalid => '請輸入有效嘅 e-mail 地址。';

  @override
  String get accountRegisterSubmit => '登記';

  @override
  String get accountAuthActive => '已經登入伺服器。';

  @override
  String get accountAuthEmailSent => '請檢查你嘅 e-mail 去確認登記。';

  @override
  String get accountEmailSentTitle => '請檢查你嘅 e-mail';

  @override
  String accountEmailSentBody(String email) {
    return '我哋已經寄咗確認電郵去 $email。請檢查收件匣，並跟住電郵入面嘅指示完成登記。';
  }

  @override
  String get accountAuthRegistrationRequired => '登記呢條鎖匙需要 e-mail 地址。';

  @override
  String get accountConfirmedRegistration => '我確認咗註冊';

  @override
  String get accountAuthConfirmRegistration => '呢條復原鎖匙已經等緊確認。請檢查你嘅 e-mail。';

  @override
  String accountAuthConfirmRegistrationWait(int seconds) {
    return '呢條復原鎖匙已經等緊確認。請喺 $seconds 秒後再試。';
  }

  @override
  String get accountAuthWaitToChangeEmail => '呢條鎖匙最近被要求改用另一個 e-mail 地址。請遲啲再試。';

  @override
  String accountAuthWaitToChangeEmailWait(int seconds) {
    return '呢條鎖匙最近被要求改用另一個 e-mail 地址。請喺 $seconds 秒後再試。';
  }

  @override
  String get accountAuthInvalidSignature => '伺服器拒絕咗復原鎖匙嘅簽章。';

  @override
  String accountAuthRateLimited(int seconds) {
    return '請求太多。請喺 $seconds 秒後再試。';
  }

  @override
  String get accountAuthRateLimitedNoWait => '請求太多。請遲啲再試。';

  @override
  String get accountAuthEmailKnown => '呢個 e-mail 已經存在。如果係你嘅，請改為輸入呢部裝置嘅復原鎖匙。';

  @override
  String get accountAuthNonceInvalid => '驗證挑戰過咗期。請再試。';

  @override
  String get accountAuthUnauthorized => '伺服器拒絕咗請求。請再試。';

  @override
  String accountAuthNetwork(String address) {
    return '連唔到伺服器 $address。請檢查連線再試。';
  }

  @override
  String get accountAuthProtocol => '伺服器回傳咗預期以外嘅回應。';

  @override
  String accountAuthHttpError(int status) {
    return '伺服器回報咗錯誤（HTTP $status）。';
  }

  @override
  String get accountAuthUnsupportedAlgorithm => '伺服器唔支援呢部裝置有嘅任何簽章演算法。';

  @override
  String get accountAuthNoKey => '呢部裝置未設定復原鎖匙。';

  @override
  String get accountAuthLimit => '到咗伺服器上限。請遲啲再試。';

  @override
  String accountAuthGeneric(String code) {
    return '請求失敗（$code）。';
  }

  @override
  String get accountAuthSuspended => '呢個帳戶已暫停。';

  @override
  String get accountAuthDeleted => '呢個帳戶已刪除。';

  @override
  String get accountStateUnconfigured => '冇復原鎖匙';

  @override
  String get accountStateUnregistered => '未喺伺服器登記';

  @override
  String get accountStatePending => '等緊 e-mail 確認';

  @override
  String get accountStateActive => '已登記';

  @override
  String get accountStateSuspended => '已暫停';

  @override
  String get accountStateDeleted => '已刪除';

  @override
  String get accountStateError => '錯誤';

  @override
  String get accountSettingsTitle => '帳戶';

  @override
  String accountSettingsStateLabel(String state) {
    return '帳戶狀態：$state';
  }

  @override
  String get accountSettingsNameLabel => '顯示名稱';

  @override
  String get accountSettingsNameRequired => '請輸入顯示名稱。';

  @override
  String get accountSettingsTimezoneLabel => '時區';

  @override
  String get accountSettingsTimezoneUnset => '未設定';

  @override
  String get accountSettingsLocationLabel => '位置';

  @override
  String get accountSettingsRegister => '喺伺服器登記';

  @override
  String get accountSettingsShowKey => '顯示復原鎖匙';

  @override
  String get accountSettingsEnterKey => '輸入復原鎖匙';

  @override
  String get accountSettingsSignIn => '登入伺服器';

  @override
  String get accountReRegisterLink => '用其他 e-mail 重新登記';

  @override
  String get accountReRegisterTitle => '用其他 e-mail 重新登記';

  @override
  String get accountReRegisterContinue => '我明白，繼續';

  @override
  String get accountReRegisterWarningPrefix =>
      '你已經喺伺服器登記咗。再登記會將你嘅帳戶轉移去新帳戶，但需要舊帳戶確認轉移。如果你已經用唔到舊 e-mail，就唔可以轉移。咁嘅情況下，你可以';

  @override
  String get accountReRegisterWarningNewKey => '建立新嘅復原鎖匙';

  @override
  String get accountReRegisterWarningSuffix => '，再用新帳戶登記。';

  @override
  String get accountSettingsShowKeyTitle => '你嘅復原鎖匙';

  @override
  String get accountSettingsShowKeyWarning => '呢啲字詞係還原帳戶嘅唯一方法。唔好俾任何人睇。';

  @override
  String get accountSettingsShowKeyMissing => '呢部裝置冇儲存復原鎖匙。';

  @override
  String get accountSettingsShowKeyFailed => '讀取唔到已儲存嘅復原鎖匙。';

  @override
  String get settingsDangerZone => '危險地帶';

  @override
  String get settingsDeleteAll => '刪除呢部裝置上所有設定';

  @override
  String get deleteAllTitle => '刪除所有資料？';

  @override
  String get deleteAllWarning => '呢部裝置上所有資料都會被刪除（設定、鎖匙同其他所有嘢）。';

  @override
  String get deleteAllNote => '你可以先儲存設定檔。如果你用伺服器，設定會儲存在嗰度，並喺輸入復原鎖匙時還原。';

  @override
  String get deleteAllViewKey => '睇鎖匙';

  @override
  String get deleteAllConfirm => '係，全部刪除';

  @override
  String deleteAllFailed(String message) {
    return '有部分資料刪除唔到：$message';
  }

  @override
  String get actionHelp => '說明';

  @override
  String get helpRegisterTitle => '關於伺服器登記';

  @override
  String get helpRegisterBody =>
      '喺 aiui 相容伺服器度登記，會將你嘅復原鎖匙連結到用 e-mail 識別嘅帳戶。帳戶會保存餘額，俾你將設定存去伺服器，仲可以喺其他裝置輸入同一條復原鎖匙嚟還原。登記係自選嘅——唔登記應用程式一樣可以喺本機用。';

  @override
  String get helpRecoveryKeyTitle => '關於復原鎖匙';

  @override
  String get helpRecoveryKeyBody =>
      '復原鎖匙係由 12 個字組成嘅短語，用嚟喺唔同裝置識別你嘅帳戶。請寫低佢並且好好保存——呢個係還原帳戶同資料嘅唯一方法，任何擁有佢嘅人都可以存取你嘅帳戶。';

  @override
  String get helpNewUserTitle => '關於復原鎖匙';

  @override
  String get helpNoServerTitle => '關於伺服器';

  @override
  String get helpNoServerBody =>
      '應用程式可以連去 aiui 相容伺服器嚟保存設定、登記帳戶同喺裝置之間同步。冇伺服器嘅時候，應用程式一樣可以喺本機運作。';

  @override
  String get accountRegisterWarningPrefix =>
      '如果你已經有帳戶，唔好再登記——咁會解除所有其他裝置嘅連結，佢哋嘅資料會冇咗。請改為';

  @override
  String get accountRegisterWarningSuffix => '。';

  @override
  String get accountAuthEmailKnownPrefix => '呢個 e-mail 已經存在。如果係你嘅，請改為';

  @override
  String get accountAuthEmailKnownSuffix => '。';

  @override
  String get accountEnterRecoveryKeyLink => '喺呢部裝置輸入復原鎖匙';

  @override
  String get accountRegisterViewKeyPrefix => '你可以';

  @override
  String get accountRegisterViewKeyLink => '睇返而家嘅復原鎖匙';

  @override
  String get accountRegisterViewKeySuffix => '。';

  @override
  String get settingsSoundTitle => '聲';

  @override
  String get settingsSoundSettings => '聲音設定';

  @override
  String get settingsPlaybackDevice => '播放裝置';

  @override
  String get settingsRecordingDevice => '錄音裝置';

  @override
  String get settingsDefaultDevice => '預設裝置';

  @override
  String get settingsUnknownDevice => '未知裝置';

  @override
  String get settingsTestSpeaker => '測試喇叭';

  @override
  String get settingsTestMicrophone => '測試麥克風';

  @override
  String get settingsStopTestMicrophone => '停止麥克風測試';

  @override
  String get settingsMicrophoneLevel => '麥克風音量';

  @override
  String get settingsSoundTestFailed => '聲音測試失敗。';

  @override
  String get settingsSoundChangeFailed => '聲音設定未儲存。';

  @override
  String get settingsNoDevices => '搵唔到裝置';

  @override
  String get settingsSoundSecureContext => '麥克風要安全來源（HTTPS 或 localhost）。';

  @override
  String get settingsSoundPermissionDenied =>
      '麥克風權限被拒絕。請喺瀏覽器允許：網址列鎖頭 → 網站設定 → 麥克風 → 允許。';

  @override
  String get settingsSoundRequestPermission => '要求麥克風權限';

  @override
  String get recoveryQrShow => '顯示二維碼';

  @override
  String get recoveryQrTitle => '恢復金鑰二維碼';

  @override
  String get recoveryQrHint => '喺另一部裝置掃描呢個碼嚟輸入恢復金鑰。';

  @override
  String get recoveryQrScan => '掃描二維碼';

  @override
  String get recoveryQrScanTitle => '掃描恢復金鑰';

  @override
  String get recoveryQrScanHint => '將鏡頭對準恢復金鑰嘅二維碼。';

  @override
  String get recoveryQrInvalid => '呢個二維碼唔係有效嘅恢復金鑰。';

  @override
  String get recoveryQrCameraUnavailable => '鏡頭用唔到。';

  @override
  String get recoveryQrPickImage => '揀張圖片';

  @override
  String get recoveryQrWarning => '呢個碼係機密，可以完全存取你嘅帳戶。只向信任嘅裝置顯示。';

  @override
  String get panelFinishSetup => '完成設定';

  @override
  String get panelBalance => '增值餘額';

  @override
  String get finishSetupMessage => '完成必要設定就可以開始用應用程式。';

  @override
  String get finishSetupRegister => '喺伺服器登記';

  @override
  String get finishSetupCheckStatus => '檢查登記狀態';

  @override
  String get finishSetupRequestNewKey => '請求新鎖匙';

  @override
  String get finishSetupEmailSent => '信件已經寄出——請檢查你嘅 e-mail。';

  @override
  String get finishSetupOtherEmailPrefix => '你可以';

  @override
  String get finishSetupOtherEmailLink => '設定另一個 e-mail';

  @override
  String get finishSetupOtherEmailSuffix => '。';

  @override
  String get finishSetupKeyCreatedTitle => '鎖匙已建立';

  @override
  String get finishSetupKeyCreatedBody => '新嘅復原鎖匙已經建立並儲存喺呢部裝置。';

  @override
  String get finishSetupViewKeyPrefix => '你可以';

  @override
  String get finishSetupViewKeyLink => '睇鎖匙';

  @override
  String get finishSetupViewKeySuffix => '。';

  @override
  String get balancePanelEmpty => '餘額用晒喇。請增值先可以繼續用伺服器。';

  @override
  String get balancePanelLow => '餘額唔多喇。請增值先可以繼續用伺服器。';

  @override
  String get balanceTopUpAction => '增值';

  @override
  String get balanceTopUpDebugStub => '應用程式而家喺除錯模式，請聯絡開發者。';

  @override
  String get settingsVadTitle => 'VAD';

  @override
  String get settingsVadMinSpeech => '最短語音持續時間（毫秒）';

  @override
  String get settingsVadSilence => '靜音持續時間（毫秒）';

  @override
  String get settingsVadHelpTitle => '關於語音活動檢測';

  @override
  String get settingsVadHelpBody =>
      '最短語音持續時間：語音要持續幾耐，系統先會當係訊息開始；短暫噪音會被過濾。靜音持續時間：靜音要持續幾耐，系統先會當訊息完咗；呢段停頓會結束訊息。';

  @override
  String get menuSpeakers => '說話者識別…';

  @override
  String get speakerTitle => '說話者識別';

  @override
  String get speakerConfigUnavailable => '設定不可用，改唔到聲線。';

  @override
  String get speakerEmpty => '仲未有任何聲線。新增聲線嚟儲存說話者樣本。';

  @override
  String get speakerAddVoice => '新增聲線';

  @override
  String get speakerAddVoiceTitle => '新增聲線';

  @override
  String get speakerRenameTitle => '重新命名聲線';

  @override
  String get speakerNameLabel => '聲線名稱';

  @override
  String get speakerNameRequired => '請輸入聲線名稱。';

  @override
  String get speakerRename => '重新命名';

  @override
  String get speakerStorageServer => '伺服器';

  @override
  String get speakerStorageLocal => '本機';

  @override
  String get speakerStorageBoth => '伺服器同本機';

  @override
  String speakerSampleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 個樣本',
      one: '1 個樣本',
      zero: '冇樣本',
    );
    return '$_temp0';
  }

  @override
  String get speakerMinSamplesNote => '要三個或更多樣本先可以辨識。';

  @override
  String get speakerAddSample => '新增樣本';

  @override
  String speakerSampleTitle(String name) {
    return '錄製樣本 — $name';
  }

  @override
  String speakerSampleHint(String minSeconds, String maxSeconds) {
    return '請清楚講嘢至少 $minSeconds 秒（最多 $maxSeconds 秒）。';
  }

  @override
  String get speakerSampleStop => '停止';

  @override
  String get speakerSampleRetry => '再錄過';

  @override
  String speakerSampleElapsed(String elapsed, String max) {
    return '$elapsed / $max 秒';
  }

  @override
  String speakerSampleTooShort(String seconds) {
    return '樣本太短。請至少錄 $seconds 秒。';
  }

  @override
  String get speakerSampleAnalysisFailed => '分析唔到呢個樣本。';

  @override
  String speakerSampleUploadFailed(String message) {
    return '儲存樣本到伺服器失敗：$message';
  }

  @override
  String get speakerTestButton => '測試識別';

  @override
  String get speakerTestTitle => '測試聲線識別';

  @override
  String get speakerTestHint => '撳「錄音」，講啲嘢，然後撳「停止」。';

  @override
  String get speakerTestRecord => '錄音';

  @override
  String speakerTestRecognized(String name) {
    return '識別到：$name';
  }

  @override
  String speakerTestConfidence(int percent) {
    return '信心：$percent%';
  }

  @override
  String speakerTestDuration(String seconds) {
    return '時長：$seconds 秒';
  }

  @override
  String get speakerTestUnknown => '認唔到聲線';

  @override
  String get speakerTestRetry => '再錄過';

  @override
  String get speakerTestTooShort => '錄音太短。';

  @override
  String get speakerTestNoVoices => '請先新增聲線';

  @override
  String get speakerEraseSamples => '清除所有樣本';

  @override
  String get speakerDelete => '刪除聲線';

  @override
  String get speakerSaveConfigToServer => '將設定儲存到伺服器';

  @override
  String get speakerSampleProcessing => '處理緊樣本…';

  @override
  String speakerServerDeleteFailed(String message) {
    return '刪除唔到伺服器副本：$message';
  }

  @override
  String get serverDeviceShareAction => '分享';

  @override
  String get serverDeviceShareTitle => '分享裝置';

  @override
  String get serverDeviceShareBody => '將呢個六位數代碼交俾另一個帳號。代碼 15 分鐘內有效。';

  @override
  String get serverDeviceMultiAccount => '多帳號';

  @override
  String get serverAuthorizeShareAction => '依分享代碼授權';

  @override
  String get serverRecognitionShareBody => '共享裝置需要先啟用語音辨識或者用喚醒詞辨識——呢個設定喺用戶端做。';

  @override
  String get serverRecognitionRecipientBody =>
      '想呢部裝置識別你，請啟用語音偵測並加入聲音，同／或者加入喚醒詞用嚟偵測。';

  @override
  String get serverRecognitionOk => '好';

  @override
  String get serverRecognitionEnableLink => '喺呢個帳號啟用語音辨識';

  @override
  String get serverRecognitionAddVoicesLink => '啟用語音偵測並加入聲音';

  @override
  String get serverRecognitionAddWakeWordsLink => '加入喚醒詞用嚟偵測';

  @override
  String serverRecognitionEnableFailed(String message) {
    return '無法啟用語音辨識：$message';
  }

  @override
  String get serverRecognitionEnableNotSaved => '設定未儲存到伺服器。';

  @override
  String get settingsSpeakerRecognitionTitle => '說話者識別';

  @override
  String get settingsSpeakerRecognitionLocal => '本機識別';

  @override
  String get settingsSpeakerRecognitionServer => '伺服器識別';

  @override
  String get settingsSpeakerRecognitionNoServerHint => '連接 AIUI 伺服器以更改呢個設定。';

  @override
  String get settingsSpeakerRecognitionHelpTitle => '關於說話者識別';

  @override
  String get settingsSpeakerRecognitionHelpBody =>
      '本機識別會喺呢部裝置識別說話者。伺服器識別會喺 AIUI 伺服器為共享裝置識別說話者。兩個開關互相獨立。';

  @override
  String settingsSpeakerRecognitionSaveFailed(String message) {
    return '無法儲存伺服器設定：$message';
  }

  @override
  String get xiaozhiDetectionTitle => 'xiaozhi 偵測';

  @override
  String get xiaozhiDetectByVoice => '透過語音';

  @override
  String get xiaozhiDetectByWakeWord => '透過喚醒詞';

  @override
  String get xiaozhiWakeWordLabel => '喚醒詞';

  @override
  String get xiaozhiWakeWordHint => '喚醒裝置嘅短語。';

  @override
  String get xiaozhiDetectionNoServer => '連接 AIUI 伺服器以更改呢啲設定。';

  @override
  String get xiaozhiDropUnrecognized => '無法辨識用戶端時關閉連線';
}
