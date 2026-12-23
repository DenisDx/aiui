// ignore_for_file: deprecated_member_use, depend_on_referenced_packages

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'aiui';

  @override
  String get actionOk => 'ОК';

  @override
  String get actionClose => 'Закрыть';

  @override
  String get actionCancel => 'Отмена';

  @override
  String get actionSave => 'Сохранить';

  @override
  String get actionAllow => 'Разрешить';

  @override
  String get actionReject => 'Отклонить';

  @override
  String get actionSend => 'Отправить';

  @override
  String get menuSettings => 'Настройки…';

  @override
  String get menuSave => 'Сохранить конфигурацию…';

  @override
  String get menuLoad => 'Загрузить конфигурацию…';

  @override
  String get menuCodices => 'Кодексы…';

  @override
  String get menuMcp => 'Серверы MCP…';

  @override
  String get menuServer => 'Операции сервера…';

  @override
  String get codexTitle => 'Редактор кодексов';

  @override
  String get codexLocal => 'Локальные';

  @override
  String get codexServer => 'Серверные';

  @override
  String get codexDefault => 'Кодекс по умолчанию';

  @override
  String get codexServerDefault => 'Кодекс сервера по умолчанию';

  @override
  String get codexAdd => 'Добавить кодекс';

  @override
  String get codexEdit => 'Изменить кодекс';

  @override
  String get codexDelete => 'Удалить';

  @override
  String get codexDeleteTitle => 'Удалить кодекс?';

  @override
  String codexDeleteBody(String id) {
    return 'Удалить кодекс «$id»?';
  }

  @override
  String get codexId => 'ID';

  @override
  String get codexDescription => 'Описание';

  @override
  String get codexBody => 'Текст';

  @override
  String get codexPreview => 'Предпросмотр';

  @override
  String get codexSource => 'Исходник';

  @override
  String get codexCopy => 'Копировать текст';

  @override
  String get codexPaste => 'Вставить текст';

  @override
  String get codexFromFile => 'Загрузить текст из файла…';

  @override
  String get codexSave => 'Сохранить';

  @override
  String get codexDuplicateId => 'Этот ID уже используется.';

  @override
  String get codexIdRequired => 'Введите ID.';

  @override
  String get codexServerUnavailable =>
      'Подключитесь к серверу, чтобы редактировать серверные кодексы.';

  @override
  String get codexServerSyncFailed => 'Не удалось загрузить серверные кодексы.';

  @override
  String get codexSaved => 'Кодекс сохранён.';

  @override
  String get codexEmpty => 'Кодексов пока нет.';

  @override
  String get codexHelpTitle => 'О кодексах';

  @override
  String get codexHelpBody =>
      'Кодекс — это роль и начальные инструкции для модели. ID и описание нужны вам, текст отправляется модели и может содержать markdown. Модель может переключать кодексы во время разговора.';

  @override
  String get dialogConfigUnavailableTitle => 'Конфигурация недоступна';

  @override
  String get dialogConfigUnavailableSaveMessage =>
      'Сохранённая конфигурация непригодна; сохранение отключено.';

  @override
  String get dialogConfigUnavailableRepairMessage =>
      'Сохранённая конфигурация непригодна; восстановите её в настройках.';

  @override
  String get dialogConfigNotExportedTitle => 'Конфигурация не экспортирована';

  @override
  String get dialogConfigExportFailed =>
      'Не удалось экспортировать конфигурацию.';

  @override
  String get saveOutcomeSaved => 'Сохранено через системный диалог.';

  @override
  String get saveOutcomeCancelled =>
      'Диалог сохранения отменён; ничего не изменилось.';

  @override
  String get saveOutcomeFailed =>
      'Системный диалог сохранения завершился ошибкой.';

  @override
  String get saveOutcomeNotRequested => 'Диалог сохранения не запрашивался.';

  @override
  String get storedOnlySaved => 'только файл сохранён; документ не изменён';

  @override
  String get storedUnchanged => 'без изменений';

  @override
  String get appliedUnchanged =>
      'Применённые настройки: без изменений. Сохранение не применяет и не активирует настройки.';

  @override
  String documentRevision(String revision) {
    return 'Ревизия документа: $revision';
  }

  @override
  String get dialogConfigSavedTitle => 'Конфигурация сохранена';

  @override
  String get dialogConfigExportTitle => 'Экспорт конфигурации';

  @override
  String get dialogImportRefusedTitle => 'Импорт отклонён';

  @override
  String get importTooLargeMessage =>
      'Выбранный файл превышает настроенный предел импорта. Ничего не изменилось.';

  @override
  String get candidateRefused => 'Кандидат отклонён.';

  @override
  String get nothingChangedMessage =>
      'Ничего не изменилось: сохранённый документ и активные настройки не изменены.';

  @override
  String get importReviewTitle => 'Проверка импорта конфигурации';

  @override
  String importFileLabel(String fileName) {
    return 'Файл: $fileName';
  }

  @override
  String get importWholeDocument =>
      'Импорт всего документа: заменяет всю конфигурацию.';

  @override
  String get importMigrated => 'Источник мигрирован к текущей версии.';

  @override
  String get importChangesHeader =>
      'Изменения (только пути; значения не показываются):';

  @override
  String importAddedPaths(String paths) {
    return 'Добавлено: $paths';
  }

  @override
  String importChangedPaths(String paths) {
    return 'Изменено: $paths';
  }

  @override
  String importRemovedPaths(String paths) {
    return 'Удалено: $paths';
  }

  @override
  String get importNoChanges => 'Действующие значения не меняются.';

  @override
  String importPreservedInert(String paths) {
    return 'Сохранены инертные расширения (хранятся, не исполняются): $paths';
  }

  @override
  String get importMcpUnapproved =>
      'Серверы MCP из этого импорта остаются неодобренными и не подключаются до вашего одобрения.';

  @override
  String get importApplyAdvisory =>
      'Политика применения, сообщённая библиотекой, для импорта всего документа носит справочный характер: может потребоваться перезагрузка или перезапуск, даже если библиотека сообщает, что конфигурация применена.';

  @override
  String get importReplaceConfiguration => 'Заменить конфигурацию';

  @override
  String get importStoredTitle => 'Импорт конфигурации сохранён';

  @override
  String get configNotStored => 'Конфигурация не сохранена.';

  @override
  String get storedYes => 'Сохранено: да.';

  @override
  String get applyHostFailed =>
      'Применено: обработчик приложения завершился ошибкой после записи.';

  @override
  String applyLibraryReports(String state) {
    return 'Применено: библиотека сообщает «$state»; для импорта всего документа это справочно, и перезагрузка или перезапуск всё ещё могут потребоваться.';
  }

  @override
  String get applyUnknownState => 'неизвестное состояние';

  @override
  String get storedEditorRereadFailed =>
      'Сохранено, но редактор не смог перечитать документ.';

  @override
  String preservedInertShort(String paths) {
    return 'Сохранённые инертные расширения: $paths';
  }

  @override
  String get screenUnavailableTitle => 'Экран недоступен';

  @override
  String screenNotRegistered(String route) {
    return 'Для маршрута «$route» не зарегистрирован экран.';
  }

  @override
  String screenBuilderNotWidget(String route) {
    return 'Построитель экрана для «$route» не вернул виджет Flutter.';
  }

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get settingsRepairApplied =>
      'Конфигурация восстановлена и открыта заново. Перезапустите приложение, чтобы применить её к работающим службам.';

  @override
  String get settingsStillInvalidTitle => 'Конфигурация всё ещё неверна';

  @override
  String get settingsValidityViolated => 'Нарушены правила достоверности:';

  @override
  String get settingsUnknownError => 'Неизвестная ошибка';

  @override
  String get settingsRepairFromFile => 'Восстановить из файла…';

  @override
  String settingsStorage(String label) {
    return 'Хранилище: $label';
  }

  @override
  String settingsRevision(String revision) {
    return 'Ревизия $revision';
  }

  @override
  String get settingsStoredUnavailable => 'Сохранённая конфигурация недоступна';

  @override
  String get settingsAppearanceTitle => 'Оформление и язык';

  @override
  String get settingsThemeMode => 'Режим темы';

  @override
  String get themeModeSystem => 'Как в системе';

  @override
  String get themeModeLight => 'Светлая';

  @override
  String get themeModeDark => 'Тёмная';

  @override
  String get settingsThemePreset => 'Набор темы';

  @override
  String get settingsPresetDefault => 'По умолчанию';

  @override
  String get themeSignal => 'Сигнал';

  @override
  String get themeAurora => 'Аврора';

  @override
  String get themeEmber => 'Эмбер';

  @override
  String get settingsDensity => 'Плотность';

  @override
  String get densityComfortable => 'Просторная';

  @override
  String get densityStandard => 'Стандартная';

  @override
  String get densityCompact => 'Компактная';

  @override
  String get settingsLanguage => 'Язык';

  @override
  String get settingsLanguageSystem => 'Как в системе';

  @override
  String get settingsWorkingAreaWidth => 'Доля ширины рабочей области (%)';

  @override
  String get settingsWorkingAreaThreshold => 'Порог ширины рабочей области, px';

  @override
  String get settingsResetAppearance => 'Сбросить всё оформление';

  @override
  String get settingsResetThemeGroup => 'Сбросить тему';

  @override
  String get settingsResetLayoutGroup => 'Сбросить макет';

  @override
  String get settingsResetLocalizationGroup => 'Сбросить язык';

  @override
  String get settingsResetConversationGroup => 'Сбросить диалог';

  @override
  String get settingsCancelChanges =>
      'Отменить несохранённые изменения оформления';

  @override
  String get settingsCollapseAll => 'Свернуть всё';

  @override
  String get settingsExpandAll => 'Развернуть всё';

  @override
  String get settingsAdvancedMode => 'Продвинутые настройки';

  @override
  String get settingsSwitchSimple => 'Перейти в простой режим';

  @override
  String get settingsAllSettings => 'Все настройки';

  @override
  String get settingsAllSettingsPanel => 'Все настройки';

  @override
  String get settingsReturnSimple => 'Вернуться в простой режим';

  @override
  String get settingsAdvancedWarningTitle => 'Все настройки';

  @override
  String get settingsAdvancedWarningBody =>
      'В этом режиме показаны все настройки, включая опасные. Их изменение может сломать приложение или привести к потере данных и доступа.';

  @override
  String get settingsAdvancedWarningConfirm => 'ОК, я понимаю риск';

  @override
  String get settingsAdvancedWarningCancel => 'Отмена';

  @override
  String get settingsSetModeTitle => 'Режим работы';

  @override
  String get settingsModeIntro =>
      'Выберите, где обрабатываются звук и текст. Пресет меняет граф и/или настройки MCP; текущий режим выделен.';

  @override
  String get settingsModeOfflineWarning =>
      'Оффлайн-работа — профессиональный режим: нужно добавить собственные провайдеры и ИИ-модели, иначе приложение не сможет обрабатывать звук и текст.';

  @override
  String get settingsModeOffline => 'Оффлайн работа, собственные ИИ модели';

  @override
  String get settingsModeLocalServer =>
      'Локальная обработка, модель на сервере';

  @override
  String get settingsModeServerFull => 'Вся обработка на сервере';

  @override
  String settingsModeConfirmTitle(String mode) {
    return 'Применить режим «$mode»?';
  }

  @override
  String get settingsModeConfirmBodyOffline =>
      'Граф сохраняется как есть. MCP AIUI отключается, а узел серверной модели, если он есть, выключается; ручные правки графа сохраняются.';

  @override
  String get settingsModeConfirmBodyLocalServer =>
      'Граф заменяется базовым локальным графом (один узел серверной модели и один вызывающий инструменты). MCP AIUI включается, остальные MCP-серверы не меняются; ручные правки графа могут быть потеряны.';

  @override
  String get settingsModeConfirmBodyServerFull =>
      'Весь граф заменяется серверным узлом, звуковым устройством и чатом. MCP AIUI и все настроенные MCP-серверы отключаются, поэтому ручные правки графа могут быть потеряны.';

  @override
  String get settingsModeHelpOffline =>
      'Приложение работает полностью на этом устройстве с вашими провайдерами и моделями. Граф не перезаписывается; серверная модель выключается, а MCP AIUI отключается. Добавьте провайдеров и модели, затем настройте граф самостоятельно. Это продвинутый, профессиональный режим.';

  @override
  String get settingsModeHelpLocalServer =>
      'Граф работает на этом устройстве, но голосовая модель — на сервере AIUI. Записывается базовый граф с одной серверной моделью и одним исполнителем инструментов, MCP AIUI включается, остальные MCP-серверы не меняются.';

  @override
  String get settingsModeHelpServerFull =>
      'Вся обработка звука и текста выполняется на сервере AIUI; приложение работает как терминал. Граф сокращается до серверного узла, звукового устройства и чата, MCP AIUI отключается, а все настроенные MCP-серверы выключаются.';

  @override
  String get settingsModeApply => 'Применить';

  @override
  String get settingsModeCancel => 'Отмена';

  @override
  String get settingsModeResultOffline =>
      'Оффлайн-режим применён. Добавьте собственные провайдеры и модели ИИ, затем настройте граф.';

  @override
  String get settingsModeResultLocalServer =>
      'Локальная обработка применена. Граф работает на этом устройстве, модель — на сервере.';

  @override
  String get settingsModeResultServerFull =>
      'Серверный режим применён. Вся обработка звука и текста теперь на сервере; приложение работает как терминал.';

  @override
  String get settingsProvidersTitle => 'Провайдеры и ИИ-модели';

  @override
  String get settingsProvidersHelp =>
      'Провайдер — это ИИ-сервис, к которому приложение обращается за речевыми и текстовыми моделями. Добавьте провайдера из шаблона, затем укажите адрес, имя секретной записи с ключом API и модель. Прочие настройки — это JSON-объект, объединяемый с записью провайдера.';

  @override
  String get settingsProvidersAdd => 'Добавить провайдера';

  @override
  String get settingsProvidersAddTitle => 'Добавить провайдера';

  @override
  String get settingsProvidersTemplate => 'Шаблон';

  @override
  String get settingsProvidersTemplateQwen => 'Qwen audio';

  @override
  String get settingsProvidersTemplateQwenInternational =>
      'Qwen audio (международный)';

  @override
  String get settingsProvidersTemplateOther => 'Другой';

  @override
  String get settingsProvidersId => 'ID';

  @override
  String get settingsProvidersIdRequired => 'Укажите ID провайдера.';

  @override
  String get settingsProvidersIdFixed =>
      'ID провайдера — это ключ в конфигурации, его нельзя изменить.';

  @override
  String get settingsProvidersUrl => 'URL';

  @override
  String get settingsProvidersApiKey => 'Ключ API';

  @override
  String get settingsProvidersApiKeyHint =>
      'Имя секретной записи, в которой хранится ключ; значение ключа никогда не записывается в конфигурацию.';

  @override
  String get settingsProvidersModel => 'Realtime-модель';

  @override
  String get settingsModelVoice => 'Голос';

  @override
  String get settingsProvidersRegion => 'Регион';

  @override
  String get settingsProvidersWorkspaceId => 'Workspace ID';

  @override
  String get settingsProvidersOtherSettings => 'Прочие настройки (JSON)';

  @override
  String get settingsProvidersOtherHint =>
      'JSON-объект, объединяемый с этим провайдером. Некорректный JSON не применяется.';

  @override
  String settingsProvidersOtherInvalid(String message) {
    return 'Некорректный JSON: $message';
  }

  @override
  String get settingsProvidersOtherNotObject =>
      'Значение должно быть JSON-объектом.';

  @override
  String get settingsProvidersSave => 'Сохранить';

  @override
  String get settingsProvidersSaved => 'Настройки провайдера применены.';

  @override
  String get settingsProvidersEmpty =>
      'Провайдеры не настроены. Добавьте провайдера.';

  @override
  String get settingsProvidersEnabled => 'Включён';

  @override
  String get settingsMcpTitle => 'MCP-серверы';

  @override
  String get settingsMcpHelp =>
      'MCP-серверы предоставляют приложению дополнительные инструменты по протоколу MCP. Можно использовать инструменты сервера AIUI или управлять отдельными серверами. Управление серверами появится в следующей версии.';

  @override
  String get settingsMcpUseAiui => 'Использовать MCP с сервера AIUI';

  @override
  String get settingsMcpNoServerHint =>
      'Подключитесь к серверу AIUI, чтобы использовать его инструменты MCP.';

  @override
  String get settingsMcpEmpty => 'MCP-серверы не настроены.';

  @override
  String get settingsMcpAddServer => 'Добавить MCP-сервер';

  @override
  String get settingsMcpComingSoon =>
      'Управление отдельными MCP-серверами появится в следующей версии.';

  @override
  String get settingsMcpSaved => 'Настройки MCP применены.';

  @override
  String get settingsServerConfigTitle => 'Конфигурация сервера';

  @override
  String get settingsServerConfigHelpTitle => 'О конфигурации сервера';

  @override
  String get settingsServerConfigHelpBody =>
      'Здесь показана конфигурация, сохранённая на сервере аккаунта: серверный граф и связанные настройки. Пока это заглушка; редактирование появится в следующей версии. Конфигурация синхронизируется автоматически при запуске и при первом подключении.';

  @override
  String get settingsServerConfigPlaceholder =>
      'Редактирование конфигурации сервера появится в следующей версии.';

  @override
  String get settingsServerConfigNotConnected =>
      'Подключитесь к серверу, чтобы настроить его.';

  @override
  String get settingsServerConfigEdit => 'Изменить конфигурацию сервера';

  @override
  String get serverConfigMcpSection => 'Внешние MCP-серверы';

  @override
  String get serverConfigMcpSectionHelp =>
      'Это собственные MCP-серверы вашей учётной записи, хранящиеся на сервере AIUI. Добавляйте или удаляйте их здесь и загружайте настройки, чтобы применить изменения.';

  @override
  String get serverConfigMcpAddress => 'Адрес';

  @override
  String get serverConfigMcpAddressHint => 'https://host[:port][/path]';

  @override
  String get serverConfigMcpAddressInvalid => 'Введите корректный URL http(s)';

  @override
  String get serverConfigMcpToken => 'Токен';

  @override
  String get serverConfigMcpTokenHint =>
      'Оставьте «...» как есть, чтобы сохранить текущий секрет';

  @override
  String get serverConfigMcpTimeout => 'Тайм-аут (с)';

  @override
  String get serverConfigMcpTimeoutHint => 'секунды, необязательно';

  @override
  String get serverConfigMcpTimeoutInvalid =>
      'Введите целое число секунд (1–3600)';

  @override
  String get serverConfigMcpRemove => 'Удалить';

  @override
  String get serverConfigMcpAdd => 'Добавить сервер';

  @override
  String get serverConfigMcpEmpty => 'Внешних MCP-серверов нет.';

  @override
  String get serverConfigUpload => 'Обновить настройки сервера';

  @override
  String get serverConfigReset => 'Сбросить настройки сервера к умолчанию';

  @override
  String get serverConfigUploaded => 'Конфигурация сервера сохранена.';

  @override
  String get settingsStoreOnServer => 'Сохранить настройки на сервере';

  @override
  String get settingsStoreOnServerHint =>
      'Все настройки сохраняются на сервере и могут быть загружены позже.';

  @override
  String get settingsRestoreFromServer => 'Восстановить настройки с сервера';

  @override
  String get settingsRestoreConfirmTitle => 'Восстановить настройки с сервера?';

  @override
  String get settingsRestoreConfirmBody =>
      'Текущие настройки на этом устройстве будут заменены копией, сохранённой на сервере.';

  @override
  String get settingsRestoreConfirmApply => 'Восстановить';

  @override
  String get settingsStoredOnServer => 'Настройки сохранены на сервере.';

  @override
  String get settingsStoreFailed =>
      'Не удалось сохранить настройки на сервере.';

  @override
  String get settingsRestoredFromServer => 'Настройки восстановлены с сервера.';

  @override
  String get settingsRestoreFailed =>
      'Не удалось восстановить настройки с сервера.';

  @override
  String get settingsRestoreNoFile => 'На сервере нет сохранённых настроек.';

  @override
  String get settingsLoadFromServerTitle => 'Загрузить настройки с сервера?';

  @override
  String get settingsLoadFromServerBody =>
      'Для этой учётной записи найдены настройки на сервере. Заменить текущие настройки ими?';

  @override
  String get settingsLoadFromServerApply => 'Загрузить настройки';

  @override
  String get settingsLoadFromServerNewerTimestampTitle =>
      'Загрузить более свежие настройки с сервера?';

  @override
  String get settingsLoadFromServerNewerTimestampBody =>
      'Копия на сервере новее по времени, но имеет ту же версию, что и на этом устройстве. Заменить текущие настройки ею?';

  @override
  String get configSyncConflictTitle =>
      'Конфигурация изменена на другом устройстве';

  @override
  String get configSyncConflictBody =>
      'Другое устройство изменило эту конфигурацию (например, вы изменили настройки на другом устройстве).';

  @override
  String get configSyncConflictTakeServer => 'Взять с сервера';

  @override
  String get configSyncConflictReplaceServer => 'Заменить копию на сервере';

  @override
  String get settingsStoreOverwriteTitle =>
      'Перезаписать более новые настройки на сервере?';

  @override
  String get settingsStoreOverwriteBody =>
      'Другое устройство уже сохранило на сервере ту же или более новую версию настроек. Всё равно перезаписать копию на сервере?';

  @override
  String get settingsStoreOverwriteProceed => 'Перезаписать';

  @override
  String get settingsRestoreStatusNewer =>
      'Копия на сервере новее, чем настройки на этом устройстве.';

  @override
  String get settingsRestoreStatusSameRevisionNewer =>
      'Копия на сервере новее по времени, но имеет ту же версию, что и на этом устройстве.';

  @override
  String get settingsRestoreStatusNotNewer =>
      'Копия на сервере не новее настроек на этом устройстве.';

  @override
  String get serverConfigResetDone =>
      'Конфигурация сервера сброшена к умолчанию.';

  @override
  String get serverConfigResetConfirmTitle => 'Сбросить конфигурацию сервера?';

  @override
  String get serverConfigResetConfirmBody =>
      'Это удалит конфигурацию, хранящуюся на сервере, и восстановит настройки по умолчанию.';

  @override
  String get serverConfigResetConfirmCancel => 'Отмена';

  @override
  String get serverConfigResetConfirmApply => 'Сбросить';

  @override
  String get serverConfigUploadFailed =>
      'Не удалось сохранить конфигурацию сервера.';

  @override
  String get serverConfigModelSettings => 'Настройки моделей';

  @override
  String get serverConfigModelSettingsHelp =>
      'Задайте голос серверной модели. Оставьте поле пустым, чтобы использовать голос сервера по умолчанию.';

  @override
  String get serverConfigTemplatesSection => 'Шаблоны графа';

  @override
  String get serverConfigTemplatesSectionHelp =>
      'Пресеты оператора, которые одним действием переключают серверный граф (модель, кодексы, инструменты). Выбор шаблона перезаписывает эти разделы на сервере; остальные настройки не меняются.';

  @override
  String get serverConfigTemplateLabel => 'Шаблон';

  @override
  String get serverConfigTemplateEmpty =>
      'На этом сервере нет доступных шаблонов графа.';

  @override
  String get serverConfigTemplateLoadFailed =>
      'Не удалось загрузить шаблоны графа.';

  @override
  String get serverConfigTemplateSelect => 'Выбрать этот шаблон';

  @override
  String get serverConfigTemplateConfirmTitle => 'Применить этот шаблон графа?';

  @override
  String get serverConfigTemplateConfirmBody =>
      'Это перезапишет часть конфигурации сервера (например, граф, кодексы, инструменты или MCP-серверы) содержимым шаблона. Остальные настройки не изменятся.';

  @override
  String get serverConfigTemplateConfirmCancel => 'Отмена';

  @override
  String get serverConfigTemplateConfirmApply => 'Применить';

  @override
  String get serverConfigTemplateDone => 'Шаблон графа применён.';

  @override
  String get serverConfigConflictTitle => 'Настройки изменены в обоих местах';

  @override
  String get serverConfigConflictBody =>
      'Настройки на этом устройстве и на сервере были изменены. Какие из них сохранить?';

  @override
  String get serverConfigConflictUseDevice =>
      'Использовать настройки этого устройства';

  @override
  String get serverConfigConflictUseServer => 'Использовать настройки сервера';

  @override
  String get serverConfigConflictHelpTitle => 'Об этом конфликте';

  @override
  String serverConfigConflictHelpBody(
    String deviceRevision,
    String serverRevision,
  ) {
    return 'Устройство последний раз синхронизировалось с ревизией $deviceRevision; на сервере ревизия $serverRevision. «Использовать настройки этого устройства» загрузит конфигурацию устройства и заменит серверную. «Использовать настройки сервера» заменит конфигурацию устройства серверной и отбросит локальные изменения.';
  }

  @override
  String get serverConfigConflictNoRevision => 'ещё не синхронизировано';

  @override
  String get settingsHelpSetMode => 'О режиме работы';

  @override
  String get settingsHelpProviders => 'О провайдерах и ИИ-моделях';

  @override
  String get settingsHelpMcp => 'О MCP-серверах';

  @override
  String get settingsHelpAccount => 'О разделе аккаунта';

  @override
  String get settingsHelpAccountBody =>
      'Раздел управляет ключом восстановления и серверным аккаунтом: регистрация, вход, получение серверного токена и показ ключа, сохранённого на этом устройстве. Аккаунт основан только на ключе восстановления; без сервера приложение работает локально.';

  @override
  String get settingsHelpAppearance => 'Об оформлении и языке';

  @override
  String get settingsHelpAppearanceBody =>
      'Выберите набор темы, светлый или тёмный режим, плотность и язык, а также ширину и порог рабочей области. Изменения применяются сразу и видны вживую; недопустимое значение сохраняет последнюю рабочую конфигурацию.';

  @override
  String get settingsHelpServer => 'О настройках сервера';

  @override
  String get settingsHelpServerBody =>
      'Адрес сервера — где запущен ваш совместимый с aiui сервер; если он пуст, используется адрес страницы. «Зарегистрироваться» связывает ключ восстановления с аккаунтом на этом сервере, а «Получить токен» или «Обновить токен» получают токен аккаунта для серверных панелей. Токен не сохраняется.';

  @override
  String get settingsHelpDanger => 'Об опасной зоне';

  @override
  String get settingsHelpDangerBody =>
      'Действие удаляет всё, что сохранено на этом устройстве: конфигурацию, ключ восстановления, серверную сессию и все локальные данные. Отменить это нельзя. Если они могут понадобиться, сначала сохраните конфигурацию или запишите ключ восстановления.';

  @override
  String get settingsChangesApplied => 'Изменения оформления применены.';

  @override
  String settingsChangeNotStored(String message) {
    return 'Изменение не сохранено: $message';
  }

  @override
  String settingsUnsupportedLocale(String locale) {
    return 'Выбранный язык «$locale» недоступен; показан резервный язык.';
  }

  @override
  String get settingsInvalidAppearance =>
      'Черновик оформления неверен; действует последнее рабочее оформление.';

  @override
  String get mcpTitle => 'Серверы MCP';

  @override
  String get mcpConfigUnavailable =>
      'Конфигурация недоступна, поэтому серверы MCP нельзя редактировать.';

  @override
  String get mcpNoServers =>
      'Серверы MCP не настроены. Добавьте сервер в tools.mcp.servers в дереве настроек, затем одобрите его здесь.';

  @override
  String get mcpAllTools => 'Все инструменты';

  @override
  String mcpAllowedList(String list) {
    return 'Разрешено: $list';
  }

  @override
  String get mcpUseServer => 'Использовать этот сервер';

  @override
  String get mcpUseServerHint =>
      'Отключённые серверы не подключаются, и их инструменты не предлагаются модели.';

  @override
  String get mcpApproved => 'Одобрен';

  @override
  String get mcpApprovedHint => 'Пользователь одобрил этот сервер.';

  @override
  String get mcpNotApprovedHint =>
      'Не одобрен. Новый или импортированный сервер остаётся неактивным до вашего одобрения.';

  @override
  String get mcpEditAllowedTools => 'Изменить разрешённые инструменты…';

  @override
  String mcpAllowedToolsTitle(String serverId) {
    return 'Разрешённые инструменты — $serverId';
  }

  @override
  String get mcpAllowedToolsHint =>
      'Имена удалённых инструментов через запятую или перевод строки. Пустой список загружает все инструменты сервера.';

  @override
  String mcpChangeNotStored(String message) {
    return 'Изменение не сохранено: $message';
  }

  @override
  String get chatDemoTitle => 'демо-чат aiui';

  @override
  String get chatNoMessages => 'Сообщений пока нет';

  @override
  String get chatAttach => 'Прикрепить файл';

  @override
  String get chatTypeMessage => 'Введите сообщение';

  @override
  String get chatStopAnswer => 'Остановить текущий ответ';

  @override
  String get chatChangeCodex => 'Сменить кодекс';

  @override
  String get chatCodexSwitched => 'Кодекс переключён.';

  @override
  String get chatCodexSwitchFailed => 'Не удалось переключить кодекс.';

  @override
  String get chatCodexServerOnly =>
      'Смена кодекса доступна только при подключении к серверу.';

  @override
  String get chatStartVoice => 'Начать голосовой ввод';

  @override
  String get chatStopVoice => 'Остановить голосовой ввод';

  @override
  String get chatListening => 'Слушаю';

  @override
  String get chatRecording => 'Запись';

  @override
  String get chatStartingMicrophone => 'Запуск микрофона…';

  @override
  String get chatMicrophoneOff => 'Микрофон выключен';

  @override
  String get chatMicrophoneUnavailable => 'Микрофон недоступен';

  @override
  String get chatSend => 'Отправить';

  @override
  String get chatConfirmationRequired => 'Требуется подтверждение';

  @override
  String chatAttachment(String name) {
    return 'Вложение: $name';
  }

  @override
  String chatStagedAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Подготовлено вложений: $count',
      one: 'Подготовлено 1 вложение',
      zero: 'Нет подготовленных вложений',
    );
    return '$_temp0';
  }

  @override
  String get chatStreaming => 'поток…';

  @override
  String get chatCancelled => 'отменено';

  @override
  String chatTranscript(String text) {
    return 'Транскрипт: $text';
  }

  @override
  String chatTranscriptPartial(String text) {
    return 'Транскрипт (частично): $text';
  }

  @override
  String chatToolStatus(String tool, String state) {
    return '$tool: $state';
  }

  @override
  String chatTask(String tool, String state) {
    return 'Задача $tool: $state';
  }

  @override
  String chatTaskNoTool(String state) {
    return 'Задача: $state';
  }

  @override
  String chatConfirmation(String tool) {
    return 'Подтверждение: $tool';
  }

  @override
  String get chatAnswered => 'ответ получен';

  @override
  String get chatNote => 'Заметка';

  @override
  String get chatSessionError => 'Ошибка сеанса';

  @override
  String chatErrorCode(String code) {
    return 'Код ошибки: $code';
  }

  @override
  String get stateRunning => 'выполняется';

  @override
  String get stateComplete => 'завершено';

  @override
  String get stateError => 'ошибка';

  @override
  String get statePending => 'ожидание';

  @override
  String get stateStarted => 'запущено';

  @override
  String get stateProgress => 'в процессе';

  @override
  String get stateCompleted => 'завершено';

  @override
  String get stateFailed => 'сбой';

  @override
  String get stateCancelled => 'отменено';

  @override
  String demoAnswer(String text) {
    return 'Демо-ответ: $text';
  }

  @override
  String get demoAnswerEmpty => 'Демо-ответ';

  @override
  String demoAttachmentReceived(int bytes) {
    final intl.NumberFormat bytesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String bytesString = bytesNumberFormat.format(bytes);

    return 'Получено байт: $bytesString';
  }

  @override
  String get demoConfirmationAnswered => 'подтверждение получено';

  @override
  String get demoSearchedWeb => 'поиск в интернете';

  @override
  String get demoPreparedUser => 'Пожалуйста, запомни моё имя.';

  @override
  String get demoPreparedAssistant => 'Конечно — я запомню его.';

  @override
  String get demoPreparedTranscript => 'Запомни моё имя.';

  @override
  String get demoAttachmentText =>
      'Подготовленное демо-вложение (системного диалога файлов пока нет).';

  @override
  String get a11yUserMessage => 'Ваше сообщение';

  @override
  String get a11yAssistantMessage => 'Сообщение ассистента';

  @override
  String get a11yToolStatus => 'Состояние инструмента';

  @override
  String get a11yErrorMessage => 'Сообщение об ошибке';

  @override
  String get uiContentUnavailable => 'Этот экран недоступен.';

  @override
  String get uiContentNotWidget =>
      'Построитель экрана вернул неподдерживаемый тип содержимого.';

  @override
  String get uiContentBuilderFailed => 'Не удалось построить экран.';

  @override
  String get chatSecondaryPanelTitle => 'Сведения о диалоге';

  @override
  String chatMessageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Сообщений: $count',
      one: '1 сообщение',
      zero: 'Нет сообщений',
    );
    return '$_temp0';
  }

  @override
  String chatPendingConfirmations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ожидающих подтверждений: $count',
      one: '1 ожидающее подтверждение',
      zero: 'Нет ожидающих подтверждений',
    );
    return '$_temp0';
  }

  @override
  String get exportLabelConfiguration => 'Конфигурация';

  @override
  String get exportLabelSecretStripped => 'Копия конфигурации без секретов';

  @override
  String storedConfigurationLine(String state) {
    return 'Сохранённая конфигурация: $state.';
  }

  @override
  String settingsContrastWarning(String roles) {
    return 'Низкий контраст текста в ролях палитры: $roles.';
  }

  @override
  String get voiceModelDisconnected => 'Модель не подключена';

  @override
  String get voiceModelConnecting => 'Подключение к модели…';

  @override
  String get voiceModelConnected => 'Модель подключена';

  @override
  String get voiceModelError => 'Ошибка подключения к модели';

  @override
  String get chatHangUp => 'Завершить голосовой сеанс';

  @override
  String get chatReconnect => 'Подключить';

  @override
  String get headerLowBalance => 'Низкий баланс';

  @override
  String get headerBalanceEmpty => 'Баланс пуст';

  @override
  String chatHeard(String text) {
    return 'Услышано: $text';
  }

  @override
  String get a11yAudioSpectrum => 'Спектр живого звука';

  @override
  String get a11yAudioWaveform => 'Форма волны микрофона';

  @override
  String a11yVoiceConnection(String status) {
    return 'Соединение с моделью: $status';
  }

  @override
  String get voiceModelEvents => 'События модели';

  @override
  String get voiceModelEventsEmpty => 'Ожидание событий модели…';

  @override
  String get voiceModelEventsCopyAll => 'Копировать всё';

  @override
  String get voiceModelEventsFilterHint =>
      'Фильтр: слово, +слово, -слово, \"два слова\"';

  @override
  String get voiceModelEventsFilterTooltip =>
      'Токены через пробел. слово или +слово показывает записи с ним; -слово скрывает их. Кавычки сохраняют пробелы; регистр не важен.';

  @override
  String get voiceModelEventsWordWrap => 'Перенос слов';

  @override
  String get voiceModelEventsWordWrapTooltip =>
      'Переносить длинные строки лога внутри строки';

  @override
  String get voiceModelEventsTruncate => 'Сокращать длинные сообщения';

  @override
  String get voiceModelEventsTruncateTooltip =>
      'Сокращать длинные данные в логе. Аудио всегда скрыто.';

  @override
  String get voiceModelEventsResizeTooltip =>
      'Перетащите, чтобы изменить высоту лога';

  @override
  String get voiceModelUsageTooltip =>
      'Накопленное использование модели за сессию';

  @override
  String voiceModelUsage(String value) {
    return 'Использование модели: $value';
  }

  @override
  String get panelRecording => 'Запись';

  @override
  String get panelTurnTokens => 'Токены хода';

  @override
  String get panelTotalTokens => 'Всего токенов';

  @override
  String get panelServer => 'aiui.services';

  @override
  String get panelMcp => 'MCP-серверы';

  @override
  String get panelServerSetup => 'Настройка сервера';

  @override
  String get mcpStatusNotConnected =>
      'Подключитесь к серверу, чтобы увидеть состояние MCP.';

  @override
  String get mcpStatusEmpty => 'Нет MCP-серверов.';

  @override
  String get mcpStatusError => 'Не удалось загрузить состояние MCP.';

  @override
  String get mcpStatusRetry => 'Повторить';

  @override
  String get mcpStatusDetails => 'Подробности';

  @override
  String get mcpStatusDetailsTitle => 'Ошибка MCP-сервера';

  @override
  String get mcpStatusLoading => 'Загрузка…';

  @override
  String get mcpOriginLocal => 'локальный';

  @override
  String get mcpOriginServer => 'сервер';

  @override
  String get panelRecoveryKey => 'Ключ восстановления';

  @override
  String get panelChat => 'Диалог';

  @override
  String get panelDebug => 'Отладка';

  @override
  String panelHide(String title) {
    return 'Скрыть $title';
  }

  @override
  String panelShow(String title) {
    return 'Показать $title';
  }

  @override
  String panelDrag(String title) {
    return 'Перетащите, чтобы изменить порядок: $title';
  }

  @override
  String panelResize(String title) {
    return 'Перетащите, чтобы изменить высоту: $title';
  }

  @override
  String tokensInputCount(String count) {
    return 'Ввод: $count';
  }

  @override
  String tokensOutputCount(String count) {
    return 'Вывод: $count';
  }

  @override
  String tokensInputTextCount(String count) {
    return 'Текст ввода: $count';
  }

  @override
  String tokensOutputTextCount(String count) {
    return 'Текст вывода: $count';
  }

  @override
  String tokensInputAudioCount(String count) {
    return 'Аудио ввода: $count';
  }

  @override
  String tokensOutputAudioCount(String count) {
    return 'Аудио вывода: $count';
  }

  @override
  String get tokensNoUsage => 'Использование токенов пока не поступало';

  @override
  String get tokensTurnHint => 'Токены, израсходованные в этом ходе';

  @override
  String serverBalance(String value) {
    return 'Баланс: $value';
  }

  @override
  String serverSpend(String value) {
    return 'Расход: $value';
  }

  @override
  String get serverBalanceUnavailable => 'Баланс недоступен';

  @override
  String get serverBalanceHint =>
      'Баланс и расход предоставляет сервер aiui.services.';

  @override
  String get serverRefresh => 'Обновить';

  @override
  String serverIdentity(String name) {
    return 'Сервер: $name';
  }

  @override
  String serverIdentityVersion(String name, String version) {
    return 'Сервер: $name · $version';
  }

  @override
  String serverAccountStatus(String status) {
    return 'Статус: $status';
  }

  @override
  String get serverNoApiKey => 'Нет API-ключа';

  @override
  String get serverNoApiKeyHint =>
      'Укажите AIUI_SERVER_API_TOKEN (или debug-секрет), чтобы загрузить аккаунт сервера.';

  @override
  String get serverRegisterPrompt => 'Не зарегистрирован на сервере.';

  @override
  String get serverRegisterAction => 'Зарегистрироваться';

  @override
  String get serverAccountError =>
      'Ошибка учётной записи. Повторите попытку в настройках.';

  @override
  String get serverNotConfigured => 'Нет подключения к aiui.services';

  @override
  String get serverNotConfiguredHint =>
      'Данные аккаунта появятся, когда приложение работает с сервером aiui.services.';

  @override
  String get serverSetupMessage => 'Сервер не настроен.';

  @override
  String get serverSetupAction => 'Настроить';

  @override
  String get serverSettingsTitle => 'Настройки сервера';

  @override
  String get serverSettingsAddress => 'Адрес сервера';

  @override
  String get serverSettingsToken => 'Токен';

  @override
  String get serverSettingsNoToken => 'Нет токена';

  @override
  String get serverSettingsRefreshToken => 'Обновить токен';

  @override
  String get serverSettingsGetToken => 'Получить токен';

  @override
  String get serverOpenSettings => 'Открыть настройки сервера';

  @override
  String get serverLoading => 'Загрузка данных сервера…';

  @override
  String get serverErrorNetwork => 'Сервер недоступен';

  @override
  String get serverErrorUnauthorized =>
      'Недействительный или истёкший API-ключ';

  @override
  String get serverErrorServer => 'Ошибка сервера';

  @override
  String get serverErrorProtocol => 'Неожиданный ответ сервера';

  @override
  String serverErrorDetail(String code, String message) {
    return '$code: $message';
  }

  @override
  String serverRecentSpend(String value) {
    return 'Недавний расход: $value';
  }

  @override
  String serverLedgerSummary(String count) {
    return 'Записей в истории: $count';
  }

  @override
  String serverLedgerLatest(String kind, String amount) {
    return 'Последняя операция $kind: $amount';
  }

  @override
  String get serverLedgerUnavailable => 'История расходов недоступна';

  @override
  String get serverDevicesTitle => 'Подключенные xiaozhi устройства';

  @override
  String get serverAuthorizeTitle => 'Авторизация xiaozhi устройства…';

  @override
  String get serverAuthorizeCodeLabel => 'Код';

  @override
  String get serverAuthorizeCodeHint => '123456';

  @override
  String get serverAuthorizeMacLabel => 'MAC';

  @override
  String get serverAuthorizeMacHint => 'xx:xx:xx:xx:xx:xx';

  @override
  String get serverAuthorizeCodeAction => 'Авторизовать по коду';

  @override
  String get serverAuthorizeMacAction => 'Авторизовать по MAC';

  @override
  String get serverAuthorizeInvalidCode => 'Введите шестизначный код.';

  @override
  String get serverAuthorizeInvalidMac =>
      'Введите MAC-адрес в формате xx:xx:xx:xx:xx:xx.';

  @override
  String get serverAuthorizeInvalidInput => 'Неверный код или MAC';

  @override
  String get serverAuthorizeNotFound => 'Запрос от этого устройства не получен';

  @override
  String get serverAuthorizeSuccess => 'Устройство авторизовано.';

  @override
  String get serverAuthorizeTokenExpired => 'Сеанс истёк — войдите заново.';

  @override
  String get serverDevicesEmpty => 'Нет подключенных устройств.';

  @override
  String get serverDevicesNever => 'никогда';

  @override
  String serverDevicesLastSeen(String time) {
    return 'Последняя активность: $time';
  }

  @override
  String get serverDevicesRefresh => 'Обновить';

  @override
  String get serverDevicesConnectLog => 'Просмотр лога подключений';

  @override
  String get serverConnectLogTitle => 'Лог подключений';

  @override
  String get serverConnectLogEmpty => 'Пока нет попыток подключения.';

  @override
  String get serverConnectLogVoiceRecognized => 'Голос распознан';

  @override
  String get serverConnectLogNoVoices => 'Голос не распознан';

  @override
  String get serverConnectLogWakeWordNoMatch => 'Вейк-слово не распознано';

  @override
  String get serverConnectLogWakeWordRecognized => 'Вейк-слово распознано';

  @override
  String get serverConnectLogDetectionDisabled => 'Распознавание отключено';

  @override
  String get serverConnectLogSttFailed => 'Ошибка распознавания речи';

  @override
  String get serverConnectLogTranscript => 'Распознанный текст';

  @override
  String serverConnectLogRouted(String account) {
    return 'Направлен на $account';
  }

  @override
  String get serverConnectLogDropped => 'Отклонено';

  @override
  String get serverConnectLogCheckedAccounts => 'Проверенные аккаунты';

  @override
  String get serverDeviceTokens => 'использовано токенов';

  @override
  String get serverDevicesNoServerTitle => 'Сервер не подключен';

  @override
  String get serverDevicesNoServerHint =>
      'Подключитесь к серверу и войдите, чтобы управлять xiaozhi устройствами.';

  @override
  String get serverDeviceRemoveAction => 'Удалить';

  @override
  String get serverDeviceRemoveTitle => 'Удалить устройство?';

  @override
  String serverDeviceRemoveConfirm(String mac) {
    return 'Удалить xiaozhi устройство $mac? Токен доступа устройства будет аннулирован.';
  }

  @override
  String get serverDeviceSharedBadge => 'Расшарено с вами';

  @override
  String get serverDeviceSharedHint =>
      'Не ваше устройство — расшарено другим аккаунтом.';

  @override
  String get serverDeviceDetachAction => 'Открепить';

  @override
  String get serverDeviceDetachTitle => 'Открепить расшаренное устройство?';

  @override
  String get serverDeviceDetachConfirm =>
      'Это удалит устройство из вашего аккаунта.';

  @override
  String get serverMusicTitle => 'Загруженные записи';

  @override
  String get serverMusicUpload => 'Загрузить записи';

  @override
  String get serverMusicSelectFiles => 'Выбрать файлы';

  @override
  String get serverMusicSelectFolder => 'Выбрать папку';

  @override
  String serverMusicUploaded(int count) {
    return 'Загружено записей: $count';
  }

  @override
  String serverMusicUploadProgress(int done, int total) {
    return 'Загрузка $done из $total';
  }

  @override
  String get serverMusicEmpty => 'Записи ещё не загружены.';

  @override
  String get serverMusicDeleteTitle => 'Удалить запись?';

  @override
  String get serverMusicDeleteAction => 'Удалить';

  @override
  String get accountStartTitle => 'Настройка аккаунта';

  @override
  String get accountStartNewDeviceMessage =>
      'aiui может использовать внешние сервисы: нейросети и MCP-серверы. Для этого нужны электронный ключ восстановления и аккаунт на сервере. Есть также режим офлайн — вся обработка идёт локально на этом устройстве; он подходит опытным пользователям.';

  @override
  String get accountStartNewUser => 'Новый пользователь';

  @override
  String get accountStartEnterKey => 'Существующий пользователь: ввести ключ';

  @override
  String get accountStartLoadConfig => 'Загрузить конфигурацию из файла…';

  @override
  String get accountStartLoadConfigPrefix =>
      'Если у вас уже есть сохранённый файл конфигурации, ';

  @override
  String get accountStartLoadConfigLink => 'загрузите его';

  @override
  String get accountStartLoadConfigSuffix => '.';

  @override
  String get accountStartReuseEmailNote =>
      'Если вы уже регистрировались на сервере, но не сохранили ключ восстановления, выберите «Новый пользователь» и укажите тот же e-mail.';

  @override
  String get accountCopy => 'Копировать';

  @override
  String get accountCopied => 'Скопировано в буфер обмена.';

  @override
  String get accountCopyUnavailable =>
      'Копирование здесь недоступно — выделите слова и скопируйте их вручную.';

  @override
  String get accountDone => 'Готово';

  @override
  String get accountWorking => 'Выполняется…';

  @override
  String get accountKeySaved =>
      'Ключ восстановления сохранён на этом устройстве.';

  @override
  String get accountKeySaveFailed =>
      'Не удалось сохранить ключ восстановления.';

  @override
  String get accountRetry => 'Повторить';

  @override
  String get accountNoKeyPanel =>
      'Создайте ключ, чтобы сохранять настройки, регистрироваться на сервере и переносить данные.';

  @override
  String get accountCreateKeyNow => 'Создать ключ';

  @override
  String get accountNewUserTitle => 'Новый ключ восстановления';

  @override
  String get accountNewUserIntro =>
      'Для этого устройства создан новый ключ восстановления. Это единственный способ восстановить аккаунт и данные.';

  @override
  String get accountNewUserWarning =>
      'Запишите эти 12 слов и храните их в безопасном месте. Любой, у кого они есть, получит доступ к аккаунту. Позже их можно посмотреть в настройках.';

  @override
  String get accountNewUserViewNow => 'Показать сейчас';

  @override
  String get accountNewUserHide => 'Скрыть';

  @override
  String get accountNewUserNotSavedWarning =>
      'Ключ восстановления не сохранён. Если закрыть окно, не записав слова, ключ будет потерян.';

  @override
  String get accountNewUserRegisterPrompt =>
      'Можно зарегистрировать аккаунт на сервере сейчас или позже. Регистрация необязательна.';

  @override
  String get accountNewUserRegisterButton => 'Ввести e-mail для регистрации…';

  @override
  String get accountNewUserSkip => 'Продолжить без регистрации';

  @override
  String get accountNoServerTitle => 'Нет подключения к серверу';

  @override
  String get accountNoServerMessage =>
      'Вы создали новый ключ восстановления и локальную конфигурацию на этом устройстве, но не подключены ни к одному серверу. Без aiui-совместимого сервера приложение не сможет работать. Подключить сервер можно позже в настройках.';

  @override
  String get accountNoServerExternal =>
      'Либо вы можете настроить собственные внешние нейросети и MCP-серверы.';

  @override
  String get accountConfigureServerNow => 'Настроить сервер сейчас';

  @override
  String get accountOkClose => 'ОК, закрыть это окно';

  @override
  String get accountRecoveryEntryTitle => 'Ввод ключа восстановления';

  @override
  String get accountRecoveryEntryHint => 'Введите 12 слов по порядку.';

  @override
  String get accountRecoveryEntryInvalidWord => 'Неизвестное слово';

  @override
  String get accountRecoveryEntryChecksumInvalid =>
      'Из этих слов нельзя составить действительный ключ. Проверьте порядок и написание.';

  @override
  String get accountRecoveryEntryIncomplete => 'Введите все 12 слов.';

  @override
  String get accountRecoveryEntryHasAccount => 'У меня есть аккаунт на сервере';

  @override
  String get accountRecoveryEntryContinue => 'Продолжить';

  @override
  String get accountRecoveryEntryChecking => 'Проверка аккаунта на сервере…';

  @override
  String get accountRecoveryEntryUnknownKey =>
      'Сервер не знает этот ключ восстановления. Его можно зарегистрировать как нового пользователя.';

  @override
  String accountRecoveryEntryWordHint(int number) {
    return 'Слово $number';
  }

  @override
  String get accountRegisterTitle => 'Регистрация на сервере';

  @override
  String get accountRegisterExplanation =>
      'Введите e-mail, чтобы зарегистрировать этот ключ восстановления на сервере. Это можно сделать и позже.';

  @override
  String get accountRegisterEmailLabel => 'E-mail';

  @override
  String get accountRegisterEmailRequired => 'Введите адрес e-mail.';

  @override
  String get accountRegisterEmailInvalid =>
      'Введите действительный адрес e-mail.';

  @override
  String get accountRegisterSubmit => 'Зарегистрировать';

  @override
  String get accountAuthActive => 'Вход на сервер выполнен.';

  @override
  String get accountAuthEmailSent =>
      'Проверьте почту, чтобы подтвердить регистрацию.';

  @override
  String get accountEmailSentTitle => 'Проверьте почту';

  @override
  String accountEmailSentBody(String email) {
    return 'Мы отправили письмо с подтверждением на адрес $email. Проверьте входящие и следуйте инструкциям из письма, чтобы завершить регистрацию.';
  }

  @override
  String get accountAuthRegistrationRequired =>
      'Для регистрации этого ключа требуется адрес e-mail.';

  @override
  String get accountConfirmedRegistration => 'Я подтвердил регистрацию';

  @override
  String get accountAuthConfirmRegistration =>
      'Этот ключ уже ожидает подтверждения. Проверьте почту.';

  @override
  String accountAuthConfirmRegistrationWait(int seconds) {
    return 'Этот ключ уже ожидает подтверждения. Повторите через $seconds с.';
  }

  @override
  String get accountAuthWaitToChangeEmail =>
      'Для этого ключа недавно был указан другой адрес e-mail. Повторите позже.';

  @override
  String accountAuthWaitToChangeEmailWait(int seconds) {
    return 'Для этого ключа недавно был указан другой адрес e-mail. Повторите через $seconds с.';
  }

  @override
  String get accountAuthInvalidSignature =>
      'Сервер отклонил подпись ключа восстановления.';

  @override
  String accountAuthRateLimited(int seconds) {
    return 'Слишком много запросов. Повторите через $seconds с.';
  }

  @override
  String get accountAuthRateLimitedNoWait =>
      'Слишком много запросов. Повторите позже.';

  @override
  String get accountAuthEmailKnown =>
      'Этот e-mail уже известен. Если он принадлежит вам, вместо регистрации введите ключ восстановления этого устройства.';

  @override
  String get accountAuthNonceInvalid =>
      'Срок проверочного задания истёк. Повторите.';

  @override
  String get accountAuthUnauthorized => 'Сервер отклонил запрос. Повторите.';

  @override
  String accountAuthNetwork(String address) {
    return 'Сервер $address недоступен. Проверьте подключение и попробуйте снова.';
  }

  @override
  String get accountAuthProtocol => 'Сервер вернул неожиданный ответ.';

  @override
  String accountAuthHttpError(int status) {
    return 'Сервер сообщил об ошибке (HTTP $status).';
  }

  @override
  String get accountAuthUnsupportedAlgorithm =>
      'Сервер не поддерживает ни один из алгоритмов подписи, доступных на этом устройстве.';

  @override
  String get accountAuthNoKey =>
      'На этом устройстве не настроен ключ восстановления.';

  @override
  String get accountAuthLimit => 'Достигнут лимит сервера. Повторите позже.';

  @override
  String accountAuthGeneric(String code) {
    return 'Запрос не выполнен ($code).';
  }

  @override
  String get accountAuthSuspended => 'Аккаунт приостановлен.';

  @override
  String get accountAuthDeleted => 'Аккаунт удалён.';

  @override
  String get accountStateUnconfigured => 'Нет ключа восстановления';

  @override
  String get accountStateUnregistered => 'Не зарегистрирован на сервере';

  @override
  String get accountStatePending => 'Ожидает подтверждения по e-mail';

  @override
  String get accountStateActive => 'Зарегистрирован';

  @override
  String get accountStateSuspended => 'Приостановлен';

  @override
  String get accountStateDeleted => 'Удалён';

  @override
  String get accountStateError => 'Ошибка';

  @override
  String get accountSettingsTitle => 'Аккаунт';

  @override
  String accountSettingsStateLabel(String state) {
    return 'Состояние аккаунта: $state';
  }

  @override
  String get accountSettingsNameLabel => 'Отображаемое имя';

  @override
  String get accountSettingsNameRequired => 'Введите отображаемое имя.';

  @override
  String get accountSettingsTimezoneLabel => 'Часовой пояс';

  @override
  String get accountSettingsTimezoneUnset => 'Не указан';

  @override
  String get accountSettingsLocationLabel => 'Местоположение';

  @override
  String get accountSettingsRegister => 'Регистрация на сервере';

  @override
  String get accountSettingsShowKey => 'Показать ключ восстановления';

  @override
  String get accountSettingsEnterKey => 'Ввести ключ восстановления';

  @override
  String get accountSettingsSignIn => 'Войти на сервер';

  @override
  String get accountReRegisterLink => 'Перерегистрировать с другим e-mail';

  @override
  String get accountReRegisterTitle => 'Перерегистрация с другим e-mail';

  @override
  String get accountReRegisterContinue => 'Я понимаю, продолжить';

  @override
  String get accountReRegisterWarningPrefix =>
      'Вы уже зарегистрированы на сервере. Повторная регистрация перенесёт ваш аккаунт в новый, но для этого нужно подтверждение переноса со старого аккаунта. Если у вас больше нет доступа к старому e-mail, перенос невозможен. В этом случае вы можете ';

  @override
  String get accountReRegisterWarningNewKey =>
      'создать новый ключ восстановления';

  @override
  String get accountReRegisterWarningSuffix =>
      ' и зарегистрироваться с новым аккаунтом.';

  @override
  String get accountSettingsShowKeyTitle => 'Ваш ключ восстановления';

  @override
  String get accountSettingsShowKeyWarning =>
      'Эти слова — единственный способ восстановить аккаунт. Никому их не показывайте.';

  @override
  String get accountSettingsShowKeyMissing =>
      'На этом устройстве не сохранён ключ восстановления.';

  @override
  String get accountSettingsShowKeyFailed =>
      'Не удалось прочитать сохранённый ключ восстановления.';

  @override
  String get settingsDangerZone => 'Опасная зона';

  @override
  String get settingsDeleteAll => 'Удалить все настройки с этого устройства';

  @override
  String get deleteAllTitle => 'Удалить все данные?';

  @override
  String get deleteAllWarning =>
      'Все данные будут удалены с этого устройства (настройки, ключи и всё остальное).';

  @override
  String get deleteAllNote =>
      'Вы можете сохранить конфигурационный файл. Если вы используете сервер, конфигурация будет сохранена там и восстановлена при вводе ключа.';

  @override
  String get deleteAllViewKey => 'Посмотреть ключ';

  @override
  String get deleteAllConfirm => 'Да, удалить всё';

  @override
  String deleteAllFailed(String message) {
    return 'Не удалось удалить часть данных: $message';
  }

  @override
  String get actionHelp => 'Помощь';

  @override
  String get helpRegisterTitle => 'О регистрации на сервере';

  @override
  String get helpRegisterBody =>
      'Регистрация на aiui-совместимом сервере связывает ваш ключ восстановления с аккаунтом, привязанным к e-mail. Аккаунт хранит баланс и позволяет сохранять настройки на сервере и восстанавливать их на другом устройстве, введя тот же ключ. Регистрация необязательна — без неё приложение работает локально.';

  @override
  String get helpRecoveryKeyTitle => 'О ключе восстановления';

  @override
  String get helpRecoveryKeyBody =>
      'Ключ восстановления — это фраза из 12 слов, которая идентифицирует ваш аккаунт на разных устройствах. Запишите её и храните в надёжном месте — это единственный способ восстановить аккаунт и данные, а любой, у кого есть ключ, может получить доступ к аккаунту.';

  @override
  String get helpNewUserTitle => 'О ключе восстановления';

  @override
  String get helpNoServerTitle => 'О серверах';

  @override
  String get helpNoServerBody =>
      'Приложение может подключаться к aiui-совместимому серверу для хранения настроек, регистрации аккаунта и синхронизации между устройствами. Без сервера приложение работает локально.';

  @override
  String get accountRegisterWarningPrefix =>
      'Если у вас уже есть аккаунт, не регистрируйте его снова — это отключит все другие устройства, и их данные будут потеряны. Вместо этого ';

  @override
  String get accountRegisterWarningSuffix => '.';

  @override
  String get accountAuthEmailKnownPrefix =>
      'Этот e-mail уже известен. Если он принадлежит вам, ';

  @override
  String get accountAuthEmailKnownSuffix => ' вместо регистрации.';

  @override
  String get accountEnterRecoveryKeyLink =>
      'введите ключ восстановления на этом устройстве';

  @override
  String get accountRegisterViewKeyPrefix => 'Вы можете ';

  @override
  String get accountRegisterViewKeyLink => 'посмотреть Ваш текущий ключ';

  @override
  String get accountRegisterViewKeySuffix => '.';

  @override
  String get settingsSoundTitle => 'Звук';

  @override
  String get settingsSoundSettings => 'Настройки звука';

  @override
  String get settingsPlaybackDevice => 'Устройство воспроизведения';

  @override
  String get settingsRecordingDevice => 'Устройство записи';

  @override
  String get settingsDefaultDevice => 'Устройство по умолчанию';

  @override
  String get settingsUnknownDevice => 'Неизвестное устройство';

  @override
  String get settingsTestSpeaker => 'Тест динамика';

  @override
  String get settingsTestMicrophone => 'Тест микрофона';

  @override
  String get settingsStopTestMicrophone => 'Остановить тест микрофона';

  @override
  String get settingsMicrophoneLevel => 'Уровень микрофона';

  @override
  String get settingsSoundTestFailed => 'Не удалось выполнить тест звука.';

  @override
  String get settingsSoundChangeFailed => 'Настройка звука не сохранена.';

  @override
  String get settingsNoDevices => 'Устройства не найдены';

  @override
  String get settingsSoundSecureContext =>
      'Для микрофона нужен защищённый контекст (HTTPS или localhost).';

  @override
  String get settingsSoundPermissionDenied =>
      'Доступ к микрофону запрещён. Разрешите его в браузере: замок в адресной строке → Настройки сайта → Микрофон → Разрешить.';

  @override
  String get settingsSoundRequestPermission => 'Запросить доступ к микрофону';

  @override
  String get recoveryQrShow => 'Показать QR-код';

  @override
  String get recoveryQrTitle => 'QR-код ключа восстановления';

  @override
  String get recoveryQrHint =>
      'Отсканируйте этот код на другом устройстве, чтобы ввести ключ восстановления.';

  @override
  String get recoveryQrScan => 'Сканировать QR-код';

  @override
  String get recoveryQrScanTitle => 'Сканирование ключа восстановления';

  @override
  String get recoveryQrScanHint =>
      'Наведите камеру на QR-код ключа восстановления.';

  @override
  String get recoveryQrInvalid =>
      'Этот QR-код не является действительным ключом восстановления.';

  @override
  String get recoveryQrCameraUnavailable => 'Камера недоступна.';

  @override
  String get recoveryQrPickImage => 'Выбрать изображение';

  @override
  String get recoveryQrWarning =>
      'Этот код секретный и даёт полный доступ к вашему аккаунту. Показывайте его только доверенному устройству.';

  @override
  String get panelFinishSetup => 'Завершите настройку';

  @override
  String get panelBalance => 'Пополнить баланс';

  @override
  String get finishSetupMessage =>
      'Завершите необходимую настройку, чтобы начать пользоваться приложением.';

  @override
  String get finishSetupRegister => 'Зарегистрироваться на сервере';

  @override
  String get finishSetupCheckStatus => 'Проверить статус регистрации';

  @override
  String get finishSetupRequestNewKey => 'Запросить новый ключ';

  @override
  String get finishSetupEmailSent => 'Письмо отправлено — проверьте почту.';

  @override
  String get finishSetupOtherEmailPrefix => 'Вы можете ';

  @override
  String get finishSetupOtherEmailLink => 'задать другой емейл';

  @override
  String get finishSetupOtherEmailSuffix => '.';

  @override
  String get finishSetupKeyCreatedTitle => 'Ключ создан';

  @override
  String get finishSetupKeyCreatedBody =>
      'Новый ключ восстановления создан и сохранён на этом устройстве.';

  @override
  String get finishSetupViewKeyPrefix => 'Вы можете ';

  @override
  String get finishSetupViewKeyLink => 'посмотреть ключ';

  @override
  String get finishSetupViewKeySuffix => '.';

  @override
  String get balancePanelEmpty =>
      'Баланс пуст. Пополните его, чтобы продолжить пользоваться сервером.';

  @override
  String get balancePanelLow =>
      'Баланс заканчивается. Пополните его, чтобы продолжить пользоваться сервером.';

  @override
  String get balanceTopUpAction => 'Пополнить';

  @override
  String get balanceTopUpDebugStub =>
      'Сейчас приложение в режиме отладки, свяжитесь с разработчиком.';

  @override
  String get settingsVadTitle => 'Голосовая активность (VAD)';

  @override
  String get settingsVadMinSpeech => 'Минимальная длительность речи (мс)';

  @override
  String get settingsVadSilence => 'Длительность тишины (мс)';

  @override
  String get settingsVadHelpTitle => 'О детекторе голосовой активности';

  @override
  String get settingsVadHelpBody =>
      'Минимальная длительность речи: сколько должна длиться речь, чтобы система приняла её за начало сообщения; короткие шумы отфильтровываются. Длительность тишины: сколько должна длиться тишина, чтобы система посчитала сообщение завершённым; эта пауза заканчивает сообщение.';

  @override
  String get menuSpeakers => 'Распознавание говорящих…';

  @override
  String get speakerTitle => 'Распознавание говорящих';

  @override
  String get speakerConfigUnavailable =>
      'Конфигурация недоступна, поэтому голоса нельзя редактировать.';

  @override
  String get speakerEmpty =>
      'Голосов пока нет. Добавьте голос, чтобы хранить образцы говорящего.';

  @override
  String get speakerAddVoice => 'Добавить голос';

  @override
  String get speakerAddVoiceTitle => 'Добавить голос';

  @override
  String get speakerRenameTitle => 'Переименовать голос';

  @override
  String get speakerNameLabel => 'Название голоса';

  @override
  String get speakerNameRequired => 'Введите название голоса.';

  @override
  String get speakerRename => 'Переименовать';

  @override
  String get speakerStorageServer => 'Сервер';

  @override
  String get speakerStorageLocal => 'Локально';

  @override
  String get speakerStorageBoth => 'Сервер и локально';

  @override
  String speakerSampleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Образцов: $count',
      one: '1 образец',
      zero: 'Нет образцов',
    );
    return '$_temp0';
  }

  @override
  String get speakerMinSamplesNote =>
      'Для распознавания нужно три образца или больше.';

  @override
  String get speakerAddSample => 'Добавить образец';

  @override
  String speakerSampleTitle(String name) {
    return 'Запись образца — $name';
  }

  @override
  String speakerSampleHint(String minSeconds, String maxSeconds) {
    return 'Говорите чётко не менее $minSeconds с (максимум $maxSeconds с).';
  }

  @override
  String get speakerSampleStop => 'Остановить';

  @override
  String get speakerSampleRetry => 'Записать снова';

  @override
  String speakerSampleElapsed(String elapsed, String max) {
    return '$elapsed / $max с';
  }

  @override
  String speakerSampleTooShort(String seconds) {
    return 'Образец слишком короткий. Запишите не менее $seconds с.';
  }

  @override
  String get speakerSampleAnalysisFailed =>
      'Не удалось проанализировать образец.';

  @override
  String speakerSampleUploadFailed(String message) {
    return 'Не удалось сохранить образец на сервере: $message';
  }

  @override
  String get speakerTestButton => 'Проверка распознавания';

  @override
  String get speakerTestTitle => 'Проверка распознавания голоса';

  @override
  String get speakerTestHint =>
      'Нажмите «Запись», скажите что-нибудь, затем нажмите «Остановить».';

  @override
  String get speakerTestRecord => 'Запись';

  @override
  String speakerTestRecognized(String name) {
    return 'Распознан: $name';
  }

  @override
  String speakerTestConfidence(int percent) {
    return 'Уверенность: $percent%';
  }

  @override
  String speakerTestDuration(String seconds) {
    return 'Длительность: $seconds с';
  }

  @override
  String get speakerTestUnknown => 'Голос не распознан';

  @override
  String get speakerTestRetry => 'Записать ещё раз';

  @override
  String get speakerTestTooShort => 'Запись слишком короткая.';

  @override
  String get speakerTestNoVoices => 'Сначала добавьте голос';

  @override
  String get speakerEraseSamples => 'Стереть все образцы';

  @override
  String get speakerDelete => 'Удалить голос';

  @override
  String get speakerSaveConfigToServer => 'Сохранить конфигурацию на сервере';

  @override
  String get speakerSampleProcessing => 'Обработка образца…';

  @override
  String speakerServerDeleteFailed(String message) {
    return 'Не удалось удалить серверную копию: $message';
  }

  @override
  String get serverDeviceShareAction => 'Поделиться';

  @override
  String get serverDeviceShareTitle => 'Поделиться устройством';

  @override
  String get serverDeviceShareBody =>
      'Передайте этот 6-значный код другому аккаунту. Он действует 15 минут.';

  @override
  String get serverDeviceMultiAccount => 'Несколько аккаунтов';

  @override
  String get serverAuthorizeShareAction => 'Авторизовать по коду доступа';

  @override
  String get serverRecognitionShareBody =>
      'Чтобы расшарить устройство, включите распознавание по голосу или используйте распознавание по вейк-слову — это настраивается на клиенте.';

  @override
  String get serverRecognitionRecipientBody =>
      'Чтобы устройство вас распознавало, включите определение по голосу и добавьте голоса и/или добавьте вейк-слова для определения.';

  @override
  String get serverRecognitionOk => 'Ок';

  @override
  String get serverRecognitionEnableLink =>
      'включить распознавание голоса на этом аккаунте';

  @override
  String get serverRecognitionAddVoicesLink =>
      'включить определение по голосу и добавить голоса';

  @override
  String get serverRecognitionAddWakeWordsLink =>
      'добавить вейк-слова для определения';

  @override
  String serverRecognitionEnableFailed(String message) {
    return 'Не удалось включить распознавание голоса: $message';
  }

  @override
  String get serverRecognitionEnableNotSaved =>
      'Настройка не сохранена на сервере.';

  @override
  String get settingsSpeakerRecognitionTitle => 'Распознавание говорящих';

  @override
  String get settingsSpeakerRecognitionLocal => 'Локальное распознавание';

  @override
  String get settingsSpeakerRecognitionServer => 'Серверное распознавание';

  @override
  String get settingsSpeakerRecognitionNoServerHint =>
      'Подключитесь к серверу AIUI, чтобы изменить эту настройку.';

  @override
  String get settingsSpeakerRecognitionHelpTitle => 'О распознавании говорящих';

  @override
  String get settingsSpeakerRecognitionHelpBody =>
      'Локальное распознавание определяет говорящих на этом устройстве. Серверное распознавание определяет говорящих на сервере AIUI для общих устройств. Переключатели независимы.';

  @override
  String settingsSpeakerRecognitionSaveFailed(String message) {
    return 'Не удалось сохранить настройку на сервере: $message';
  }

  @override
  String get xiaozhiDetectionTitle => 'Определение по Xiaozhi';

  @override
  String get xiaozhiDetectByVoice => 'По голосу';

  @override
  String get xiaozhiDetectByWakeWord => 'По слову-активации';

  @override
  String get xiaozhiWakeWordLabel => 'Слово-активация';

  @override
  String get xiaozhiWakeWordHint => 'Фраза, которая активирует устройство.';

  @override
  String get xiaozhiDetectionNoServer =>
      'Подключитесь к серверу AIUI, чтобы изменить эти настройки.';

  @override
  String get xiaozhiDropUnrecognized =>
      'Закрывать соединение, если клиент не распознан';
}
