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
  String get menuMcp => 'MCP 伺服器…';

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
  String get settingsVoiceModelTitle => '快速模型預設';

  @override
  String get settingsVoiceModelHint => '一撳就設定成個語音堆疊嘅模型、區域同聲線。工作區維持不變。';

  @override
  String get settingsVoiceModelOmni => 'Qwen Omni-Realtime';

  @override
  String get settingsVoiceModelLive => 'Qwen Audio Live（預覽）';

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
  String get demoStoreMemory => '儲存記憶記錄';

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
  String get chatReconnect => '重新連接模型';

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
  String get panelChat => '對話';

  @override
  String get panelDebug => '偵錯';

  @override
  String get panelHiddenHeader => '已隱藏嘅面板';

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
}
