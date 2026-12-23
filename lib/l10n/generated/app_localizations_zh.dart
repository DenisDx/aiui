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
  String get menuCodices => '代碼集…';

  @override
  String get menuMcp => 'MCP 服务器…';

  @override
  String get menuServer => '伺服器操作…';

  @override
  String get codexTitle => '代碼集編輯器';

  @override
  String get codexLocal => '本地';

  @override
  String get codexServer => '伺服器';

  @override
  String get codexDefault => '預設代碼集';

  @override
  String get codexServerDefault => '伺服器預設代碼集';

  @override
  String get codexAdd => '新增代碼集';

  @override
  String get codexEdit => '編輯代碼集';

  @override
  String get codexDelete => '刪除';

  @override
  String get codexDeleteTitle => '刪除代碼集？';

  @override
  String codexDeleteBody(String id) {
    return '刪除代碼集「$id」？';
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
  String get codexFromFile => '從檔案載入內容…';

  @override
  String get codexSave => '儲存';

  @override
  String get codexDuplicateId => '此 ID 已被使用。';

  @override
  String get codexIdRequired => '請輸入 ID。';

  @override
  String get codexServerUnavailable => '連接到伺服器以編輯伺服器代碼集。';

  @override
  String get codexServerSyncFailed => '無法載入伺服器代碼集。';

  @override
  String get codexSaved => '代碼集已儲存。';

  @override
  String get codexEmpty => '尚未有代碼集。';

  @override
  String get codexHelpTitle => '關於代碼集';

  @override
  String get codexHelpBody =>
      '代碼集是模型的角色與初始指示。ID 與描述供你辨識；內容會傳送給模型，可使用 markdown。模型可在對話中切換代碼集。';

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
  String get settingsAdvancedWarningTitle => '所有设置';

  @override
  String get settingsAdvancedWarningBody =>
      '此模式显示所有设置，包括危险的设置。更改这些设置可能会损坏应用或导致数据和访问权限丢失。';

  @override
  String get settingsAdvancedWarningConfirm => '确定，我了解风险';

  @override
  String get settingsAdvancedWarningCancel => '取消';

  @override
  String get settingsSetModeTitle => '设置模式';

  @override
  String get settingsModeIntro => '选择在哪里处理声音和文本。预设会更改图和/或 MCP 设置；当前模式会高亮显示。';

  @override
  String get settingsModeOfflineWarning =>
      '离线工作是专业模式：必须添加自己的 AI 服务商和模型，否则应用无法处理声音和文本。';

  @override
  String get settingsModeOffline => '离线工作，使用自己的 AI 模型';

  @override
  String get settingsModeLocalServer => '本地处理，模型在服务器上';

  @override
  String get settingsModeServerFull => '全部在服务器上处理';

  @override
  String settingsModeConfirmTitle(String mode) {
    return '应用“$mode”模式？';
  }

  @override
  String get settingsModeConfirmBodyOffline =>
      '圖會保持原樣。AIUI MCP 會被停用，伺服器模型節點（若有）會被關閉，因此手動對圖的修改會保留。';

  @override
  String get settingsModeConfirmBodyLocalServer =>
      '圖會替換為基本本機圖（一個伺服器模型節點和一個工具呼叫器）。AIUI MCP 會被啟用，其他 MCP 伺服器維持不變；手動對圖的修改可能會遺失。';

  @override
  String get settingsModeConfirmBodyServerFull =>
      '整個圖會替換為伺服器節點、音訊裝置和聊天。AIUI MCP 及所有已設定的 MCP 伺服器都會被停用，因此手動對圖的修改可能會遺失。';

  @override
  String get settingsModeHelpOffline =>
      '应用完全在本设备上使用你自己的 AI 服务商和模型运行。图保持不变；服务器模型节点被关闭，AIUI MCP 被禁用。请添加服务商和模型，然后自行调整图。这是高级专业模式。';

  @override
  String get settingsModeHelpLocalServer =>
      '图在本设备上运行，但语音模型运行在 AIUI 服务器上。会写入一个包含服务器模型节点和工具调用器的基本图，启用 AIUI MCP，其他 MCP 服务器保持不变。';

  @override
  String get settingsModeHelpServerFull =>
      '所有声音和文本处理都在 AIUI 服务器上运行；应用作为终端使用。图会缩减为服务器节点、声音设备和聊天，AIUI MCP 被禁用，所有已配置的 MCP 服务器都被关闭。';

  @override
  String get settingsModeApply => '应用';

  @override
  String get settingsModeCancel => '取消';

  @override
  String get settingsModeResultOffline => '已应用离线模式。请添加自己的 AI 服务商和模型，然后调整图。';

  @override
  String get settingsModeResultLocalServer => '已应用本地处理。图在本设备上运行，模型在服务器上。';

  @override
  String get settingsModeResultServerFull =>
      '已应用服务器模式。所有声音和文本处理现在都在服务器上运行；应用作为终端使用。';

  @override
  String get settingsProvidersTitle => 'AI 提供商与 AI 模型';

  @override
  String get settingsProvidersHelp =>
      '提供商是应用连接以获取语音和文本模型的 AI 服务。可从模板添加提供商，然后编辑地址、保存 API 密钥的密钥条目名称和模型。其他设置是合并到提供商条目的 JSON 对象。';

  @override
  String get settingsProvidersAdd => '添加提供商';

  @override
  String get settingsProvidersAddTitle => '添加提供商';

  @override
  String get settingsProvidersTemplate => '模板';

  @override
  String get settingsProvidersTemplateQwen => 'Qwen 语音';

  @override
  String get settingsProvidersTemplateQwenInternational => 'Qwen 语音（国际）';

  @override
  String get settingsProvidersTemplateOther => '其他';

  @override
  String get settingsProvidersId => 'ID';

  @override
  String get settingsProvidersIdRequired => '请输入提供商 ID。';

  @override
  String get settingsProvidersIdFixed => '提供商 ID 是配置中的键，无法更改。';

  @override
  String get settingsProvidersUrl => 'URL';

  @override
  String get settingsProvidersApiKey => 'API 密钥';

  @override
  String get settingsProvidersApiKeyHint => '保存密钥的机密条目名称；密钥值绝不会写入配置。';

  @override
  String get settingsProvidersModel => '实时模型';

  @override
  String get settingsModelVoice => '音色';

  @override
  String get settingsProvidersRegion => '区域';

  @override
  String get settingsProvidersWorkspaceId => 'Workspace ID';

  @override
  String get settingsProvidersOtherSettings => '其他设置（JSON）';

  @override
  String get settingsProvidersOtherHint => '合并到此提供商的 JSON 对象。无效的 JSON 不会被应用。';

  @override
  String settingsProvidersOtherInvalid(String message) {
    return '无效的 JSON：$message';
  }

  @override
  String get settingsProvidersOtherNotObject => '值必须是 JSON 对象。';

  @override
  String get settingsProvidersSave => '保存';

  @override
  String get settingsProvidersSaved => '提供商设置已应用。';

  @override
  String get settingsProvidersEmpty => '尚未配置提供商。请添加一个。';

  @override
  String get settingsProvidersEnabled => '启用';

  @override
  String get settingsMcpTitle => 'MCP 服务器';

  @override
  String get settingsMcpHelp =>
      'MCP 服务器通过 MCP 协议为应用提供额外工具。你可以使用 AIUI 服务器的工具，也可以单独管理各个服务器。服务器管理将在后续版本中提供。';

  @override
  String get settingsMcpUseAiui => '使用 AIUI 服务器的 MCP';

  @override
  String get settingsMcpNoServerHint => '连接到 AIUI 服务器后即可使用其 MCP 工具。';

  @override
  String get settingsMcpEmpty => '尚未配置任何 MCP 服务器。';

  @override
  String get settingsMcpAddServer => '添加 MCP 服务器';

  @override
  String get settingsMcpComingSoon => '单独管理 MCP 服务器将在后续版本中提供。';

  @override
  String get settingsMcpSaved => 'MCP 设置已应用。';

  @override
  String get settingsServerConfigTitle => '伺服器設定';

  @override
  String get settingsServerConfigHelpTitle => '關於伺服器設定';

  @override
  String get settingsServerConfigHelpBody =>
      '此區段顯示儲存在帳戶伺服器上的設定：伺服器圖形及相關設定。目前為預留位置；編輯功能將於後續版本提供。設定會在啟動及首次連線時自動同步。';

  @override
  String get settingsServerConfigPlaceholder => '編輯伺服器設定將於後續版本提供。';

  @override
  String get settingsServerConfigNotConnected => '連線到伺服器即可進行設定。';

  @override
  String get settingsServerConfigEdit => '編輯伺服器設定';

  @override
  String get serverConfigMcpSection => '外部 MCP 伺服器';

  @override
  String get serverConfigMcpSectionHelp =>
      '這些是儲存在 AIUI 伺服器上、屬於你帳戶的 MCP 伺服器。在此新增或移除，然後上傳設定以套用變更。';

  @override
  String get serverConfigMcpAddress => '位址';

  @override
  String get serverConfigMcpAddressHint => 'https://host[:port][/path]';

  @override
  String get serverConfigMcpAddressInvalid => '請輸入有效的 http(s) URL';

  @override
  String get serverConfigMcpToken => '權杖';

  @override
  String get serverConfigMcpTokenHint => '保留「...」不變即保留已儲存的密鑰';

  @override
  String get serverConfigMcpTimeout => '逾時（秒）';

  @override
  String get serverConfigMcpTimeoutHint => '秒，選填';

  @override
  String get serverConfigMcpTimeoutInvalid => '請輸入整數秒數（1–3600）';

  @override
  String get serverConfigMcpRemove => '移除';

  @override
  String get serverConfigMcpAdd => '新增伺服器';

  @override
  String get serverConfigMcpEmpty => '沒有外部 MCP 伺服器。';

  @override
  String get serverConfigUpload => '更新伺服器設定';

  @override
  String get serverConfigReset => '將伺服器設定重設為預設';

  @override
  String get serverConfigUploaded => '伺服器設定已儲存。';

  @override
  String get settingsStoreOnServer => '將設定儲存到伺服器';

  @override
  String get settingsStoreOnServerHint => '所有設定都會儲存到伺服器，日後可以載入。';

  @override
  String get settingsRestoreFromServer => '從伺服器還原設定';

  @override
  String get settingsRestoreConfirmTitle => '要從伺服器還原設定嗎？';

  @override
  String get settingsRestoreConfirmBody => '此裝置目前的設定將被伺服器上儲存的副本取代。';

  @override
  String get settingsRestoreConfirmApply => '還原';

  @override
  String get settingsStoredOnServer => '設定已儲存到伺服器。';

  @override
  String get settingsStoreFailed => '無法將設定儲存到伺服器。';

  @override
  String get settingsRestoredFromServer => '設定已從伺服器還原。';

  @override
  String get settingsRestoreFailed => '無法從伺服器還原設定。';

  @override
  String get settingsRestoreNoFile => '伺服器上沒有已儲存的設定。';

  @override
  String get settingsLoadFromServerTitle => '要從伺服器載入設定嗎？';

  @override
  String get settingsLoadFromServerBody => '找到此帳戶儲存在伺服器上的設定。要以它們取代目前的設定嗎？';

  @override
  String get settingsLoadFromServerApply => '載入設定';

  @override
  String get settingsLoadFromServerNewerTimestampTitle => '要從伺服器載入較新的設定嗎？';

  @override
  String get settingsLoadFromServerNewerTimestampBody =>
      '伺服器上的副本時間較新，但版本與此裝置相同。要以它取代目前的設定嗎？';

  @override
  String get configSyncConflictTitle => '設定已在另一部裝置上變更';

  @override
  String get configSyncConflictBody => '另一部裝置變更了此設定（例如你在另一部裝置上編輯了設定）。';

  @override
  String get configSyncConflictTakeServer => '從伺服器取得';

  @override
  String get configSyncConflictReplaceServer => '取代伺服器上的副本';

  @override
  String get settingsStoreOverwriteTitle => '要覆蓋伺服器上較新的設定嗎？';

  @override
  String get settingsStoreOverwriteBody =>
      '另一部裝置已在伺服器上儲存了相同或較新版本的設定。仍要覆蓋伺服器上的副本嗎？';

  @override
  String get settingsStoreOverwriteProceed => '覆蓋';

  @override
  String get settingsRestoreStatusNewer => '伺服器上的副本比此裝置的設定較新。';

  @override
  String get settingsRestoreStatusSameRevisionNewer => '伺服器上的副本時間較新，但版本與此裝置相同。';

  @override
  String get settingsRestoreStatusNotNewer => '伺服器上的副本不比此裝置的設定較新。';

  @override
  String get serverConfigResetDone => '伺服器設定已重設為預設。';

  @override
  String get serverConfigResetConfirmTitle => '重設伺服器設定？';

  @override
  String get serverConfigResetConfirmBody => '這會刪除儲存在伺服器上的設定並還原預設值。';

  @override
  String get serverConfigResetConfirmCancel => '取消';

  @override
  String get serverConfigResetConfirmApply => '重設';

  @override
  String get serverConfigUploadFailed => '無法儲存伺服器設定。';

  @override
  String get serverConfigModelSettings => '模型設定';

  @override
  String get serverConfigModelSettingsHelp => '設定伺服器模型的音色。留空則使用伺服器預設值。';

  @override
  String get serverConfigTemplatesSection => '圖形模板';

  @override
  String get serverConfigTemplatesSectionHelp =>
      '由營運者定義的預設，可一個動作切換伺服器端圖形（模型、代碼集、工具）。選取後會覆寫伺服器上的這些區段；其他設定維持不變。';

  @override
  String get serverConfigTemplateLabel => '模板';

  @override
  String get serverConfigTemplateEmpty => '此伺服器沒有可用的圖形模板。';

  @override
  String get serverConfigTemplateLoadFailed => '無法載入圖形模板。';

  @override
  String get serverConfigTemplateSelect => '選取此模板';

  @override
  String get serverConfigTemplateConfirmTitle => '要套用此圖形模板嗎？';

  @override
  String get serverConfigTemplateConfirmBody =>
      '這會以模板內容覆寫部分伺服器設定（例如圖、代碼集、工具或 MCP 伺服器）。其他設定維持不變。';

  @override
  String get serverConfigTemplateConfirmCancel => '取消';

  @override
  String get serverConfigTemplateConfirmApply => '套用';

  @override
  String get serverConfigTemplateDone => '已套用圖形模板。';

  @override
  String get serverConfigConflictTitle => '兩邊的設定都已變更';

  @override
  String get serverConfigConflictBody => '此裝置與伺服器上的設定都已變更。要保留哪一份？';

  @override
  String get serverConfigConflictUseDevice => '使用此裝置的設定';

  @override
  String get serverConfigConflictUseServer => '使用伺服器的設定';

  @override
  String get serverConfigConflictHelpTitle => '關於此衝突';

  @override
  String serverConfigConflictHelpBody(
    String deviceRevision,
    String serverRevision,
  ) {
    return '裝置上次同步的修訂為 $deviceRevision；伺服器目前的修訂為 $serverRevision。「使用此裝置的設定」會上傳此裝置的設定並取代伺服器的設定。「使用伺服器的設定」會以伺服器設定取代此裝置的設定，並捨棄本機變更。';
  }

  @override
  String get serverConfigConflictNoRevision => '尚未同步';

  @override
  String get settingsHelpSetMode => '關於設定模式';

  @override
  String get settingsHelpProviders => '關於 AI 供應商與 AI 模型';

  @override
  String get settingsHelpMcp => '關於 MCP 伺服器';

  @override
  String get settingsHelpAccount => '關於帳號區段';

  @override
  String get settingsHelpAccountBody =>
      '此區段管理復原金鑰與伺服器帳號：註冊、登入、取得伺服器權杖，以及顯示儲存在此裝置上的金鑰。帳號只靠復原金鑰運作；沒有伺服器時，應用程式仍可本機使用。';

  @override
  String get settingsHelpAppearance => '關於外觀和語言';

  @override
  String get settingsHelpAppearanceBody =>
      '選擇主題預設、淺色或深色模式、密度與語言，並設定工作區寬度與臨界值。變更會立即套用並即時顯示；無效的值會保留最後可用的設定。';

  @override
  String get settingsHelpServer => '關於伺服器設定';

  @override
  String get settingsHelpServerBody =>
      '伺服器位址是您的 aiui 相容伺服器執行的地方；留空時會使用頁面來源。註冊會把復原金鑰連結到該伺服器上的帳號，取得權杖或重新整理權杖會取得伺服器面板所用的帳號權杖。權杖不會被儲存。';

  @override
  String get settingsHelpDanger => '關於危險區域';

  @override
  String get settingsHelpDangerBody =>
      '此動作會刪除此裝置上儲存的所有內容：設定、復原金鑰、伺服器工作階段與所有本機資料。無法復原。若之後可能需要，請先儲存設定或抄下復原金鑰。';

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
  String get chatChangeCodex => '更换代码集';

  @override
  String get chatCodexSwitched => '已切换代码集。';

  @override
  String get chatCodexSwitchFailed => '无法切换代码集。';

  @override
  String get chatCodexServerOnly => '仅在连接服务器时可以更换代码集。';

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
  String get chatNote => '备注';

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
  String get chatReconnect => '连接';

  @override
  String get headerLowBalance => '餘額不足';

  @override
  String get headerBalanceEmpty => '餘額為空';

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
  String get panelMcp => 'MCP 伺服器';

  @override
  String get panelServerSetup => '伺服器設定';

  @override
  String get mcpStatusNotConnected => '連接到伺服器以查看 MCP 狀態。';

  @override
  String get mcpStatusEmpty => '沒有 MCP 伺服器。';

  @override
  String get mcpStatusError => '無法載入 MCP 狀態。';

  @override
  String get mcpStatusRetry => '重試';

  @override
  String get mcpStatusDetails => '詳細資料';

  @override
  String get mcpStatusDetailsTitle => 'MCP 伺服器錯誤';

  @override
  String get mcpStatusLoading => '載入中…';

  @override
  String get mcpOriginLocal => '本地';

  @override
  String get mcpOriginServer => '伺服器';

  @override
  String get panelRecoveryKey => '復原金鑰';

  @override
  String get panelChat => '對話';

  @override
  String get panelDebug => '除錯';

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
  String get serverDevicesTitle => '已連接的 xiaozhi 裝置';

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
  String get serverAuthorizeCodeAction => '依代碼授權';

  @override
  String get serverAuthorizeMacAction => '依 MAC 授權';

  @override
  String get serverAuthorizeInvalidCode => '請輸入六位數字代碼。';

  @override
  String get serverAuthorizeInvalidMac => '請輸入形如 xx:xx:xx:xx:xx:xx 的 MAC 位址。';

  @override
  String get serverAuthorizeInvalidInput => '代碼或 MAC 無效';

  @override
  String get serverAuthorizeNotFound => '未收到此裝置的請求';

  @override
  String get serverAuthorizeSuccess => '裝置已授權。';

  @override
  String get serverAuthorizeTokenExpired => '登入已過期，請重新登入。';

  @override
  String get serverDevicesEmpty => '沒有已連接的裝置。';

  @override
  String get serverDevicesNever => '從未';

  @override
  String serverDevicesLastSeen(String time) {
    return '最後上線：$time';
  }

  @override
  String get serverDevicesRefresh => '重新整理';

  @override
  String get serverDevicesConnectLog => '檢視連線日誌';

  @override
  String get serverConnectLogTitle => '連線日誌';

  @override
  String get serverConnectLogEmpty => '尚未有連線嘗試。';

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
  String get serverConnectLogDropped => '已拒絕';

  @override
  String get serverConnectLogCheckedAccounts => '檢查的帳號';

  @override
  String get serverDeviceTokens => '已使用權杖';

  @override
  String get serverDevicesNoServerTitle => '未連接伺服器';

  @override
  String get serverDevicesNoServerHint => '連接伺服器並登入後即可管理 xiaozhi 裝置。';

  @override
  String get serverDeviceRemoveAction => '移除';

  @override
  String get serverDeviceRemoveTitle => '移除裝置？';

  @override
  String serverDeviceRemoveConfirm(String mac) {
    return '移除 xiaozhi 裝置 $mac？其存取權杖將會失效。';
  }

  @override
  String get serverDeviceSharedBadge => '與你共享';

  @override
  String get serverDeviceSharedHint => '不是你的裝置 — 由其他帳號共享。';

  @override
  String get serverDeviceDetachAction => '解除分享';

  @override
  String get serverDeviceDetachTitle => '解除分享裝置？';

  @override
  String get serverDeviceDetachConfirm => '這會將裝置從您的帳號中移除。';

  @override
  String get serverMusicTitle => '已上傳的錄音';

  @override
  String get serverMusicUpload => '上傳錄音';

  @override
  String get serverMusicSelectFiles => '選擇檔案';

  @override
  String get serverMusicSelectFolder => '選擇資料夾';

  @override
  String serverMusicUploaded(int count) {
    return '已上傳 $count 段錄音';
  }

  @override
  String serverMusicUploadProgress(int done, int total) {
    return '正在上傳 $done / $total';
  }

  @override
  String get serverMusicEmpty => '尚未上傳任何錄音。';

  @override
  String get serverMusicDeleteTitle => '刪除錄音？';

  @override
  String get serverMusicDeleteAction => '刪除';

  @override
  String get accountStartTitle => '帳號設定';

  @override
  String get accountStartNewDeviceMessage =>
      'aiui 可以使用外部服務：AI 模型與 MCP 伺服器。這需要電子復原金鑰與伺服器帳號。另有離線模式，所有處理都在此裝置本機進行，供進階使用者使用。';

  @override
  String get accountStartNewUser => '新使用者';

  @override
  String get accountStartEnterKey => '現有用戶：輸入金鑰';

  @override
  String get accountStartLoadConfig => '從檔案載入設定…';

  @override
  String get accountStartLoadConfigPrefix => '如果您已有儲存的設定檔，';

  @override
  String get accountStartLoadConfigLink => '請載入它';

  @override
  String get accountStartLoadConfigSuffix => '。';

  @override
  String get accountStartReuseEmailNote =>
      '如果您曾在伺服器註冊但未儲存復原金鑰，請選擇「新使用者」並使用相同的電子郵件。';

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
  String get accountConfirmedRegistration => '我已完成確認';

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

  @override
  String get accountRegisterViewKeyPrefix => '您可以';

  @override
  String get accountRegisterViewKeyLink => '查看目前的復原金鑰';

  @override
  String get accountRegisterViewKeySuffix => '。';

  @override
  String get settingsSoundTitle => '聲音';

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
  String get settingsNoDevices => '找不到裝置';

  @override
  String get settingsSoundSecureContext => '麥克風需要安全來源（HTTPS 或 localhost）。';

  @override
  String get settingsSoundPermissionDenied =>
      '麥克風權限被拒絕。請在瀏覽器允許：網址列鎖頭 → 網站設定 → 麥克風 → 允許。';

  @override
  String get settingsSoundRequestPermission => '請求麥克風權限';

  @override
  String get recoveryQrShow => '顯示二維碼';

  @override
  String get recoveryQrTitle => '恢復金鑰二維碼';

  @override
  String get recoveryQrHint => '在另一部裝置掃描此碼以輸入恢復金鑰。';

  @override
  String get recoveryQrScan => '掃描二維碼';

  @override
  String get recoveryQrScanTitle => '掃描恢復金鑰';

  @override
  String get recoveryQrScanHint => '將相機對準恢復金鑰的二維碼。';

  @override
  String get recoveryQrInvalid => '此二維碼不是有效的恢復金鑰。';

  @override
  String get recoveryQrCameraUnavailable => '相機無法使用。';

  @override
  String get recoveryQrPickImage => '選擇圖片';

  @override
  String get recoveryQrWarning => '此代碼是機密的，可完全存取您的帳戶。只向信任的裝置顯示。';

  @override
  String get panelFinishSetup => '完成設定';

  @override
  String get panelBalance => '增值餘額';

  @override
  String get finishSetupMessage => '完成必要設定即可開始使用應用程式。';

  @override
  String get finishSetupRegister => '在伺服器上註冊';

  @override
  String get finishSetupCheckStatus => '檢查註冊狀態';

  @override
  String get finishSetupRequestNewKey => '請求新金鑰';

  @override
  String get finishSetupEmailSent => '信件已寄出——請檢查你的 e-mail。';

  @override
  String get finishSetupOtherEmailPrefix => '您可以';

  @override
  String get finishSetupOtherEmailLink => '設定另一個 e-mail';

  @override
  String get finishSetupOtherEmailSuffix => '。';

  @override
  String get finishSetupKeyCreatedTitle => '金鑰已建立';

  @override
  String get finishSetupKeyCreatedBody => '新的復原金鑰已建立並儲存在此裝置上。';

  @override
  String get finishSetupViewKeyPrefix => '您可以';

  @override
  String get finishSetupViewKeyLink => '查看金鑰';

  @override
  String get finishSetupViewKeySuffix => '。';

  @override
  String get balancePanelEmpty => '餘額已用完。請增值以繼續使用伺服器。';

  @override
  String get balancePanelLow => '餘額偏低。請增值以繼續使用伺服器。';

  @override
  String get balanceTopUpAction => '增值';

  @override
  String get balanceTopUpDebugStub => '應用程式目前處於除錯模式，請聯絡開發者。';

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
      '最短語音持續時間：語音必須持續多久，系統才會視為訊息開始；短暫噪音會被過濾。靜音持續時間：靜音必須持續多久，系統才會視為訊息結束；這段停頓會結束訊息。';

  @override
  String get menuSpeakers => '說話者辨識…';

  @override
  String get speakerTitle => '說話者辨識';

  @override
  String get speakerConfigUnavailable => '設定不可用，無法編輯聲音。';

  @override
  String get speakerEmpty => '還沒有聲音。新增聲音以儲存說話者樣本。';

  @override
  String get speakerAddVoice => '新增聲音';

  @override
  String get speakerAddVoiceTitle => '新增聲音';

  @override
  String get speakerRenameTitle => '重新命名聲音';

  @override
  String get speakerNameLabel => '聲音名稱';

  @override
  String get speakerNameRequired => '請輸入聲音名稱。';

  @override
  String get speakerRename => '重新命名';

  @override
  String get speakerStorageServer => '伺服器';

  @override
  String get speakerStorageLocal => '本機';

  @override
  String get speakerStorageBoth => '伺服器與本機';

  @override
  String speakerSampleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 個樣本',
      one: '1 個樣本',
      zero: '沒有樣本',
    );
    return '$_temp0';
  }

  @override
  String get speakerMinSamplesNote => '需要三個或更多樣本才能進行辨識。';

  @override
  String get speakerAddSample => '新增樣本';

  @override
  String speakerSampleTitle(String name) {
    return '錄製樣本 — $name';
  }

  @override
  String speakerSampleHint(String minSeconds, String maxSeconds) {
    return '請清楚說話至少 $minSeconds 秒（最多 $maxSeconds 秒）。';
  }

  @override
  String get speakerSampleStop => '停止';

  @override
  String get speakerSampleRetry => '重新錄製';

  @override
  String speakerSampleElapsed(String elapsed, String max) {
    return '$elapsed / $max 秒';
  }

  @override
  String speakerSampleTooShort(String seconds) {
    return '樣本太短。請至少錄製 $seconds 秒。';
  }

  @override
  String get speakerSampleAnalysisFailed => '無法分析此樣本。';

  @override
  String speakerSampleUploadFailed(String message) {
    return '無法將樣本儲存到伺服器：$message';
  }

  @override
  String get speakerTestButton => '測試辨識';

  @override
  String get speakerTestTitle => '測試聲音辨識';

  @override
  String get speakerTestHint => '按下「錄製」，說些話，然後按「停止」。';

  @override
  String get speakerTestRecord => '錄製';

  @override
  String speakerTestRecognized(String name) {
    return '已辨識：$name';
  }

  @override
  String speakerTestConfidence(int percent) {
    return '信心度：$percent%';
  }

  @override
  String speakerTestDuration(String seconds) {
    return '時長：$seconds 秒';
  }

  @override
  String get speakerTestUnknown => '未辨識出聲音';

  @override
  String get speakerTestRetry => '重新錄製';

  @override
  String get speakerTestTooShort => '錄音太短。';

  @override
  String get speakerTestNoVoices => '請先新增聲音';

  @override
  String get speakerEraseSamples => '清除所有樣本';

  @override
  String get speakerDelete => '刪除聲音';

  @override
  String get speakerSaveConfigToServer => '將設定儲存到伺服器';

  @override
  String get speakerSampleProcessing => '正在處理樣本…';

  @override
  String speakerServerDeleteFailed(String message) {
    return '無法刪除伺服器副本：$message';
  }

  @override
  String get serverDeviceShareAction => '分享';

  @override
  String get serverDeviceShareTitle => '分享裝置';

  @override
  String get serverDeviceShareBody => '將此六位數代碼交給另一個帳號。代碼 15 分鐘內有效。';

  @override
  String get serverDeviceMultiAccount => '多帳號';

  @override
  String get serverAuthorizeShareAction => '依分享代碼授權';

  @override
  String get serverRecognitionShareBody => '共享裝置需要先啟用語音辨識或使用喚醒詞辨識——此設定在用戶端進行。';

  @override
  String get serverRecognitionRecipientBody =>
      '若要讓此裝置辨識您，請啟用語音偵測並新增聲音，及／或新增喚醒詞以供偵測。';

  @override
  String get serverRecognitionOk => '確定';

  @override
  String get serverRecognitionEnableLink => '在此帳號上啟用語音辨識';

  @override
  String get serverRecognitionAddVoicesLink => '啟用語音偵測並新增聲音';

  @override
  String get serverRecognitionAddWakeWordsLink => '新增喚醒詞以供偵測';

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
  String get settingsSpeakerRecognitionNoServerHint => '連接 AIUI 伺服器以變更此設定。';

  @override
  String get settingsSpeakerRecognitionHelpTitle => '關於說話者識別';

  @override
  String get settingsSpeakerRecognitionHelpBody =>
      '本機識別會在此裝置上識別說話者。伺服器識別會在 AIUI 伺服器上為共享裝置識別說話者。這兩個開關互相獨立。';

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
  String get xiaozhiWakeWordHint => '喚醒裝置的短語。';

  @override
  String get xiaozhiDetectionNoServer => '連接 AIUI 伺服器以變更此設定。';

  @override
  String get xiaozhiDropUnrecognized => '無法辨識用戶端時關閉連線';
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
  String get menuCodices => '代码集…';

  @override
  String get menuMcp => 'MCP 服务器…';

  @override
  String get menuServer => '服务器操作…';

  @override
  String get codexTitle => '代码集编辑器';

  @override
  String get codexLocal => '本地';

  @override
  String get codexServer => '服务器';

  @override
  String get codexDefault => '默认代码集';

  @override
  String get codexServerDefault => '服务器默认代码集';

  @override
  String get codexAdd => '添加代码集';

  @override
  String get codexEdit => '编辑代码集';

  @override
  String get codexDelete => '删除';

  @override
  String get codexDeleteTitle => '删除代码集？';

  @override
  String codexDeleteBody(String id) {
    return '删除代码集“$id”？';
  }

  @override
  String get codexId => 'ID';

  @override
  String get codexDescription => '描述';

  @override
  String get codexBody => '内容';

  @override
  String get codexPreview => '预览';

  @override
  String get codexSource => '源码';

  @override
  String get codexCopy => '复制内容';

  @override
  String get codexPaste => '粘贴内容';

  @override
  String get codexFromFile => '从文件加载内容…';

  @override
  String get codexSave => '保存';

  @override
  String get codexDuplicateId => '此 ID 已被使用。';

  @override
  String get codexIdRequired => '请输入 ID。';

  @override
  String get codexServerUnavailable => '连接到服务器以编辑服务器代码集。';

  @override
  String get codexServerSyncFailed => '无法加载服务器代码集。';

  @override
  String get codexSaved => '代码集已保存。';

  @override
  String get codexEmpty => '尚无代码集。';

  @override
  String get codexHelpTitle => '关于代码集';

  @override
  String get codexHelpBody =>
      '代码集是模型的角色和初始指示。ID 和描述供你识别；内容会发送给模型，可使用 markdown。模型可以在对话中切换代码集。';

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
  String get settingsAdvancedWarningTitle => '所有设置';

  @override
  String get settingsAdvancedWarningBody =>
      '此模式显示所有设置，包括危险的设置。更改这些设置可能会损坏应用或导致数据和访问权限丢失。';

  @override
  String get settingsAdvancedWarningConfirm => '确定，我了解风险';

  @override
  String get settingsAdvancedWarningCancel => '取消';

  @override
  String get settingsSetModeTitle => '设置模式';

  @override
  String get settingsModeIntro => '选择在哪里处理声音和文本。预设会更改图和/或 MCP 设置；当前模式会高亮显示。';

  @override
  String get settingsModeOfflineWarning =>
      '离线工作是专业模式：必须添加自己的 AI 服务商和模型，否则应用无法处理声音和文本。';

  @override
  String get settingsModeOffline => '离线工作，使用自己的 AI 模型';

  @override
  String get settingsModeLocalServer => '本地处理，模型在服务器上';

  @override
  String get settingsModeServerFull => '全部在服务器上处理';

  @override
  String settingsModeConfirmTitle(String mode) {
    return '应用“$mode”模式？';
  }

  @override
  String get settingsModeConfirmBodyOffline =>
      '图会保持原样。AIUI MCP 会被禁用，服务器模型节点（若存在）会被关闭，因此手动对图的修改会保留。';

  @override
  String get settingsModeConfirmBodyLocalServer =>
      '图会替换为基本本地图（一个服务器模型节点和一个工具调用器）。AIUI MCP 会被启用，其他 MCP 服务器保持不变；手动对图的修改可能会丢失。';

  @override
  String get settingsModeConfirmBodyServerFull =>
      '整个图会替换为服务器节点、音频设备和聊天。AIUI MCP 及所有已配置的 MCP 服务器都会被禁用，因此手动对图的修改可能会丢失。';

  @override
  String get settingsModeHelpOffline =>
      '应用完全在本设备上使用你自己的 AI 服务商和模型运行。图保持不变；服务器模型节点被关闭，AIUI MCP 被禁用。请添加服务商和模型，然后自行调整图。这是高级专业模式。';

  @override
  String get settingsModeHelpLocalServer =>
      '图在本设备上运行，但语音模型运行在 AIUI 服务器上。会写入一个包含服务器模型节点和工具调用器的基本图，启用 AIUI MCP，其他 MCP 服务器保持不变。';

  @override
  String get settingsModeHelpServerFull =>
      '所有声音和文本处理都在 AIUI 服务器上运行；应用作为终端使用。图会缩减为服务器节点、声音设备和聊天，AIUI MCP 被禁用，所有已配置的 MCP 服务器都被关闭。';

  @override
  String get settingsModeApply => '应用';

  @override
  String get settingsModeCancel => '取消';

  @override
  String get settingsModeResultOffline => '已应用离线模式。请添加自己的 AI 服务商和模型，然后调整图。';

  @override
  String get settingsModeResultLocalServer => '已应用本地处理。图在本设备上运行，模型在服务器上。';

  @override
  String get settingsModeResultServerFull =>
      '已应用服务器模式。所有声音和文本处理现在都在服务器上运行；应用作为终端使用。';

  @override
  String get settingsProvidersTitle => 'AI 提供商与 AI 模型';

  @override
  String get settingsProvidersHelp =>
      '提供商是应用连接以获取语音和文本模型的 AI 服务。可从模板添加提供商，然后编辑地址、保存 API 密钥的密钥条目名称和模型。其他设置是合并到提供商条目的 JSON 对象。';

  @override
  String get settingsProvidersAdd => '添加提供商';

  @override
  String get settingsProvidersAddTitle => '添加提供商';

  @override
  String get settingsProvidersTemplate => '模板';

  @override
  String get settingsProvidersTemplateQwen => 'Qwen 语音';

  @override
  String get settingsProvidersTemplateQwenInternational => 'Qwen 语音（国际）';

  @override
  String get settingsProvidersTemplateOther => '其他';

  @override
  String get settingsProvidersId => 'ID';

  @override
  String get settingsProvidersIdRequired => '请输入提供商 ID。';

  @override
  String get settingsProvidersIdFixed => '提供商 ID 是配置中的键，无法更改。';

  @override
  String get settingsProvidersUrl => 'URL';

  @override
  String get settingsProvidersApiKey => 'API 密钥';

  @override
  String get settingsProvidersApiKeyHint => '保存密钥的机密条目名称；密钥值绝不会写入配置。';

  @override
  String get settingsProvidersModel => '实时模型';

  @override
  String get settingsModelVoice => '音色';

  @override
  String get settingsProvidersRegion => '区域';

  @override
  String get settingsProvidersWorkspaceId => 'Workspace ID';

  @override
  String get settingsProvidersOtherSettings => '其他设置（JSON）';

  @override
  String get settingsProvidersOtherHint => '合并到此提供商的 JSON 对象。无效的 JSON 不会被应用。';

  @override
  String settingsProvidersOtherInvalid(String message) {
    return '无效的 JSON：$message';
  }

  @override
  String get settingsProvidersOtherNotObject => '值必须是 JSON 对象。';

  @override
  String get settingsProvidersSave => '保存';

  @override
  String get settingsProvidersSaved => '提供商设置已应用。';

  @override
  String get settingsProvidersEmpty => '尚未配置提供商。请添加一个。';

  @override
  String get settingsProvidersEnabled => '启用';

  @override
  String get settingsMcpTitle => 'MCP 服务器';

  @override
  String get settingsMcpHelp =>
      'MCP 服务器通过 MCP 协议为应用提供额外工具。你可以使用 AIUI 服务器的工具，也可以单独管理各个服务器。服务器管理将在后续版本中提供。';

  @override
  String get settingsMcpUseAiui => '使用 AIUI 服务器的 MCP';

  @override
  String get settingsMcpNoServerHint => '连接到 AIUI 服务器后即可使用其 MCP 工具。';

  @override
  String get settingsMcpEmpty => '尚未配置任何 MCP 服务器。';

  @override
  String get settingsMcpAddServer => '添加 MCP 服务器';

  @override
  String get settingsMcpComingSoon => '单独管理 MCP 服务器将在后续版本中提供。';

  @override
  String get settingsMcpSaved => 'MCP 设置已应用。';

  @override
  String get settingsServerConfigTitle => '服务器设置';

  @override
  String get settingsServerConfigHelpTitle => '关于服务器设置';

  @override
  String get settingsServerConfigHelpBody =>
      '此部分显示存储在账户服务器上的设置：服务器图形及相关设置。目前为占位符；编辑功能将在后续版本提供。设置会在启动和首次连接时自动同步。';

  @override
  String get settingsServerConfigPlaceholder => '编辑服务器设置将在后续版本提供。';

  @override
  String get settingsServerConfigNotConnected => '连接到服务器即可进行设置。';

  @override
  String get settingsServerConfigEdit => '编辑服务器设置';

  @override
  String get serverConfigMcpSection => '外部 MCP 服务器';

  @override
  String get serverConfigMcpSectionHelp =>
      '这些是存储在 AIUI 服务器上、属于你账户的 MCP 服务器。在此添加或移除，然后上传设置以应用更改。';

  @override
  String get serverConfigMcpAddress => '地址';

  @override
  String get serverConfigMcpAddressHint => 'https://host[:port][/path]';

  @override
  String get serverConfigMcpAddressInvalid => '请输入有效的 http(s) URL';

  @override
  String get serverConfigMcpToken => '令牌';

  @override
  String get serverConfigMcpTokenHint => '保留“...”不变即保留已存储的密钥';

  @override
  String get serverConfigMcpTimeout => '超时（秒）';

  @override
  String get serverConfigMcpTimeoutHint => '秒，可选';

  @override
  String get serverConfigMcpTimeoutInvalid => '请输入整数秒数（1–3600）';

  @override
  String get serverConfigMcpRemove => '移除';

  @override
  String get serverConfigMcpAdd => '添加服务器';

  @override
  String get serverConfigMcpEmpty => '没有外部 MCP 服务器。';

  @override
  String get serverConfigUpload => '更新服务器设置';

  @override
  String get serverConfigReset => '将服务器设置重置为默认值';

  @override
  String get serverConfigUploaded => '服务器配置已保存。';

  @override
  String get settingsStoreOnServer => '将设置存储到服务器';

  @override
  String get settingsStoreOnServerHint => '所有设置都会存储到服务器，之后可以加载。';

  @override
  String get settingsRestoreFromServer => '从服务器恢复设置';

  @override
  String get settingsRestoreConfirmTitle => '要从服务器恢复设置吗？';

  @override
  String get settingsRestoreConfirmBody => '此设备上的当前设置将被服务器上存储的副本替换。';

  @override
  String get settingsRestoreConfirmApply => '恢复';

  @override
  String get settingsStoredOnServer => '设置已存储到服务器。';

  @override
  String get settingsStoreFailed => '无法将设置存储到服务器。';

  @override
  String get settingsRestoredFromServer => '设置已从服务器恢复。';

  @override
  String get settingsRestoreFailed => '无法从服务器恢复设置。';

  @override
  String get settingsRestoreNoFile => '服务器上没有已存储的设置。';

  @override
  String get settingsLoadFromServerTitle => '要从服务器加载设置吗？';

  @override
  String get settingsLoadFromServerBody => '找到此账户存储在服务器上的设置。要用它们替换当前设置吗？';

  @override
  String get settingsLoadFromServerApply => '加载设置';

  @override
  String get settingsLoadFromServerNewerTimestampTitle => '要从服务器加载较新的设置吗？';

  @override
  String get settingsLoadFromServerNewerTimestampBody =>
      '服务器上的副本时间较新，但版本与此设备相同。要用它替换当前设置吗？';

  @override
  String get configSyncConflictTitle => '设置已在另一台设备上更改';

  @override
  String get configSyncConflictBody => '另一台设备更改了此配置（例如，您在另一台设备上编辑了设置）。';

  @override
  String get configSyncConflictTakeServer => '从服务器获取';

  @override
  String get configSyncConflictReplaceServer => '替换服务器上的副本';

  @override
  String get settingsStoreOverwriteTitle => '要覆盖服务器上较新的设置吗？';

  @override
  String get settingsStoreOverwriteBody =>
      '另一台设备已在服务器上保存了相同或较新版本的设置。仍要覆盖服务器上的副本吗？';

  @override
  String get settingsStoreOverwriteProceed => '覆盖';

  @override
  String get settingsRestoreStatusNewer => '服务器上的副本比此设备的设置较新。';

  @override
  String get settingsRestoreStatusSameRevisionNewer => '服务器上的副本时间较新，但版本与此设备相同。';

  @override
  String get settingsRestoreStatusNotNewer => '服务器上的副本不比此设备的设置较新。';

  @override
  String get serverConfigResetDone => '服务器配置已重置为默认值。';

  @override
  String get serverConfigResetConfirmTitle => '重置服务器配置？';

  @override
  String get serverConfigResetConfirmBody => '这将删除存储在服务器上的配置并恢复默认值。';

  @override
  String get serverConfigResetConfirmCancel => '取消';

  @override
  String get serverConfigResetConfirmApply => '重置';

  @override
  String get serverConfigUploadFailed => '无法保存服务器配置。';

  @override
  String get serverConfigModelSettings => '模型设置';

  @override
  String get serverConfigModelSettingsHelp => '设置服务器模型的音色。留空则使用服务器默认值。';

  @override
  String get serverConfigTemplatesSection => '图模板';

  @override
  String get serverConfigTemplatesSectionHelp =>
      '由运营者定义的预设，可一个动作切换服务器端图（模型、代码集、工具）。选择后会覆盖服务器上的这些区段；其他设置保持不变。';

  @override
  String get serverConfigTemplateLabel => '模板';

  @override
  String get serverConfigTemplateEmpty => '此服务器没有可用的图模板。';

  @override
  String get serverConfigTemplateLoadFailed => '无法加载图模板。';

  @override
  String get serverConfigTemplateSelect => '选择此模板';

  @override
  String get serverConfigTemplateConfirmTitle => '要应用此图模板吗？';

  @override
  String get serverConfigTemplateConfirmBody =>
      '这会用模板内容覆盖部分服务器配置（例如图、代码集、工具或 MCP 服务器）。其他设置保持不变。';

  @override
  String get serverConfigTemplateConfirmCancel => '取消';

  @override
  String get serverConfigTemplateConfirmApply => '应用';

  @override
  String get serverConfigTemplateDone => '图模板已应用。';

  @override
  String get serverConfigConflictTitle => '两边的设置都已更改';

  @override
  String get serverConfigConflictBody => '此设备和服务器上的设置都已更改。要保留哪一份？';

  @override
  String get serverConfigConflictUseDevice => '使用此设备的设置';

  @override
  String get serverConfigConflictUseServer => '使用服务器的设置';

  @override
  String get serverConfigConflictHelpTitle => '关于此冲突';

  @override
  String serverConfigConflictHelpBody(
    String deviceRevision,
    String serverRevision,
  ) {
    return '设备上次同步的修订为 $deviceRevision；服务器当前的修订为 $serverRevision。“使用此设备的设置”会上传此设备的设置并替换服务器的设置。“使用服务器的设置”会用服务器设置替换此设备的设置，并丢弃本地更改。';
  }

  @override
  String get serverConfigConflictNoRevision => '尚未同步';

  @override
  String get settingsHelpSetMode => '关于设置模式';

  @override
  String get settingsHelpProviders => '关于 AI 提供商与 AI 模型';

  @override
  String get settingsHelpMcp => '关于 MCP 服务器';

  @override
  String get settingsHelpAccount => '关于账户部分';

  @override
  String get settingsHelpAccountBody =>
      '此部分管理恢复密钥和服务器账户：注册、登录、获取服务器令牌，以及显示保存在此设备上的密钥。账户仅依靠恢复密钥运作；没有服务器时，应用仍可在本地使用。';

  @override
  String get settingsHelpAppearance => '关于外观和语言';

  @override
  String get settingsHelpAppearanceBody =>
      '选择主题预设、浅色或深色模式、密度和语言，并设置工作区宽度和阈值。更改会立即应用并实时显示；无效的值会保留最后可用的配置。';

  @override
  String get settingsHelpServer => '关于服务器设置';

  @override
  String get settingsHelpServerBody =>
      '服务器地址是您的 aiui 兼容服务器运行的位置；留空时使用页面来源。注册会把恢复密钥关联到该服务器上的账户，获取令牌或刷新令牌会取得服务器面板所用的账户令牌。令牌不会被保存。';

  @override
  String get settingsHelpDanger => '关于危险区域';

  @override
  String get settingsHelpDangerBody =>
      '此操作会删除此设备上保存的所有内容：配置、恢复密钥、服务器会话和所有本地数据。无法撤销。如果之后可能需要，请先保存配置或抄下恢复密钥。';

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
  String get chatChangeCodex => '更换代码集';

  @override
  String get chatCodexSwitched => '已切换代码集。';

  @override
  String get chatCodexSwitchFailed => '无法切换代码集。';

  @override
  String get chatCodexServerOnly => '仅在连接服务器时可以更换代码集。';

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
  String get chatNote => '备注';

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
  String get chatReconnect => '连接';

  @override
  String get headerLowBalance => '余额不足';

  @override
  String get headerBalanceEmpty => '余额为空';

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
  String get panelMcp => 'MCP 服务器';

  @override
  String get panelServerSetup => '服务器设置';

  @override
  String get mcpStatusNotConnected => '连接到服务器以查看 MCP 状态。';

  @override
  String get mcpStatusEmpty => '没有 MCP 服务器。';

  @override
  String get mcpStatusError => '无法加载 MCP 状态。';

  @override
  String get mcpStatusRetry => '重试';

  @override
  String get mcpStatusDetails => '详细信息';

  @override
  String get mcpStatusDetailsTitle => 'MCP 服务器错误';

  @override
  String get mcpStatusLoading => '正在加载…';

  @override
  String get mcpOriginLocal => '本地';

  @override
  String get mcpOriginServer => '服务器';

  @override
  String get panelRecoveryKey => '恢复密钥';

  @override
  String get panelChat => '对话';

  @override
  String get panelDebug => '调试';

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
  String get serverRefresh => '刷新';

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
  String get serverDevicesTitle => '已连接的 xiaozhi 设备';

  @override
  String get serverAuthorizeTitle => '授权 xiaozhi 设备…';

  @override
  String get serverAuthorizeCodeLabel => '代码';

  @override
  String get serverAuthorizeCodeHint => '123456';

  @override
  String get serverAuthorizeMacLabel => 'MAC';

  @override
  String get serverAuthorizeMacHint => 'xx:xx:xx:xx:xx:xx';

  @override
  String get serverAuthorizeCodeAction => '按代码授权';

  @override
  String get serverAuthorizeMacAction => '按 MAC 授权';

  @override
  String get serverAuthorizeInvalidCode => '请输入六位数字代码。';

  @override
  String get serverAuthorizeInvalidMac => '请输入形如 xx:xx:xx:xx:xx:xx 的 MAC 地址。';

  @override
  String get serverAuthorizeInvalidInput => '代码或 MAC 无效';

  @override
  String get serverAuthorizeNotFound => '未收到此设备的请求';

  @override
  String get serverAuthorizeSuccess => '设备已授权。';

  @override
  String get serverAuthorizeTokenExpired => '登录已过期，请重新登录。';

  @override
  String get serverDevicesEmpty => '没有已连接的设备。';

  @override
  String get serverDevicesNever => '从未';

  @override
  String serverDevicesLastSeen(String time) {
    return '最后在线：$time';
  }

  @override
  String get serverDevicesRefresh => '刷新';

  @override
  String get serverDevicesConnectLog => '查看连接日志';

  @override
  String get serverConnectLogTitle => '连接日志';

  @override
  String get serverConnectLogEmpty => '暂无连接尝试。';

  @override
  String get serverConnectLogVoiceRecognized => '已识别声纹';

  @override
  String get serverConnectLogNoVoices => '未识别到声纹';

  @override
  String get serverConnectLogWakeWordNoMatch => '未识别到唤醒词';

  @override
  String get serverConnectLogWakeWordRecognized => '已识别唤醒词';

  @override
  String get serverConnectLogDetectionDisabled => '识别已停用';

  @override
  String get serverConnectLogSttFailed => '语音识别错误';

  @override
  String get serverConnectLogTranscript => '识别文本';

  @override
  String serverConnectLogRouted(String account) {
    return '已路由至 $account';
  }

  @override
  String get serverConnectLogDropped => '已丢弃';

  @override
  String get serverConnectLogCheckedAccounts => '检查的账号';

  @override
  String get serverDeviceTokens => '已使用令牌';

  @override
  String get serverDevicesNoServerTitle => '未连接服务器';

  @override
  String get serverDevicesNoServerHint => '连接到服务器并登录后即可管理 xiaozhi 设备。';

  @override
  String get serverDeviceRemoveAction => '删除';

  @override
  String get serverDeviceRemoveTitle => '删除设备？';

  @override
  String serverDeviceRemoveConfirm(String mac) {
    return '删除 xiaozhi 设备 $mac？其访问令牌将失效。';
  }

  @override
  String get serverDeviceSharedBadge => '与你共享';

  @override
  String get serverDeviceSharedHint => '不是你的设备 — 由其他账号共享。';

  @override
  String get serverDeviceDetachAction => '解除共享';

  @override
  String get serverDeviceDetachTitle => '解除共享设备？';

  @override
  String get serverDeviceDetachConfirm => '这将从您的账号中移除该设备。';

  @override
  String get serverMusicTitle => '已上传的录音';

  @override
  String get serverMusicUpload => '上传录音';

  @override
  String get serverMusicSelectFiles => '选择文件';

  @override
  String get serverMusicSelectFolder => '选择文件夹';

  @override
  String serverMusicUploaded(int count) {
    return '已上传 $count 条录音';
  }

  @override
  String serverMusicUploadProgress(int done, int total) {
    return '正在上传 $done / $total';
  }

  @override
  String get serverMusicEmpty => '尚未上传任何录音。';

  @override
  String get serverMusicDeleteTitle => '删除录音？';

  @override
  String get serverMusicDeleteAction => '删除';

  @override
  String get accountStartTitle => '账户设置';

  @override
  String get accountStartNewDeviceMessage =>
      'aiui 可以使用外部服务：AI 模型与 MCP 服务器。这需要电子恢复密钥和服务器账号。还有离线模式，所有处理都在此设备本地进行，适合高级用户。';

  @override
  String get accountStartNewUser => '新用户';

  @override
  String get accountStartEnterKey => '现有用户：输入密钥';

  @override
  String get accountStartLoadConfig => '从文件加载配置…';

  @override
  String get accountStartLoadConfigPrefix => '如果您已有保存的配置文件，';

  @override
  String get accountStartLoadConfigLink => '请加载它';

  @override
  String get accountStartLoadConfigSuffix => '。';

  @override
  String get accountStartReuseEmailNote =>
      '如果您曾在服务器注册但未保存恢复密钥，请选择“新用户”并使用相同的电子邮箱。';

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
  String get accountConfirmedRegistration => '我已确认注册';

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
  String get accountSettingsNameLabel => '显示名称';

  @override
  String get accountSettingsNameRequired => '请输入显示名称。';

  @override
  String get accountSettingsTimezoneLabel => '时区';

  @override
  String get accountSettingsTimezoneUnset => '未设置';

  @override
  String get accountSettingsLocationLabel => '位置';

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

  @override
  String get accountRegisterViewKeyPrefix => '您可以';

  @override
  String get accountRegisterViewKeyLink => '查看当前恢复密钥';

  @override
  String get accountRegisterViewKeySuffix => '。';

  @override
  String get settingsSoundTitle => '声音';

  @override
  String get settingsSoundSettings => '声音设置';

  @override
  String get settingsPlaybackDevice => '播放设备';

  @override
  String get settingsRecordingDevice => '录音设备';

  @override
  String get settingsDefaultDevice => '默认设备';

  @override
  String get settingsUnknownDevice => '未知设备';

  @override
  String get settingsTestSpeaker => '测试扬声器';

  @override
  String get settingsTestMicrophone => '测试麦克风';

  @override
  String get settingsStopTestMicrophone => '停止麦克风测试';

  @override
  String get settingsMicrophoneLevel => '麦克风音量';

  @override
  String get settingsSoundTestFailed => '声音测试失败。';

  @override
  String get settingsSoundChangeFailed => '声音设置未保存。';

  @override
  String get settingsNoDevices => '未找到设备';

  @override
  String get settingsSoundSecureContext => '麦克风需要安全上下文（HTTPS 或 localhost）。';

  @override
  String get settingsSoundPermissionDenied =>
      '麦克风权限被拒绝。请在浏览器中允许：地址栏锁形图标 → 网站设置 → 麦克风 → 允许。';

  @override
  String get settingsSoundRequestPermission => '请求麦克风权限';

  @override
  String get recoveryQrShow => '显示二维码';

  @override
  String get recoveryQrTitle => '恢复密钥二维码';

  @override
  String get recoveryQrHint => '在另一台设备上扫描此代码以输入恢复密钥。';

  @override
  String get recoveryQrScan => '扫描二维码';

  @override
  String get recoveryQrScanTitle => '扫描恢复密钥';

  @override
  String get recoveryQrScanHint => '将相机对准恢复密钥的二维码。';

  @override
  String get recoveryQrInvalid => '此二维码不是有效的恢复密钥。';

  @override
  String get recoveryQrCameraUnavailable => '相机不可用。';

  @override
  String get recoveryQrPickImage => '选择图片';

  @override
  String get recoveryQrWarning => '此代码是机密的，可完全访问您的账户。只向受信任的设备显示。';

  @override
  String get panelFinishSetup => '完成设置';

  @override
  String get panelBalance => '充值余额';

  @override
  String get finishSetupMessage => '完成必要设置即可开始使用应用。';

  @override
  String get finishSetupRegister => '在服务器上注册';

  @override
  String get finishSetupCheckStatus => '检查注册状态';

  @override
  String get finishSetupRequestNewKey => '请求新密钥';

  @override
  String get finishSetupEmailSent => '邮件已发送——请检查你的 e-mail。';

  @override
  String get finishSetupOtherEmailPrefix => '您可以';

  @override
  String get finishSetupOtherEmailLink => '设置另一个 e-mail';

  @override
  String get finishSetupOtherEmailSuffix => '。';

  @override
  String get finishSetupKeyCreatedTitle => '密钥已创建';

  @override
  String get finishSetupKeyCreatedBody => '新的恢复密钥已创建并保存在此设备上。';

  @override
  String get finishSetupViewKeyPrefix => '您可以';

  @override
  String get finishSetupViewKeyLink => '查看密钥';

  @override
  String get finishSetupViewKeySuffix => '。';

  @override
  String get balancePanelEmpty => '余额已用完。请充值以继续使用服务器。';

  @override
  String get balancePanelLow => '余额不足。请充值以继续使用服务器。';

  @override
  String get balanceTopUpAction => '充值';

  @override
  String get balanceTopUpDebugStub => '应用当前处于调试模式，请联系开发者。';

  @override
  String get settingsVadTitle => 'VAD';

  @override
  String get settingsVadMinSpeech => '最短语音持续时间（毫秒）';

  @override
  String get settingsVadSilence => '静音持续时间（毫秒）';

  @override
  String get settingsVadHelpTitle => '关于语音活动检测';

  @override
  String get settingsVadHelpBody =>
      '最短语音持续时间：语音必须持续多久，系统才会视为消息开始；短暂噪音会被过滤。静音持续时间：静音必须持续多久，系统才会视为消息结束；这段停顿会结束消息。';

  @override
  String get menuSpeakers => '说话者识别…';

  @override
  String get speakerTitle => '说话者识别';

  @override
  String get speakerConfigUnavailable => '配置不可用，无法编辑声音。';

  @override
  String get speakerEmpty => '还没有声音。添加声音以存储说话者样本。';

  @override
  String get speakerAddVoice => '添加声音';

  @override
  String get speakerAddVoiceTitle => '添加声音';

  @override
  String get speakerRenameTitle => '重命名声音';

  @override
  String get speakerNameLabel => '声音名称';

  @override
  String get speakerNameRequired => '请输入声音名称。';

  @override
  String get speakerRename => '重命名';

  @override
  String get speakerStorageServer => '服务器';

  @override
  String get speakerStorageLocal => '本地';

  @override
  String get speakerStorageBoth => '服务器和本地';

  @override
  String speakerSampleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个样本',
      one: '1 个样本',
      zero: '没有样本',
    );
    return '$_temp0';
  }

  @override
  String get speakerMinSamplesNote => '需要三个或更多样本才能进行识别。';

  @override
  String get speakerAddSample => '添加样本';

  @override
  String speakerSampleTitle(String name) {
    return '录制样本 — $name';
  }

  @override
  String speakerSampleHint(String minSeconds, String maxSeconds) {
    return '请清楚说话至少 $minSeconds 秒（最多 $maxSeconds 秒）。';
  }

  @override
  String get speakerSampleStop => '停止';

  @override
  String get speakerSampleRetry => '重新录制';

  @override
  String speakerSampleElapsed(String elapsed, String max) {
    return '$elapsed / $max 秒';
  }

  @override
  String speakerSampleTooShort(String seconds) {
    return '样本太短。请至少录制 $seconds 秒。';
  }

  @override
  String get speakerSampleAnalysisFailed => '无法分析此样本。';

  @override
  String speakerSampleUploadFailed(String message) {
    return '无法将样本保存到服务器：$message';
  }

  @override
  String get speakerTestButton => '测试识别';

  @override
  String get speakerTestTitle => '测试声音识别';

  @override
  String get speakerTestHint => '按“录制”，说些什么，然后按“停止”。';

  @override
  String get speakerTestRecord => '录制';

  @override
  String speakerTestRecognized(String name) {
    return '已识别：$name';
  }

  @override
  String speakerTestConfidence(int percent) {
    return '置信度：$percent%';
  }

  @override
  String speakerTestDuration(String seconds) {
    return '时长：$seconds 秒';
  }

  @override
  String get speakerTestUnknown => '未识别出声音';

  @override
  String get speakerTestRetry => '重新录制';

  @override
  String get speakerTestTooShort => '录音太短。';

  @override
  String get speakerTestNoVoices => '请先添加声音';

  @override
  String get speakerEraseSamples => '清除所有样本';

  @override
  String get speakerDelete => '删除声音';

  @override
  String get speakerSaveConfigToServer => '将配置保存到服务器';

  @override
  String get speakerSampleProcessing => '正在处理样本…';

  @override
  String speakerServerDeleteFailed(String message) {
    return '无法删除服务器副本：$message';
  }

  @override
  String get serverDeviceShareAction => '分享';

  @override
  String get serverDeviceShareTitle => '分享设备';

  @override
  String get serverDeviceShareBody => '将此六位数代码交给另一个账号。代码 15 分钟内有效。';

  @override
  String get serverDeviceMultiAccount => '多账号';

  @override
  String get serverAuthorizeShareAction => '按分享代码授权';

  @override
  String get serverRecognitionShareBody => '共享设备需要先启用语音识别或使用唤醒词识别——此设置需在客户端进行。';

  @override
  String get serverRecognitionRecipientBody =>
      '若要让此设备识别您，请启用语音检测并添加声音，和/或添加唤醒词以进行检测。';

  @override
  String get serverRecognitionOk => '确定';

  @override
  String get serverRecognitionEnableLink => '在此账户上启用语音识别';

  @override
  String get serverRecognitionAddVoicesLink => '启用语音检测并添加声音';

  @override
  String get serverRecognitionAddWakeWordsLink => '添加唤醒词以进行检测';

  @override
  String serverRecognitionEnableFailed(String message) {
    return '无法启用语音识别：$message';
  }

  @override
  String get serverRecognitionEnableNotSaved => '设置未保存到服务器。';

  @override
  String get settingsSpeakerRecognitionTitle => '说话者识别';

  @override
  String get settingsSpeakerRecognitionLocal => '本地识别';

  @override
  String get settingsSpeakerRecognitionServer => '服务器识别';

  @override
  String get settingsSpeakerRecognitionNoServerHint => '连接 AIUI 服务器以更改此设置。';

  @override
  String get settingsSpeakerRecognitionHelpTitle => '关于说话者识别';

  @override
  String get settingsSpeakerRecognitionHelpBody =>
      '本地识别会在此设备上识别说话者。服务器识别会在 AIUI 服务器上为共享设备识别说话者。这两个开关相互独立。';

  @override
  String settingsSpeakerRecognitionSaveFailed(String message) {
    return '无法保存服务器设置：$message';
  }

  @override
  String get xiaozhiDetectionTitle => 'xiaozhi 检测';

  @override
  String get xiaozhiDetectByVoice => '通过语音';

  @override
  String get xiaozhiDetectByWakeWord => '通过唤醒词';

  @override
  String get xiaozhiWakeWordLabel => '唤醒词';

  @override
  String get xiaozhiWakeWordHint => '唤醒设备的短语。';

  @override
  String get xiaozhiDetectionNoServer => '连接 AIUI 服务器以更改此设置。';

  @override
  String get xiaozhiDropUnrecognized => '无法识别客户端时关闭连接';
}
