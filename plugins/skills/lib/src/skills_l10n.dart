/// Namespaced ARB bundles of the skills plugin (SPEC §16.5).
///
/// Every bundle uses the namespace `skills`, so the menu key registered here is
/// `skills.menuTitle`. English is complete; Russian, Chinese (Traditional and
/// Simplified) and Cantonese are provided following the app's five-locale
/// convention. The same tables feed the `registerLocalization` bundles and the
/// plugin's screen/editor, which therefore follow the UI language live.
library;

import 'package:aiui_sdk/aiui_sdk.dart' show ArbBundle, ServerAccessException;
import 'package:flutter/widgets.dart';

/// Namespace shared by every skills bundle.
const String skillsArbNamespace = 'skills';

const Map<String, Map<String, String>>
_skillsMessages = <String, Map<String, String>>{
  'en': <String, String>{
    'menuTitle': 'Skills…',
    'screenTitle': 'Skills',
    'modeServer': 'Server',
    'modeClient': 'Client',
    'addSkill': 'Add skill',
    'editSkill': 'Edit skill',
    'deleteSkill': 'Delete skill',
    'dialogAddTitle': 'New skill',
    'dialogEditTitle': 'Edit skill',
    'idLabel': 'Skill id',
    'idHint': 'lowercase letters, digits and underscores',
    'descriptionLabel': 'Description',
    'descriptionHint': 'One-line summary shown in the model index',
    'bodyLabel': 'Skill text',
    'save': 'Save',
    'cancel': 'Cancel',
    'close': 'Close',
    'copy': 'Copy',
    'paste': 'Paste',
    'fromFile': 'From file...',
    'preview': 'Preview',
    'source': 'Source',
    'emptyState': 'No skills yet. Add one to make it available to the model.',
    'unavailable': 'Sign in to a server to manage its skills.',
    'clientPlaceholder': 'Local skills are not editable yet.',
    'saved': 'Saved.',
    'deleteConfirmTitle': 'Delete skill?',
    'deleteConfirmBody': 'Delete "{id}" from the server?',
    'idRequired': 'Skill id is required.',
    'invalidId':
        'Use only lowercase letters, digits and underscores (1-100 characters).',
    'duplicateId': 'A skill with this id already exists.',
    'descriptionRequired': 'A description is required.',
    'errorNotFound': 'The skill was not found on the server.',
    'errorInvalid':
        'Invalid skill: use lowercase letters, digits and underscores for the '
        'id and a non-empty description.',
    'errorUnauthorized': 'Sign in to the server to manage skills.',
    'errorTooLarge': 'The skill is too large for the server limit.',
    'errorNetwork': 'The server could not be reached.',
    'errorServer': 'The server could not complete the request.',
  },
  'ru': <String, String>{
    'menuTitle': 'Навыки…',
    'screenTitle': 'Навыки',
    'modeServer': 'Сервер',
    'modeClient': 'Клиент',
    'addSkill': 'Добавить навык',
    'editSkill': 'Изменить навык',
    'deleteSkill': 'Удалить навык',
    'dialogAddTitle': 'Новый навык',
    'dialogEditTitle': 'Изменить навык',
    'idLabel': 'Идентификатор навыка',
    'idHint': 'строчные буквы, цифры и подчёркивания',
    'descriptionLabel': 'Описание',
    'descriptionHint': 'Краткое описание для индекса модели',
    'bodyLabel': 'Текст навыка',
    'save': 'Сохранить',
    'cancel': 'Отмена',
    'close': 'Закрыть',
    'copy': 'Копировать',
    'paste': 'Вставить',
    'fromFile': 'Из файла...',
    'preview': 'Предпросмотр',
    'source': 'Исходник',
    'emptyState':
        'Навыков пока нет. Добавьте один, чтобы сделать его доступным модели.',
    'unavailable': 'Войдите на сервер, чтобы управлять его навыками.',
    'clientPlaceholder': 'Локальные навыки пока нельзя редактировать.',
    'saved': 'Сохранено.',
    'deleteConfirmTitle': 'Удалить навык?',
    'deleteConfirmBody': 'Удалить "{id}" с сервера?',
    'idRequired': 'Нужен идентификатор навыка.',
    'invalidId':
        'Используйте только строчные латинские буквы, цифры и подчёркивания '
        '(1-100 символов).',
    'duplicateId': 'Навык с таким идентификатором уже существует.',
    'descriptionRequired': 'Нужно описание.',
    'errorNotFound': 'Навык не найден на сервере.',
    'errorInvalid':
        'Неверный навык: идентификатор должен состоять из строчных латинских '
        'букв, цифр и подчёркиваний, а описание не должно быть пустым.',
    'errorUnauthorized': 'Войдите на сервер, чтобы управлять навыками.',
    'errorTooLarge': 'Навык превышает допустимый размер на сервере.',
    'errorNetwork': 'Не удалось связаться с сервером.',
    'errorServer': 'Сервер не смог выполнить запрос.',
  },
  'zh': <String, String>{
    'menuTitle': '技能…',
    'screenTitle': '技能',
    'modeServer': '伺服器',
    'modeClient': '用戶端',
    'addSkill': '新增技能',
    'editSkill': '編輯技能',
    'deleteSkill': '刪除技能',
    'dialogAddTitle': '新技能',
    'dialogEditTitle': '編輯技能',
    'idLabel': '技能識別碼',
    'idHint': '小寫字母、數字與底線',
    'descriptionLabel': '描述',
    'descriptionHint': '顯示於模型索引的一行摘要',
    'bodyLabel': '技能文字',
    'save': '儲存',
    'cancel': '取消',
    'close': '關閉',
    'copy': '複製',
    'paste': '貼上',
    'fromFile': '從檔案...',
    'preview': '預覽',
    'source': '原始碼',
    'emptyState': '尚無技能。新增一個即可讓模型使用。',
    'unavailable': '請登入伺服器以管理其技能。',
    'clientPlaceholder': '本機技能尚無法編輯。',
    'saved': '已儲存。',
    'deleteConfirmTitle': '刪除技能？',
    'deleteConfirmBody': '從伺服器刪除「{id}」？',
    'idRequired': '需要技能識別碼。',
    'invalidId': '只能使用小寫字母、數字與底線（1-100 個字元）。',
    'duplicateId': '已有使用此識別碼的技能。',
    'descriptionRequired': '需要描述。',
    'errorNotFound': '伺服器上找不到此技能。',
    'errorInvalid': '技能無效：識別碼僅能用小寫字母、數字與底線，且描述不可空白。',
    'errorUnauthorized': '請登入伺服器以管理技能。',
    'errorTooLarge': '技能超過伺服器的大小限制。',
    'errorNetwork': '無法連線至伺服器。',
    'errorServer': '伺服器無法完成此請求。',
  },
  'zh_Hans': <String, String>{
    'menuTitle': '技能…',
    'screenTitle': '技能',
    'modeServer': '服务器',
    'modeClient': '客户端',
    'addSkill': '添加技能',
    'editSkill': '编辑技能',
    'deleteSkill': '删除技能',
    'dialogAddTitle': '新建技能',
    'dialogEditTitle': '编辑技能',
    'idLabel': '技能 ID',
    'idHint': '小写字母、数字和下划线',
    'descriptionLabel': '描述',
    'descriptionHint': '显示在模型索引中的单行摘要',
    'bodyLabel': '技能正文',
    'save': '保存',
    'cancel': '取消',
    'close': '关闭',
    'copy': '复制',
    'paste': '粘贴',
    'fromFile': '从文件...',
    'preview': '预览',
    'source': '源码',
    'emptyState': '还没有技能。添加一个即可供模型使用。',
    'unavailable': '请登录服务器以管理其技能。',
    'clientPlaceholder': '本地技能尚不可编辑。',
    'saved': '已保存。',
    'deleteConfirmTitle': '删除技能？',
    'deleteConfirmBody': '从服务器删除“{id}”？',
    'idRequired': '需要技能 ID。',
    'invalidId': '只能使用小写字母、数字和下划线（1-100 个字符）。',
    'duplicateId': '已存在使用此 ID 的技能。',
    'descriptionRequired': '需要描述。',
    'errorNotFound': '服务器上找不到该技能。',
    'errorInvalid': '技能无效：ID 只能由小写字母、数字和下划线组成，描述不能为空。',
    'errorUnauthorized': '请登录服务器以管理技能。',
    'errorTooLarge': '技能超过了服务器的大小限制。',
    'errorNetwork': '无法连接到服务器。',
    'errorServer': '服务器无法完成此请求。',
  },
  'yue': <String, String>{
    'menuTitle': '技能…',
    'screenTitle': '技能',
    'modeServer': '伺服器',
    'modeClient': '用戶端',
    'addSkill': '新增技能',
    'editSkill': '編輯技能',
    'deleteSkill': '刪除技能',
    'dialogAddTitle': '新技能',
    'dialogEditTitle': '編輯技能',
    'idLabel': '技能識別碼',
    'idHint': '細楷字母、數字同底線',
    'descriptionLabel': '描述',
    'descriptionHint': '喺模型索引顯示嘅一行摘要',
    'bodyLabel': '技能文字',
    'save': '儲存',
    'cancel': '取消',
    'close': '閂閉',
    'copy': '複製',
    'paste': '貼上',
    'fromFile': '由檔案...',
    'preview': '預覽',
    'source': '原始碼',
    'emptyState': '仲未有技能。新增一個就可以俾模型用。',
    'unavailable': '請登入伺服器先可以管理佢嘅技能。',
    'clientPlaceholder': '本機技能仲未可以編輯。',
    'saved': '已儲存。',
    'deleteConfirmTitle': '刪除技能？',
    'deleteConfirmBody': '由伺服器刪除「{id}」？',
    'idRequired': '要填技能識別碼。',
    'invalidId': '淨係可以用細楷字母、數字同底線（1-100 個字元）。',
    'duplicateId': '已經有技能用緊呢個識別碼。',
    'descriptionRequired': '要填描述。',
    'errorNotFound': '伺服器搵唔到呢個技能。',
    'errorInvalid': '技能無效：識別碼淨係可以用細楷字母、數字同底線，描述唔可以空白。',
    'errorUnauthorized': '請登入伺服器先可以管理技能。',
    'errorTooLarge': '技能超過咗伺服器嘅大小上限。',
    'errorNetwork': '連唔到伺服器。',
    'errorServer': '伺服器完成唔到呢個請求。',
  },
};

/// Bundles registered through `registerLocalization`.
List<ArbBundle> get skillsArbBundles => <ArbBundle>[
  for (final entry in _skillsMessages.entries)
    ArbBundle(
      locale: entry.key == 'zh_Hans' ? 'zh-Hans' : entry.key,
      namespace: skillsArbNamespace,
      entries: entry.value,
    ),
];

/// Resolves a skills message for the ambient locale, substituting `{name}`
/// placeholders from [args]. Never returns the raw key.
String skillsText(
  BuildContext context,
  String key, {
  Map<String, String> args = const <String, String>{},
}) {
  final locale = Localizations.localeOf(context);
  final exact = _skillsMessages[_localeKey(locale)];
  final language = _skillsMessages[locale.languageCode];
  final raw =
      exact?[key] ??
      language?[key] ??
      _skillsMessages['en']?[key] ??
      _skillsMessages.values.first[key] ??
      key;
  var text = raw;
  for (final entry in args.entries) {
    text = text.replaceAll('{${entry.key}}', entry.value);
  }
  return text;
}

String _localeKey(Locale locale) => <String>[
  locale.languageCode,
  if (locale.scriptCode != null) locale.scriptCode!,
].join('_');

/// Maps a failed skills request to an actionable localized message.
String skillsErrorText(BuildContext context, Object error) {
  if (error is ServerAccessException) {
    final code = error.code;
    final status = error.statusCode;
    if (code == 'SKILL_NOT_FOUND' || status == 404) {
      return skillsText(context, 'errorNotFound');
    }
    if (code == 'UNAUTHORIZED' || status == 401) {
      return skillsText(context, 'errorUnauthorized');
    }
    if (status == 413 ||
        code.contains('TOO_LARGE') ||
        code == 'PAYLOAD_TOO_LARGE') {
      return skillsText(context, 'errorTooLarge');
    }
    if (code == 'VALIDATION_ERROR' || status == 422) {
      return skillsText(context, 'errorInvalid');
    }
    if (code == 'network_error' || code == 'SERVER_NOT_CONFIGURED') {
      return skillsText(context, 'errorNetwork');
    }
  }
  return skillsText(context, 'errorServer');
}
