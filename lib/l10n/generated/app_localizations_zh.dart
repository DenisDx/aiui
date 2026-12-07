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
  String get demoStoreMemory => '存储记忆记录';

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
  String get demoStoreMemory => '存储记忆记录';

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
}
