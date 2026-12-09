// ignore_for_file: deprecated_member_use, depend_on_referenced_packages

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'aiui';

  @override
  String get actionOk => '确定';

  @override
  String get actionClose => '关闭';

  @override
  String get actionCancel => '取消';

  @override
  String get actionSave => '保存';

  @override
  String get actionAllow => '允许';

  @override
  String get actionReject => '拒绝';

  @override
  String get actionSend => '发送';

  @override
  String get menuSettings => '设置…';

  @override
  String get menuSave => '保存配置…';

  @override
  String get menuLoad => '加载配置…';

  @override
  String get menuMcp => 'MCP 服务器…';

  @override
  String get dialogConfigUnavailableTitle => '配置不可用';

  @override
  String get dialogConfigUnavailableSaveMessage => '已存储的配置不可用；保存已禁用。';

  @override
  String get dialogConfigUnavailableRepairMessage => '已存储的配置不可用；请在设置中修复。';

  @override
  String get dialogConfigNotExportedTitle => '配置未导出';

  @override
  String get dialogConfigExportFailed => '无法导出配置。';

  @override
  String get saveOutcomeSaved => '已通过平台对话框保存。';

  @override
  String get saveOutcomeCancelled => '保存对话框已取消；没有更改。';

  @override
  String get saveOutcomeFailed => '平台保存对话框失败。';

  @override
  String get saveOutcomeNotRequested => '未请求保存对话框。';

  @override
  String get storedOnlySaved => '仅保存了文件；文档未更改';

  @override
  String get storedUnchanged => '未更改';

  @override
  String get appliedUnchanged => '已应用的设置：未更改。保存不会应用或激活设置。';

  @override
  String documentRevision(String revision) {
    return '文档修订：$revision';
  }

  @override
  String get dialogConfigSavedTitle => '配置已保存';

  @override
  String get dialogConfigExportTitle => '配置导出';

  @override
  String get dialogImportRefusedTitle => '导入被拒绝';

  @override
  String get importTooLargeMessage => '所选文件超过配置的导入大小限制。没有更改。';

  @override
  String get candidateRefused => '候选配置被拒绝。';

  @override
  String get nothingChangedMessage => '没有更改：已存储的文档和活动设置未被修改。';

  @override
  String get importReviewTitle => '审查配置导入';

  @override
  String importFileLabel(String fileName) {
    return '文件：$fileName';
  }

  @override
  String get importWholeDocument => '整文档导入：将替换整个配置。';

  @override
  String get importMigrated => '源已迁移到当前版本。';

  @override
  String get importChangesHeader => '更改（仅路径；从不显示值）：';

  @override
  String importAddedPaths(String paths) {
    return '新增：$paths';
  }

  @override
  String importChangedPaths(String paths) {
    return '更改：$paths';
  }

  @override
  String importRemovedPaths(String paths) {
    return '移除：$paths';
  }

  @override
  String get importNoChanges => '没有有效的值更改。';

  @override
  String importPreservedInert(String paths) {
    return '保留的惰性扩展（保留，从不执行）：$paths';
  }

  @override
  String get importMcpUnapproved => '此导入引入的 MCP 服务器保持未批准，在你批准之前不会连接。';

  @override
  String get importApplyAdvisory =>
      '库报告的应用策略对整文档导入仅作参考：即使库报告配置已应用，仍可能需要重新加载或重启。';

  @override
  String get importReplaceConfiguration => '替换配置';

  @override
  String get importStoredTitle => '配置导入已存储';

  @override
  String get configNotStored => '配置未存储。';

  @override
  String get storedYes => '已存储：是。';

  @override
  String get applyHostFailed => '已应用：写入后宿主应用处理程序失败。';

  @override
  String applyLibraryReports(String state) {
    return '已应用：库报告“$state”；对整文档导入此报告仅作参考，仍可能需要重新加载或重启。';
  }

  @override
  String get applyUnknownState => '未知状态';

  @override
  String get storedEditorRereadFailed => '已存储，但编辑器无法重新读取文档。';

  @override
  String preservedInertShort(String paths) {
    return '保留的惰性扩展：$paths';
  }

  @override
  String get screenUnavailableTitle => '屏幕不可用';

  @override
  String screenNotRegistered(String route) {
    return '路由“$route”未注册屏幕。';
  }

  @override
  String screenBuilderNotWidget(String route) {
    return '路由“$route”的屏幕构建器未返回 Flutter 控件。';
  }

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsRepairApplied => '配置已修复并重新打开。请重启应用以将其应用到运行中的服务。';

  @override
  String get settingsStillInvalidTitle => '配置仍然无效';

  @override
  String get settingsValidityViolated => '违反的有效性规则：';

  @override
  String get settingsUnknownError => '未知错误';

  @override
  String get settingsRepairFromFile => '从文件修复…';

  @override
  String settingsStorage(String label) {
    return '存储：$label';
  }

  @override
  String settingsRevision(String revision) {
    return '修订 $revision';
  }

  @override
  String get settingsStoredUnavailable => '已存储的配置不可用';

  @override
  String get settingsAppearanceTitle => '外观和语言';

  @override
  String get settingsThemeMode => '主题模式';

  @override
  String get themeModeSystem => '跟随系统';

  @override
  String get themeModeLight => '浅色';

  @override
  String get themeModeDark => '深色';

  @override
  String get settingsThemePreset => '主题预设';

  @override
  String get settingsPresetDefault => '默认';

  @override
  String get themeSignal => '信号';

  @override
  String get themeAurora => '极光';

  @override
  String get themeEmber => '余烬';

  @override
  String get settingsDensity => '密度';

  @override
  String get densityComfortable => '舒适';

  @override
  String get densityStandard => '标准';

  @override
  String get densityCompact => '紧凑';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsWorkingAreaWidth => '工作区宽度占比（%）';

  @override
  String get settingsWorkingAreaThreshold => '工作区宽度像素阈值';

  @override
  String get settingsResetAppearance => '重置所有外观';

  @override
  String get settingsResetThemeGroup => '重置主题';

  @override
  String get settingsResetLayoutGroup => '重置布局';

  @override
  String get settingsResetLocalizationGroup => '重置语言';

  @override
  String get settingsResetConversationGroup => '重置对话';

  @override
  String get settingsCancelChanges => '取消未保存的外观更改';

  @override
  String get settingsCollapseAll => '全部折叠';

  @override
  String get settingsExpandAll => '全部展开';

  @override
  String get settingsVoiceModelTitle => '快速模型预设';

  @override
  String get settingsVoiceModelHint => '一键设置整个语音栈的模型、区域和音色。工作区保持不变。';

  @override
  String get settingsVoiceModelOmni => 'Qwen Omni-Realtime';

  @override
  String get settingsVoiceModelLive => 'Qwen Audio Live（预览）';

  @override
  String get settingsAdvancedMode => '高级设置';

  @override
  String get settingsSwitchSimple => '切换到简单模式';

  @override
  String get settingsAllSettings => '所有设置';

  @override
  String get settingsAllSettingsPanel => '所有设置';

  @override
  String get settingsReturnSimple => '返回简单模式';

  @override
  String get settingsAdvancedWarningTitle => '高级设置';

  @override
  String get settingsAdvancedWarningBody =>
      '此模式显示所有设置，包括危险的设置。更改这些设置可能会损坏应用或导致数据和访问权限丢失。';

  @override
  String get settingsAdvancedWarningConfirm => '确定，我了解风险';

  @override
  String get settingsAdvancedWarningCancel => '取消';

  @override
  String get settingsChangesApplied => '外观更改已应用。';

  @override
  String settingsChangeNotStored(String message) {
    return '更改未存储：$message';
  }

  @override
  String settingsUnsupportedLocale(String locale) {
    return '所选语言“$locale”不可用；已显示回退语言。';
  }

  @override
  String get settingsInvalidAppearance => '外观草稿无效；最后一个可用的外观保持活动。';

  @override
  String get mcpTitle => 'MCP 服务器';

  @override
  String get mcpConfigUnavailable => '配置不可用，因此无法编辑 MCP 服务器。';

  @override
  String get mcpNoServers =>
      '未配置 MCP 服务器。请在设置树的 tools.mcp.servers 下添加一个，然后在此批准。';

  @override
  String get mcpAllTools => '所有工具';

  @override
  String mcpAllowedList(String list) {
    return '已允许：$list';
  }

  @override
  String get mcpUseServer => '使用此服务器';

  @override
  String get mcpUseServerHint => '禁用的服务器不会连接，其工具也不会提供给模型。';

  @override
  String get mcpApproved => '已批准';

  @override
  String get mcpApprovedHint => '用户已批准此服务器。';

  @override
  String get mcpNotApprovedHint => '未批准。新的或导入的服务器在你批准之前保持不活动。';

  @override
  String get mcpEditAllowedTools => '编辑允许的工具…';

  @override
  String mcpAllowedToolsTitle(String serverId) {
    return '允许的工具 — $serverId';
  }

  @override
  String get mcpAllowedToolsHint => '以逗号或换行分隔的远程工具名称。空列表会加载服务器提供的所有工具。';

  @override
  String mcpChangeNotStored(String message) {
    return '更改未存储：$message';
  }

  @override
  String get chatDemoTitle => 'aiui 聊天演示';

  @override
  String get chatNoMessages => '还没有消息';

  @override
  String get chatAttach => '附加文件';

  @override
  String get chatTypeMessage => '输入消息';

  @override
  String get chatStopAnswer => '停止当前回答';

  @override
  String get chatStartVoice => '开始语音输入';

  @override
  String get chatStopVoice => '停止语音输入';

  @override
  String get chatListening => '正在聆听';

  @override
  String get chatRecording => '录音中';

  @override
  String get chatStartingMicrophone => '正在启动麦克风…';

  @override
  String get chatMicrophoneOff => '麦克风已关闭';

  @override
  String get chatMicrophoneUnavailable => '麦克风不可用';

  @override
  String get chatSend => '发送';

  @override
  String get chatConfirmationRequired => '需要确认';

  @override
  String chatAttachment(String name) {
    return '附件：$name';
  }

  @override
  String chatStagedAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已准备 $count 个附件',
      zero: '没有已准备的附件',
    );
    return '$_temp0';
  }

  @override
  String get chatStreaming => '流式传输…';

  @override
  String get chatCancelled => '已取消';

  @override
  String chatTranscript(String text) {
    return '转录：$text';
  }

  @override
  String chatTranscriptPartial(String text) {
    return '转录（部分）：$text';
  }

  @override
  String chatToolStatus(String tool, String state) {
    return '$tool：$state';
  }

  @override
  String chatTask(String tool, String state) {
    return '任务 $tool：$state';
  }

  @override
  String chatTaskNoTool(String state) {
    return '任务：$state';
  }

  @override
  String chatConfirmation(String tool) {
    return '确认：$tool';
  }

  @override
  String get chatAnswered => '已回答';

  @override
  String get chatSessionError => '会话错误';

  @override
  String chatErrorCode(String code) {
    return '错误代码：$code';
  }

  @override
  String get stateRunning => '运行中';

  @override
  String get stateComplete => '完成';

  @override
  String get stateError => '错误';

  @override
  String get statePending => '等待中';

  @override
  String get stateStarted => '已开始';

  @override
  String get stateProgress => '进行中';

  @override
  String get stateCompleted => '已完成';

  @override
  String get stateFailed => '失败';

  @override
  String get stateCancelled => '已取消';

  @override
  String demoAnswer(String text) {
    return '演示回答：$text';
  }

  @override
  String get demoAnswerEmpty => '演示回答';

  @override
  String demoAttachmentReceived(int bytes) {
    final intl.NumberFormat bytesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String bytesString = bytesNumberFormat.format(bytes);

    return '已接收 $bytesString 字节';
  }

  @override
  String get demoConfirmationAnswered => '确认已回答';

  @override
  String get demoSearchedWeb => '已搜索网络';

  @override
  String get demoPreparedUser => '请记住我的名字。';

  @override
  String get demoPreparedAssistant => '当然——我会记住的。';

  @override
  String get demoPreparedTranscript => '记住我的名字。';

  @override
  String get demoAttachmentText => '准备的演示附件（尚无平台文件对话框）。';

  @override
  String get a11yUserMessage => '你的消息';

  @override
  String get a11yAssistantMessage => '助手消息';

  @override
  String get a11yToolStatus => '工具状态';

  @override
  String get a11yErrorMessage => '错误消息';

  @override
  String get uiContentUnavailable => '此屏幕不可用。';

  @override
  String get uiContentNotWidget => '屏幕构建器返回了不受支持的内容类型。';

  @override
  String get uiContentBuilderFailed => '无法构建屏幕。';

  @override
  String get chatSecondaryPanelTitle => '对话详情';

  @override
  String chatMessageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 条消息',
      zero: '没有消息',
    );
    return '$_temp0';
  }

  @override
  String chatPendingConfirmations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个待确认项',
      zero: '没有待确认项',
    );
    return '$_temp0';
  }

  @override
  String get exportLabelConfiguration => '配置';

  @override
  String get exportLabelSecretStripped => '已移除密钥的配置副本';

  @override
  String storedConfigurationLine(String state) {
    return '已存储的配置：$state。';
  }

  @override
  String settingsContrastWarning(String roles) {
    return '调色板角色的文本对比度偏低：$roles。';
  }

  @override
  String get voiceModelDisconnected => '模型未连接';

  @override
  String get voiceModelConnecting => '正在连接模型…';

  @override
  String get voiceModelConnected => '模型已连接';

  @override
  String get voiceModelError => '模型连接失败';

  @override
  String get chatHangUp => '结束语音会话';

  @override
  String get chatReconnect => '重新连接模型';

  @override
  String chatHeard(String text) {
    return '听到：$text';
  }

  @override
  String get a11yAudioSpectrum => '实时音频频谱';

  @override
  String get a11yAudioWaveform => '实时麦克风波形';

  @override
  String a11yVoiceConnection(String status) {
    return '模型连接：$status';
  }

  @override
  String get voiceModelEvents => '模型事件';

  @override
  String get voiceModelEventsEmpty => '等待模型事件…';

  @override
  String get voiceModelEventsCopyAll => '全部复制';

  @override
  String get voiceModelEventsFilterHint => '过滤：词、+词、-词、\"两个 词\"';

  @override
  String get voiceModelEventsFilterTooltip =>
      '空格分隔的标记。词或 +词 显示包含它的条目；-词 隐藏这些条目。引号保留空格；不区分大小写。';

  @override
  String get voiceModelEventsWordWrap => '自动换行';

  @override
  String get voiceModelEventsWordWrapTooltip => '在行内换行长日志行';

  @override
  String get voiceModelEventsTruncate => '截断长消息';

  @override
  String get voiceModelEventsTruncateTooltip => '缩短日志中的长内容。音频始终省略。';

  @override
  String get voiceModelEventsResizeTooltip => '拖动以调整日志高度';

  @override
  String get voiceModelUsageTooltip => '本会话累计的模型用量';

  @override
  String voiceModelUsage(String value) {
    return '模型用量：$value';
  }

  @override
  String get panelRecording => '錄音';

  @override
  String get panelTurnTokens => '本輪權杖';

  @override
  String get panelTotalTokens => '權杖總計';

  @override
  String get panelServer => 'aiui.services';

  @override
  String get panelServerSetup => '伺服器設定';

  @override
  String get panelRecoveryKey => '復原金鑰';

  @override
  String get panelChat => '對話';

  @override
  String get panelDebug => '除錯';

  @override
  String get panelHiddenHeader => '已隱藏的面板';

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
  String get tokensNoUsage => '尚未回報權杖用量';

  @override
  String get tokensTurnHint => '本輪使用的權杖';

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
  String get serverBalanceHint => '餘額與支出由 aiui.services 伺服器提供。';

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
  String get serverNoApiKeyHint => '請設定 AIUI_SERVER_API_TOKEN（或除錯密鑰）以載入伺服器帳戶。';

  @override
  String get serverRegisterPrompt => '未在伺服器上註冊。';

  @override
  String get serverRegisterAction => '註冊';

  @override
  String get serverAccountError => '帳戶錯誤。請在設定中重試。';

  @override
  String get serverNotConfigured => '未連線至 aiui.services';

  @override
  String get serverNotConfiguredHint => '當應用程式連線至 aiui.services 伺服器時會顯示帳戶資料。';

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
  String get serverSettingsNoToken => '沒有權杖';

  @override
  String get serverSettingsRefreshToken => '重新整理權杖';

  @override
  String get serverSettingsGetToken => '取得權杖';

  @override
  String get serverOpenSettings => '開啟伺服器設定';

  @override
  String get serverLoading => '正在載入伺服器資料…';

  @override
  String get serverErrorNetwork => '伺服器無法連線';

  @override
  String get serverErrorUnauthorized => 'API 金鑰無效或已過期';

  @override
  String get serverErrorServer => '伺服器錯誤';

  @override
  String get serverErrorProtocol => '伺服器回應異常';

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
  String get serverLedgerUnavailable => '支出歷史不可用';

  @override
  String get accountStartTitle => '帳號設定';

  @override
  String get accountStartNewDeviceMessage => '這是新裝置，或你的資料已被移除。';

  @override
  String get accountStartNewUser => '新使用者';

  @override
  String get accountStartEnterKey => '輸入復原金鑰';

  @override
  String get accountStartRecoverFromServer =>
      '我忘記了復原金鑰，且沒有已註冊的裝置——從伺服器復原帳號，並刪除所有舊裝置上的資料。';

  @override
  String get accountStartRecoverFromServerUnavailable => '尚未提供。';

  @override
  String get accountStartLoadConfig => '從檔案載入設定…';

  @override
  String get accountCopy => '複製';

  @override
  String get accountCopied => '已複製到剪貼簿。';

  @override
  String get accountCopyUnavailable => '此處無法複製 — 請選取文字並手動複製。';

  @override
  String get accountDone => '完成';

  @override
  String get accountWorking => '處理中…';

  @override
  String get accountKeySaved => '復原金鑰已儲存在此裝置。';

  @override
  String get accountKeySaveFailed => '無法儲存復原金鑰。';

  @override
  String get accountRetry => '重試';

  @override
  String get accountNoKeyPanel => '建立復原金鑰以儲存設定、在伺服器上註冊並轉移你的資料。';

  @override
  String get accountCreateKeyNow => '建立金鑰';

  @override
  String get accountNewUserTitle => '新的復原金鑰';

  @override
  String get accountNewUserIntro => '已為此裝置建立新的復原金鑰。這是還原帳號與資料的唯一方法。';

  @override
  String get accountNewUserWarning =>
      '請抄下這 12 個單詞並妥善保管。任何取得這些單詞的人都能存取你的帳號。之後可在設定中查看。';

  @override
  String get accountNewUserViewNow => '立即查看';

  @override
  String get accountNewUserHide => '隱藏';

  @override
  String get accountNewUserNotSavedWarning => '復原金鑰尚未儲存。若未抄下就關閉此視窗，金鑰將會遺失。';

  @override
  String get accountNewUserRegisterPrompt => '你現在可以在伺服器上註冊帳號，也可以稍後再註冊。註冊是選擇性的。';

  @override
  String get accountNewUserRegisterButton => '輸入 e-mail 以註冊…';

  @override
  String get accountNewUserSkip => '不註冊，繼續';

  @override
  String get accountNoServerTitle => '未連線至伺服器';

  @override
  String get accountNoServerMessage =>
      '您已在此裝置建立新的復原金鑰與本機設定，但未連線至任何伺服器。沒有 aiui 相容的伺服器，應用程式無法運作。您之後可以在設定中連線至伺服器。';

  @override
  String get accountNoServerExternal => '或者，您可以設定自己的外部 AI 模型與 MCP 伺服器。';

  @override
  String get accountConfigureServerNow => '立即設定伺服器';

  @override
  String get accountOkClose => '確定，關閉此視窗';

  @override
  String get accountRecoveryEntryTitle => '輸入復原金鑰';

  @override
  String get accountRecoveryEntryHint => '請依序輸入 12 個單詞。';

  @override
  String get accountRecoveryEntryInvalidWord => '未知單詞';

  @override
  String get accountRecoveryEntryChecksumInvalid => '這些單詞無法組成有效的復原金鑰。請檢查順序與拼寫。';

  @override
  String get accountRecoveryEntryIncomplete => '請輸入全部 12 個單詞。';

  @override
  String get accountRecoveryEntryHasAccount => '我在伺服器上已有帳號';

  @override
  String get accountRecoveryEntryContinue => '繼續';

  @override
  String get accountRecoveryEntryChecking => '正在向伺服器確認帳號…';

  @override
  String get accountRecoveryEntryUnknownKey => '伺服器不認識此復原金鑰。你可以將它註冊為新使用者。';

  @override
  String accountRecoveryEntryWordHint(int number) {
    return '第 $number 個單詞';
  }

  @override
  String get accountRegisterTitle => '在伺服器上註冊';

  @override
  String get accountRegisterExplanation => '輸入 e-mail 以在伺服器上註冊此復原金鑰。也可以稍後再做。';

  @override
  String get accountRegisterEmailLabel => 'E-mail';

  @override
  String get accountRegisterEmailRequired => '請輸入 e-mail 地址。';

  @override
  String get accountRegisterEmailInvalid => '請輸入有效的 e-mail 地址。';

  @override
  String get accountRegisterSubmit => '註冊';

  @override
  String get accountAuthActive => '已登入伺服器。';

  @override
  String get accountAuthEmailSent => '請檢查你的 e-mail 以確認註冊。';

  @override
  String get accountEmailSentTitle => '請檢查你的 e-mail';

  @override
  String accountEmailSentBody(String email) {
    return '我們已向 $email 發送確認郵件。請檢查收件匣，並依照郵件中的指示完成註冊。';
  }

  @override
  String get accountAuthRegistrationRequired => '註冊此金鑰需要 e-mail 地址。';

  @override
  String get accountAuthConfirmRegistration => '此復原金鑰已在等待確認。請檢查你的 e-mail。';

  @override
  String accountAuthConfirmRegistrationWait(int seconds) {
    return '此復原金鑰已在等待確認。請於 $seconds 秒後重試。';
  }

  @override
  String get accountAuthWaitToChangeEmail => '此金鑰最近曾被要求改用其他 e-mail 地址。請稍後重試。';

  @override
  String accountAuthWaitToChangeEmailWait(int seconds) {
    return '此金鑰最近曾被要求改用其他 e-mail 地址。請於 $seconds 秒後重試。';
  }

  @override
  String get accountAuthInvalidSignature => '伺服器拒絕了復原金鑰簽章。';

  @override
  String accountAuthRateLimited(int seconds) {
    return '請求過多。請於 $seconds 秒後重試。';
  }

  @override
  String get accountAuthRateLimitedNoWait => '請求過多。請稍後重試。';

  @override
  String get accountAuthEmailKnown => '此 e-mail 已存在。若它屬於你，請改為輸入此裝置的復原金鑰。';

  @override
  String get accountAuthNonceInvalid => '驗證挑戰已過期。請重試。';

  @override
  String get accountAuthUnauthorized => '伺服器拒絕了請求。請重試。';

  @override
  String accountAuthNetwork(String address) {
    return '無法連線至伺服器 $address。請檢查連線後重試。';
  }

  @override
  String get accountAuthProtocol => '伺服器傳回非預期的回應。';

  @override
  String accountAuthHttpError(int status) {
    return '伺服器回報錯誤（HTTP $status）。';
  }

  @override
  String get accountAuthUnsupportedAlgorithm => '伺服器不支援此裝置可用的任何簽章演算法。';

  @override
  String get accountAuthNoKey => '此裝置未設定復原金鑰。';

  @override
  String get accountAuthLimit => '已達到伺服器限制。請稍後重試。';

  @override
  String accountAuthGeneric(String code) {
    return '請求失敗（$code）。';
  }

  @override
  String get accountAuthSuspended => '此帳號已暫停。';

  @override
  String get accountAuthDeleted => '此帳號已刪除。';

  @override
  String get accountStateUnconfigured => '沒有復原金鑰';

  @override
  String get accountStateUnregistered => '未在伺服器註冊';

  @override
  String get accountStatePending => '等待 e-mail 確認';

  @override
  String get accountStateActive => '已註冊';

  @override
  String get accountStateSuspended => '已暫停';

  @override
  String get accountStateDeleted => '已刪除';

  @override
  String get accountStateError => '錯誤';

  @override
  String get accountSettingsTitle => '帳號';

  @override
  String accountSettingsStateLabel(String state) {
    return '帳號狀態：$state';
  }

  @override
  String get accountSettingsRegister => '在伺服器上註冊';

  @override
  String get accountSettingsShowKey => '顯示復原金鑰';

  @override
  String get accountSettingsEnterKey => '輸入復原金鑰';

  @override
  String get accountSettingsSignIn => '登入伺服器';

  @override
  String get accountReRegisterLink => '使用其他 e-mail 重新註冊';

  @override
  String get accountReRegisterTitle => '使用其他 e-mail 重新註冊';

  @override
  String get accountReRegisterContinue => '我明白，繼續';

  @override
  String get accountReRegisterWarningPrefix =>
      '你已經在伺服器上註冊。再次註冊會將你的帳號轉移到新帳號，但需要舊帳號確認轉移。如果你已無法使用舊的 e-mail，就無法轉移。這種情況下，你可以';

  @override
  String get accountReRegisterWarningNewKey => '建立新的復原金鑰';

  @override
  String get accountReRegisterWarningSuffix => '，並使用新帳號註冊。';

  @override
  String get accountSettingsShowKeyTitle => '你的復原金鑰';

  @override
  String get accountSettingsShowKeyWarning => '這些單詞是還原帳號的唯一方法。請勿向任何人展示。';

  @override
  String get accountSettingsShowKeyMissing => '此裝置未儲存復原金鑰。';

  @override
  String get accountSettingsShowKeyFailed => '無法讀取已儲存的復原金鑰。';

  @override
  String get settingsDangerZone => '危險區域';

  @override
  String get settingsDeleteAll => '刪除此裝置上的所有設定';

  @override
  String get deleteAllTitle => '刪除所有資料？';

  @override
  String get deleteAllWarning => '此裝置上的所有資料都會被刪除（設定、金鑰以及其他所有內容）。';

  @override
  String get deleteAllNote => '你可以先儲存設定檔。如果你使用伺服器，設定會儲存在那裡，並在輸入復原金鑰時還原。';

  @override
  String get deleteAllViewKey => '檢視金鑰';

  @override
  String get deleteAllConfirm => '是，刪除全部';

  @override
  String deleteAllFailed(String message) {
    return '部分資料無法刪除：$message';
  }

  @override
  String get actionHelp => '說明';

  @override
  String get helpRegisterTitle => '關於伺服器註冊';

  @override
  String get helpRegisterBody =>
      '在 aiui 相容伺服器上註冊，會把你的復原金鑰連結到以 e-mail 識別的帳號。帳號會保存餘額，讓你將設定儲存到伺服器，並可在其他裝置輸入同一復原金鑰來還原。註冊是選用的——不註冊時應用程式仍可在本機使用。';

  @override
  String get helpRecoveryKeyTitle => '關於復原金鑰';

  @override
  String get helpRecoveryKeyBody =>
      '復原金鑰是由 12 個詞組成的短語，用來在不同裝置上識別你的帳號。請寫下來並妥善保管——這是還原帳號與資料的唯一方法，任何持有它的人都能存取你的帳號。';

  @override
  String get helpNewUserTitle => '關於復原金鑰';

  @override
  String get helpNoServerTitle => '關於伺服器';

  @override
  String get helpNoServerBody =>
      '應用程式可以連線到 aiui 相容伺服器來儲存設定、註冊帳號並在裝置間同步。沒有伺服器時，應用程式仍可在本機運作。';

  @override
  String get accountRegisterWarningPrefix =>
      '若你已有帳號，請勿再次註冊——這會解除所有其他裝置的連結，並遺失其資料。請改為';

  @override
  String get accountRegisterWarningSuffix => '。';

  @override
  String get accountAuthEmailKnownPrefix => '此 e-mail 已存在。若它屬於你，請改為';

  @override
  String get accountAuthEmailKnownSuffix => '。';

  @override
  String get accountEnterRecoveryKeyLink => '在此裝置輸入復原金鑰';
}

/// The translations for Chinese, using the Han script (`zh_Hans`).
class AppLocalizationsZhHans extends AppLocalizationsZh {
  AppLocalizationsZhHans() : super('zh_Hans');

  @override
  String get appTitle => 'aiui';

  @override
  String get actionOk => '确定';

  @override
  String get actionClose => '关闭';

  @override
  String get actionCancel => '取消';

  @override
  String get actionSave => '保存';

  @override
  String get actionAllow => '允许';

  @override
  String get actionReject => '拒绝';

  @override
  String get actionSend => '发送';

  @override
  String get menuSettings => '设置…';

  @override
  String get menuSave => '保存配置…';

  @override
  String get menuLoad => '加载配置…';

  @override
  String get menuMcp => 'MCP 服务器…';

  @override
  String get dialogConfigUnavailableTitle => '配置不可用';

  @override
  String get dialogConfigUnavailableSaveMessage => '已存储的配置不可用；保存已禁用。';

  @override
  String get dialogConfigUnavailableRepairMessage => '已存储的配置不可用；请在设置中修复。';

  @override
  String get dialogConfigNotExportedTitle => '配置未导出';

  @override
  String get dialogConfigExportFailed => '无法导出配置。';

  @override
  String get saveOutcomeSaved => '已通过平台对话框保存。';

  @override
  String get saveOutcomeCancelled => '保存对话框已取消；没有更改。';

  @override
  String get saveOutcomeFailed => '平台保存对话框失败。';

  @override
  String get saveOutcomeNotRequested => '未请求保存对话框。';

  @override
  String get storedOnlySaved => '仅保存了文件；文档未更改';

  @override
  String get storedUnchanged => '未更改';

  @override
  String get appliedUnchanged => '已应用的设置：未更改。保存不会应用或激活设置。';

  @override
  String documentRevision(String revision) {
    return '文档修订：$revision';
  }

  @override
  String get dialogConfigSavedTitle => '配置已保存';

  @override
  String get dialogConfigExportTitle => '配置导出';

  @override
  String get dialogImportRefusedTitle => '导入被拒绝';

  @override
  String get importTooLargeMessage => '所选文件超过配置的导入大小限制。没有更改。';

  @override
  String get candidateRefused => '候选配置被拒绝。';

  @override
  String get nothingChangedMessage => '没有更改：已存储的文档和活动设置未被修改。';

  @override
  String get importReviewTitle => '审查配置导入';

  @override
  String importFileLabel(String fileName) {
    return '文件：$fileName';
  }

  @override
  String get importWholeDocument => '整文档导入：将替换整个配置。';

  @override
  String get importMigrated => '源已迁移到当前版本。';

  @override
  String get importChangesHeader => '更改（仅路径；从不显示值）：';

  @override
  String importAddedPaths(String paths) {
    return '新增：$paths';
  }

  @override
  String importChangedPaths(String paths) {
    return '更改：$paths';
  }

  @override
  String importRemovedPaths(String paths) {
    return '移除：$paths';
  }

  @override
  String get importNoChanges => '没有有效的值更改。';

  @override
  String importPreservedInert(String paths) {
    return '保留的惰性扩展（保留，从不执行）：$paths';
  }

  @override
  String get importMcpUnapproved => '此导入引入的 MCP 服务器保持未批准，在你批准之前不会连接。';

  @override
  String get importApplyAdvisory =>
      '库报告的应用策略对整文档导入仅作参考：即使库报告配置已应用，仍可能需要重新加载或重启。';

  @override
  String get importReplaceConfiguration => '替换配置';

  @override
  String get importStoredTitle => '配置导入已存储';

  @override
  String get configNotStored => '配置未存储。';

  @override
  String get storedYes => '已存储：是。';

  @override
  String get applyHostFailed => '已应用：写入后宿主应用处理程序失败。';

  @override
  String applyLibraryReports(String state) {
    return '已应用：库报告“$state”；对整文档导入此报告仅作参考，仍可能需要重新加载或重启。';
  }

  @override
  String get applyUnknownState => '未知状态';

  @override
  String get storedEditorRereadFailed => '已存储，但编辑器无法重新读取文档。';

  @override
  String preservedInertShort(String paths) {
    return '保留的惰性扩展：$paths';
  }

  @override
  String get screenUnavailableTitle => '屏幕不可用';

  @override
  String screenNotRegistered(String route) {
    return '路由“$route”未注册屏幕。';
  }

  @override
  String screenBuilderNotWidget(String route) {
    return '路由“$route”的屏幕构建器未返回 Flutter 控件。';
  }

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsRepairApplied => '配置已修复并重新打开。请重启应用以将其应用到运行中的服务。';

  @override
  String get settingsStillInvalidTitle => '配置仍然无效';

  @override
  String get settingsValidityViolated => '违反的有效性规则：';

  @override
  String get settingsUnknownError => '未知错误';

  @override
  String get settingsRepairFromFile => '从文件修复…';

  @override
  String settingsStorage(String label) {
    return '存储：$label';
  }

  @override
  String settingsRevision(String revision) {
    return '修订 $revision';
  }

  @override
  String get settingsStoredUnavailable => '已存储的配置不可用';

  @override
  String get settingsAppearanceTitle => '外观和语言';

  @override
  String get settingsThemeMode => '主题模式';

  @override
  String get themeModeSystem => '跟随系统';

  @override
  String get themeModeLight => '浅色';

  @override
  String get themeModeDark => '深色';

  @override
  String get settingsThemePreset => '主题预设';

  @override
  String get settingsPresetDefault => '默认';

  @override
  String get themeSignal => '信号';

  @override
  String get themeAurora => '极光';

  @override
  String get themeEmber => '余烬';

  @override
  String get settingsDensity => '密度';

  @override
  String get densityComfortable => '舒适';

  @override
  String get densityStandard => '标准';

  @override
  String get densityCompact => '紧凑';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsWorkingAreaWidth => '工作区宽度占比（%）';

  @override
  String get settingsWorkingAreaThreshold => '工作区宽度像素阈值';

  @override
  String get settingsResetAppearance => '重置所有外观';

  @override
  String get settingsResetThemeGroup => '重置主题';

  @override
  String get settingsResetLayoutGroup => '重置布局';

  @override
  String get settingsResetLocalizationGroup => '重置语言';

  @override
  String get settingsResetConversationGroup => '重置对话';

  @override
  String get settingsCancelChanges => '取消未保存的外观更改';

  @override
  String get settingsCollapseAll => '全部折叠';

  @override
  String get settingsExpandAll => '全部展开';

  @override
  String get settingsVoiceModelTitle => '快速模型预设';

  @override
  String get settingsVoiceModelHint => '一键设置整个语音栈的模型、区域和音色。工作区保持不变。';

  @override
  String get settingsVoiceModelOmni => 'Qwen Omni-Realtime';

  @override
  String get settingsVoiceModelLive => 'Qwen Audio Live（预览）';

  @override
  String get settingsAdvancedMode => '高级设置';

  @override
  String get settingsSwitchSimple => '切换到简单模式';

  @override
  String get settingsAllSettings => '所有设置';

  @override
  String get settingsAllSettingsPanel => '所有设置';

  @override
  String get settingsReturnSimple => '返回简单模式';

  @override
  String get settingsAdvancedWarningTitle => '高级设置';

  @override
  String get settingsAdvancedWarningBody =>
      '此模式显示所有设置，包括危险的设置。更改这些设置可能会损坏应用或导致数据和访问权限丢失。';

  @override
  String get settingsAdvancedWarningConfirm => '确定，我了解风险';

  @override
  String get settingsAdvancedWarningCancel => '取消';

  @override
  String get settingsChangesApplied => '外观更改已应用。';

  @override
  String settingsChangeNotStored(String message) {
    return '更改未存储：$message';
  }

  @override
  String settingsUnsupportedLocale(String locale) {
    return '所选语言“$locale”不可用；已显示回退语言。';
  }

  @override
  String get settingsInvalidAppearance => '外观草稿无效；最后一个可用的外观保持活动。';

  @override
  String get mcpTitle => 'MCP 服务器';

  @override
  String get mcpConfigUnavailable => '配置不可用，因此无法编辑 MCP 服务器。';

  @override
  String get mcpNoServers =>
      '未配置 MCP 服务器。请在设置树的 tools.mcp.servers 下添加一个，然后在此批准。';

  @override
  String get mcpAllTools => '所有工具';

  @override
  String mcpAllowedList(String list) {
    return '已允许：$list';
  }

  @override
  String get mcpUseServer => '使用此服务器';

  @override
  String get mcpUseServerHint => '禁用的服务器不会连接，其工具也不会提供给模型。';

  @override
  String get mcpApproved => '已批准';

  @override
  String get mcpApprovedHint => '用户已批准此服务器。';

  @override
  String get mcpNotApprovedHint => '未批准。新的或导入的服务器在你批准之前保持不活动。';

  @override
  String get mcpEditAllowedTools => '编辑允许的工具…';

  @override
  String mcpAllowedToolsTitle(String serverId) {
    return '允许的工具 — $serverId';
  }

  @override
  String get mcpAllowedToolsHint => '以逗号或换行分隔的远程工具名称。空列表会加载服务器提供的所有工具。';

  @override
  String mcpChangeNotStored(String message) {
    return '更改未存储：$message';
  }

  @override
  String get chatDemoTitle => 'aiui 聊天演示';

  @override
  String get chatNoMessages => '还没有消息';

  @override
  String get chatAttach => '附加文件';

  @override
  String get chatTypeMessage => '输入消息';

  @override
  String get chatStopAnswer => '停止当前回答';

  @override
  String get chatStartVoice => '开始语音输入';

  @override
  String get chatStopVoice => '停止语音输入';

  @override
  String get chatListening => '正在聆听';

  @override
  String get chatRecording => '录音中';

  @override
  String get chatStartingMicrophone => '正在启动麦克风…';

  @override
  String get chatMicrophoneOff => '麦克风已关闭';

  @override
  String get chatMicrophoneUnavailable => '麦克风不可用';

  @override
  String get chatSend => '发送';

  @override
  String get chatConfirmationRequired => '需要确认';

  @override
  String chatAttachment(String name) {
    return '附件：$name';
  }

  @override
  String chatStagedAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已准备 $count 个附件',
      zero: '没有已准备的附件',
    );
    return '$_temp0';
  }

  @override
  String get chatStreaming => '流式传输…';

  @override
  String get chatCancelled => '已取消';

  @override
  String chatTranscript(String text) {
    return '转录：$text';
  }

  @override
  String chatTranscriptPartial(String text) {
    return '转录（部分）：$text';
  }

  @override
  String chatToolStatus(String tool, String state) {
    return '$tool：$state';
  }

  @override
  String chatTask(String tool, String state) {
    return '任务 $tool：$state';
  }

  @override
  String chatTaskNoTool(String state) {
    return '任务：$state';
  }

  @override
  String chatConfirmation(String tool) {
    return '确认：$tool';
  }

  @override
  String get chatAnswered => '已回答';

  @override
  String get chatSessionError => '会话错误';

  @override
  String chatErrorCode(String code) {
    return '错误代码：$code';
  }

  @override
  String get stateRunning => '运行中';

  @override
  String get stateComplete => '完成';

  @override
  String get stateError => '错误';

  @override
  String get statePending => '等待中';

  @override
  String get stateStarted => '已开始';

  @override
  String get stateProgress => '进行中';

  @override
  String get stateCompleted => '已完成';

  @override
  String get stateFailed => '失败';

  @override
  String get stateCancelled => '已取消';

  @override
  String demoAnswer(String text) {
    return '演示回答：$text';
  }

  @override
  String get demoAnswerEmpty => '演示回答';

  @override
  String demoAttachmentReceived(int bytes) {
    final intl.NumberFormat bytesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String bytesString = bytesNumberFormat.format(bytes);

    return '已接收 $bytesString 字节';
  }

  @override
  String get demoConfirmationAnswered => '确认已回答';

  @override
  String get demoSearchedWeb => '已搜索网络';

  @override
  String get demoPreparedUser => '请记住我的名字。';

  @override
  String get demoPreparedAssistant => '当然——我会记住的。';

  @override
  String get demoPreparedTranscript => '记住我的名字。';

  @override
  String get demoAttachmentText => '准备的演示附件（尚无平台文件对话框）。';

  @override
  String get a11yUserMessage => '你的消息';

  @override
  String get a11yAssistantMessage => '助手消息';

  @override
  String get a11yToolStatus => '工具状态';

  @override
  String get a11yErrorMessage => '错误消息';

  @override
  String get uiContentUnavailable => '此屏幕不可用。';

  @override
  String get uiContentNotWidget => '屏幕构建器返回了不受支持的内容类型。';

  @override
  String get uiContentBuilderFailed => '无法构建屏幕。';

  @override
  String get chatSecondaryPanelTitle => '对话详情';

  @override
  String chatMessageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 条消息',
      zero: '没有消息',
    );
    return '$_temp0';
  }

  @override
  String chatPendingConfirmations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个待确认项',
      zero: '没有待确认项',
    );
    return '$_temp0';
  }

  @override
  String get exportLabelConfiguration => '配置';

  @override
  String get exportLabelSecretStripped => '已移除密钥的配置副本';

  @override
  String storedConfigurationLine(String state) {
    return '已存储的配置：$state。';
  }

  @override
  String settingsContrastWarning(String roles) {
    return '调色板角色的文本对比度偏低：$roles。';
  }

  @override
  String get voiceModelDisconnected => '模型未连接';

  @override
  String get voiceModelConnecting => '正在连接模型…';

  @override
  String get voiceModelConnected => '模型已连接';

  @override
  String get voiceModelError => '模型连接失败';

  @override
  String get chatHangUp => '结束语音会话';

  @override
  String get chatReconnect => '重新连接模型';

  @override
  String chatHeard(String text) {
    return '听到：$text';
  }

  @override
  String get a11yAudioSpectrum => '实时音频频谱';

  @override
  String get a11yAudioWaveform => '实时麦克风波形';

  @override
  String a11yVoiceConnection(String status) {
    return '模型连接：$status';
  }

  @override
  String get voiceModelEvents => '模型事件';

  @override
  String get voiceModelEventsEmpty => '等待模型事件…';

  @override
  String get voiceModelEventsCopyAll => '全部复制';

  @override
  String get voiceModelEventsFilterHint => '过滤：词、+词、-词、\"两个 词\"';

  @override
  String get voiceModelEventsFilterTooltip =>
      '空格分隔的标记。词或 +词 显示包含它的条目；-词 隐藏这些条目。引号保留空格；不区分大小写。';

  @override
  String get voiceModelEventsWordWrap => '自动换行';

  @override
  String get voiceModelEventsWordWrapTooltip => '在行内换行长日志行';

  @override
  String get voiceModelEventsTruncate => '截断长消息';

  @override
  String get voiceModelEventsTruncateTooltip => '缩短日志中的长内容。音频始终省略。';

  @override
  String get voiceModelEventsResizeTooltip => '拖动以调整日志高度';

  @override
  String get voiceModelUsageTooltip => '本会话累计的模型用量';

  @override
  String voiceModelUsage(String value) {
    return '模型用量：$value';
  }

  @override
  String get panelRecording => '录音';

  @override
  String get panelTurnTokens => '本轮令牌';

  @override
  String get panelTotalTokens => '令牌总计';

  @override
  String get panelServer => 'aiui.services';

  @override
  String get panelServerSetup => '服务器设置';

  @override
  String get panelRecoveryKey => '恢复密钥';

  @override
  String get panelChat => '对话';

  @override
  String get panelDebug => '调试';

  @override
  String get panelHiddenHeader => '隐藏的面板';

  @override
  String panelHide(String title) {
    return '隐藏$title';
  }

  @override
  String panelShow(String title) {
    return '显示$title';
  }

  @override
  String panelDrag(String title) {
    return '拖动以重新排序$title';
  }

  @override
  String panelResize(String title) {
    return '拖动以调整$title高度';
  }

  @override
  String tokensInputCount(String count) {
    return '输入：$count';
  }

  @override
  String tokensOutputCount(String count) {
    return '输出：$count';
  }

  @override
  String tokensInputTextCount(String count) {
    return '输入文本：$count';
  }

  @override
  String tokensOutputTextCount(String count) {
    return '输出文本：$count';
  }

  @override
  String tokensInputAudioCount(String count) {
    return '输入音频：$count';
  }

  @override
  String tokensOutputAudioCount(String count) {
    return '输出音频：$count';
  }

  @override
  String get tokensNoUsage => '尚未报告令牌用量';

  @override
  String get tokensTurnHint => '本轮使用的令牌';

  @override
  String serverBalance(String value) {
    return '余额：$value';
  }

  @override
  String serverSpend(String value) {
    return '支出：$value';
  }

  @override
  String get serverBalanceUnavailable => '余额不可用';

  @override
  String get serverBalanceHint => '余额和支出由 aiui.services 服务器提供。';

  @override
  String serverIdentity(String name) {
    return '服务器：$name';
  }

  @override
  String serverIdentityVersion(String name, String version) {
    return '服务器：$name · $version';
  }

  @override
  String serverAccountStatus(String status) {
    return '状态：$status';
  }

  @override
  String get serverNoApiKey => '未配置 API 密钥';

  @override
  String get serverNoApiKeyHint => '请设置 AIUI_SERVER_API_TOKEN（或调试密钥）以加载服务器账户。';

  @override
  String get serverRegisterPrompt => '未在服务器上注册。';

  @override
  String get serverRegisterAction => '注册';

  @override
  String get serverAccountError => '账户错误。请在设置中重试。';

  @override
  String get serverNotConfigured => '未连接到 aiui.services';

  @override
  String get serverNotConfiguredHint => '当应用连接到 aiui.services 服务器时会显示账户数据。';

  @override
  String get serverSetupMessage => '服务器未配置。';

  @override
  String get serverSetupAction => '设置';

  @override
  String get serverSettingsTitle => '服务器设置';

  @override
  String get serverSettingsAddress => '服务器地址';

  @override
  String get serverSettingsToken => '令牌';

  @override
  String get serverSettingsNoToken => '无令牌';

  @override
  String get serverSettingsRefreshToken => '刷新令牌';

  @override
  String get serverSettingsGetToken => '获取令牌';

  @override
  String get serverOpenSettings => '打开服务器设置';

  @override
  String get serverLoading => '正在加载服务器数据…';

  @override
  String get serverErrorNetwork => '服务器无法访问';

  @override
  String get serverErrorUnauthorized => 'API 密钥无效或已过期';

  @override
  String get serverErrorServer => '服务器错误';

  @override
  String get serverErrorProtocol => '服务器响应异常';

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
    return '历史记录：$count';
  }

  @override
  String serverLedgerLatest(String kind, String amount) {
    return '最近 $kind：$amount';
  }

  @override
  String get serverLedgerUnavailable => '支出历史不可用';

  @override
  String get accountStartTitle => '账户设置';

  @override
  String get accountStartNewDeviceMessage => '这是新设备，或者你的数据已被移除。';

  @override
  String get accountStartNewUser => '新用户';

  @override
  String get accountStartEnterKey => '输入恢复密钥';

  @override
  String get accountStartRecoverFromServer =>
      '我忘记了恢复密钥，并且没有已注册的设备——从服务器恢复账户，并删除所有旧设备上的数据。';

  @override
  String get accountStartRecoverFromServerUnavailable => '暂不可用。';

  @override
  String get accountStartLoadConfig => '从文件加载配置…';

  @override
  String get accountCopy => '复制';

  @override
  String get accountCopied => '已复制到剪贴板。';

  @override
  String get accountCopyUnavailable => '此处无法复制 — 请选择文字并手动复制。';

  @override
  String get accountDone => '完成';

  @override
  String get accountWorking => '处理中…';

  @override
  String get accountKeySaved => '恢复密钥已保存在此设备上。';

  @override
  String get accountKeySaveFailed => '无法保存恢复密钥。';

  @override
  String get accountRetry => '重试';

  @override
  String get accountNoKeyPanel => '创建恢复密钥以保存设置、在服务器上注册并迁移你的数据。';

  @override
  String get accountCreateKeyNow => '创建密钥';

  @override
  String get accountNewUserTitle => '新的恢复密钥';

  @override
  String get accountNewUserIntro => '已为此设备创建新的恢复密钥。这是恢复账户和数据的唯一方法。';

  @override
  String get accountNewUserWarning =>
      '请抄下这 12 个单词并妥善保管。任何拿到这些单词的人都能访问你的账户。之后可在设置中查看。';

  @override
  String get accountNewUserViewNow => '立即查看';

  @override
  String get accountNewUserHide => '隐藏';

  @override
  String get accountNewUserNotSavedWarning => '恢复密钥尚未保存。若未抄下就关闭此窗口，密钥将会丢失。';

  @override
  String get accountNewUserRegisterPrompt => '你现在可以在服务器上注册账户，也可以稍后再注册。注册是可选的。';

  @override
  String get accountNewUserRegisterButton => '输入 e-mail 以注册…';

  @override
  String get accountNewUserSkip => '不注册，继续';

  @override
  String get accountNoServerTitle => '未连接到服务器';

  @override
  String get accountNoServerMessage =>
      '您已在此设备上创建新的恢复密钥和本地配置，但未连接到任何服务器。没有兼容 aiui 的服务器，应用将无法工作。您可以稍后在设置中连接服务器。';

  @override
  String get accountNoServerExternal => '或者，您可以配置自己的外部 AI 模型和 MCP 服务器。';

  @override
  String get accountConfigureServerNow => '立即配置服务器';

  @override
  String get accountOkClose => '确定，关闭此窗口';

  @override
  String get accountRecoveryEntryTitle => '输入恢复密钥';

  @override
  String get accountRecoveryEntryHint => '请按顺序输入 12 个单词。';

  @override
  String get accountRecoveryEntryInvalidWord => '未知单词';

  @override
  String get accountRecoveryEntryChecksumInvalid => '这些单词不能组成有效的恢复密钥。请检查顺序和拼写。';

  @override
  String get accountRecoveryEntryIncomplete => '请输入全部 12 个单词。';

  @override
  String get accountRecoveryEntryHasAccount => '我在服务器上已有账户';

  @override
  String get accountRecoveryEntryContinue => '继续';

  @override
  String get accountRecoveryEntryChecking => '正在向服务器确认账户…';

  @override
  String get accountRecoveryEntryUnknownKey => '服务器不认识此恢复密钥。你可以将它注册为新用户。';

  @override
  String accountRecoveryEntryWordHint(int number) {
    return '第 $number 个单词';
  }

  @override
  String get accountRegisterTitle => '在服务器上注册';

  @override
  String get accountRegisterExplanation => '输入 e-mail 以在服务器上注册此恢复密钥。也可以稍后再做。';

  @override
  String get accountRegisterEmailLabel => 'E-mail';

  @override
  String get accountRegisterEmailRequired => '请输入 e-mail 地址。';

  @override
  String get accountRegisterEmailInvalid => '请输入有效的 e-mail 地址。';

  @override
  String get accountRegisterSubmit => '注册';

  @override
  String get accountAuthActive => '已登录服务器。';

  @override
  String get accountAuthEmailSent => '请检查你的 e-mail 以确认注册。';

  @override
  String get accountEmailSentTitle => '请检查你的 e-mail';

  @override
  String accountEmailSentBody(String email) {
    return '我们已向 $email 发送确认邮件。请检查收件箱，并按照邮件中的说明完成注册。';
  }

  @override
  String get accountAuthRegistrationRequired => '注册此密钥需要 e-mail 地址。';

  @override
  String get accountAuthConfirmRegistration => '此恢复密钥已在等待确认。请检查你的 e-mail。';

  @override
  String accountAuthConfirmRegistrationWait(int seconds) {
    return '此恢复密钥已在等待确认。请在 $seconds 秒后重试。';
  }

  @override
  String get accountAuthWaitToChangeEmail => '此密钥最近曾被要求改用其他 e-mail 地址。请稍后重试。';

  @override
  String accountAuthWaitToChangeEmailWait(int seconds) {
    return '此密钥最近曾被要求改用其他 e-mail 地址。请在 $seconds 秒后重试。';
  }

  @override
  String get accountAuthInvalidSignature => '服务器拒绝了恢复密钥签名。';

  @override
  String accountAuthRateLimited(int seconds) {
    return '请求过多。请在 $seconds 秒后重试。';
  }

  @override
  String get accountAuthRateLimitedNoWait => '请求过多。请稍后重试。';

  @override
  String get accountAuthEmailKnown => '此 e-mail 已存在。如果它属于你，请改为输入此设备的恢复密钥。';

  @override
  String get accountAuthNonceInvalid => '验证挑战已过期。请重试。';

  @override
  String get accountAuthUnauthorized => '服务器拒绝了请求。请重试。';

  @override
  String accountAuthNetwork(String address) {
    return '无法连接到服务器 $address。请检查连接后重试。';
  }

  @override
  String get accountAuthProtocol => '服务器返回了意外的响应。';

  @override
  String accountAuthHttpError(int status) {
    return '服务器报告了错误（HTTP $status）。';
  }

  @override
  String get accountAuthUnsupportedAlgorithm => '服务器不支持此设备可用的任何签名算法。';

  @override
  String get accountAuthNoKey => '此设备未配置恢复密钥。';

  @override
  String get accountAuthLimit => '已达到服务器限制。请稍后重试。';

  @override
  String accountAuthGeneric(String code) {
    return '请求失败（$code）。';
  }

  @override
  String get accountAuthSuspended => '此账户已暂停。';

  @override
  String get accountAuthDeleted => '此账户已删除。';

  @override
  String get accountStateUnconfigured => '没有恢复密钥';

  @override
  String get accountStateUnregistered => '未在服务器注册';

  @override
  String get accountStatePending => '等待 e-mail 确认';

  @override
  String get accountStateActive => '已注册';

  @override
  String get accountStateSuspended => '已暂停';

  @override
  String get accountStateDeleted => '已删除';

  @override
  String get accountStateError => '错误';

  @override
  String get accountSettingsTitle => '账户';

  @override
  String accountSettingsStateLabel(String state) {
    return '账户状态：$state';
  }

  @override
  String get accountSettingsRegister => '在服务器上注册';

  @override
  String get accountSettingsShowKey => '显示恢复密钥';

  @override
  String get accountSettingsEnterKey => '输入恢复密钥';

  @override
  String get accountSettingsSignIn => '登录服务器';

  @override
  String get accountReRegisterLink => '使用其他 e-mail 重新注册';

  @override
  String get accountReRegisterTitle => '使用其他 e-mail 重新注册';

  @override
  String get accountReRegisterContinue => '我明白，继续';

  @override
  String get accountReRegisterWarningPrefix =>
      '你已经在服务器上注册。再次注册会将你的账户转移到新账户，但需要旧账户确认转移。如果你已无法访问旧的 e-mail，就无法转移。在这种情况下，你可以';

  @override
  String get accountReRegisterWarningNewKey => '创建新的恢复密钥';

  @override
  String get accountReRegisterWarningSuffix => '，并使用新账户注册。';

  @override
  String get accountSettingsShowKeyTitle => '你的恢复密钥';

  @override
  String get accountSettingsShowKeyWarning => '这些单词是恢复账户的唯一方法。请勿向任何人展示。';

  @override
  String get accountSettingsShowKeyMissing => '此设备未保存恢复密钥。';

  @override
  String get accountSettingsShowKeyFailed => '无法读取已保存的恢复密钥。';

  @override
  String get settingsDangerZone => '危险区域';

  @override
  String get settingsDeleteAll => '删除此设备上的所有设置';

  @override
  String get deleteAllTitle => '删除所有数据？';

  @override
  String get deleteAllWarning => '此设备上的所有数据都将被删除（设置、密钥以及其他所有内容）。';

  @override
  String get deleteAllNote => '你可以先保存配置文件。如果你使用服务器，配置将保存在那里，并在输入恢复密钥时恢复。';

  @override
  String get deleteAllViewKey => '查看密钥';

  @override
  String get deleteAllConfirm => '是，全部删除';

  @override
  String deleteAllFailed(String message) {
    return '部分数据无法删除：$message';
  }

  @override
  String get actionHelp => '帮助';

  @override
  String get helpRegisterTitle => '关于服务器注册';

  @override
  String get helpRegisterBody =>
      '在 aiui 兼容服务器上注册，会把你的恢复密钥关联到以 e-mail 标识的账户。账户保存余额，让你把设置保存到服务器，并可在其他设备输入同一恢复密钥来恢复。注册是可选的——不注册时应用仍可在本地使用。';

  @override
  String get helpRecoveryKeyTitle => '关于恢复密钥';

  @override
  String get helpRecoveryKeyBody =>
      '恢复密钥是由 12 个词组成的短语，用于在不同设备上标识你的账户。请抄写下来并妥善保管——这是恢复账户和数据的唯一方法，任何拥有它的人都能访问你的账户。';

  @override
  String get helpNewUserTitle => '关于恢复密钥';

  @override
  String get helpNoServerTitle => '关于服务器';

  @override
  String get helpNoServerBody =>
      '应用可以连接 aiui 兼容服务器来保存设置、注册账户并在设备间同步。没有服务器时，应用仍可在本地运行。';

  @override
  String get accountRegisterWarningPrefix =>
      '如果你已有账户，请勿再次注册——这会解除所有其他设备的关联，并丢失其数据。请改为';

  @override
  String get accountRegisterWarningSuffix => '。';

  @override
  String get accountAuthEmailKnownPrefix => '此 e-mail 已存在。如果它属于你，请改为';

  @override
  String get accountAuthEmailKnownSuffix => '。';

  @override
  String get accountEnterRecoveryKeyLink => '在此设备输入恢复密钥';
}
