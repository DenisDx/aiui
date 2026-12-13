/// Namespaced ARB bundles of the demo plugin (SPEC §12.4a, §16.5).
///
/// Every bundle uses the namespace `demo`, so a menu key registered here is
/// `demo.menuTitle`. English is complete; Russian, Simplified Chinese and
/// Cantonese are provided for the demonstration. The same tables feed the
/// `registerLocalization` bundles and the plugin's screen, which therefore
/// follows the UI language switch live.
library;

import 'package:aiui_sdk/aiui_sdk.dart' show ArbBundle;
import 'package:flutter/widgets.dart';

/// Namespace shared by every demo bundle.
const String demoArbNamespace = 'demo';

const Map<String, Map<String, String>>
_demoMessages = <String, Map<String, String>>{
  'en': <String, String>{
    'menuTitle': 'Demo codices…',
    'screenTitle': 'Demo codices',
    'addCodex': 'Add codex',
    'editCodex': 'Edit codex',
    'deleteCodex': 'Delete codex',
    'dialogAddTitle': 'New codex',
    'dialogEditTitle': 'Edit codex',
    'codexHint': 'System instructions for the assistant',
    'defaultCodex': 'Default codex',
    'activeCodex': 'Active codex',
    'save': 'Save',
    'cancel': 'Cancel',
    'emptyState': 'No codex yet. Add one to override the default codex.',
    'unavailable': 'The configuration is unavailable.',
    'applied': 'Saved.',
    'writeFailed': 'Could not save the change.',
    'themePreset': 'Demo',
  },
  'ru': <String, String>{
    'menuTitle': 'Демо-кодексы…',
    'screenTitle': 'Демо-кодексы',
    'addCodex': 'Добавить кодекс',
    'editCodex': 'Изменить кодекс',
    'deleteCodex': 'Удалить кодекс',
    'dialogAddTitle': 'Новый кодекс',
    'dialogEditTitle': 'Изменить кодекс',
    'codexHint': 'Системные инструкции для ассистента',
    'defaultCodex': 'Кодекс по умолчанию',
    'activeCodex': 'Активный кодекс',
    'save': 'Сохранить',
    'cancel': 'Отмена',
    'emptyState':
        'Кодексов пока нет. Добавьте один, чтобы заменить кодекс по умолчанию.',
    'unavailable': 'Конфигурация недоступна.',
    'applied': 'Сохранено.',
    'writeFailed': 'Не удалось сохранить изменение.',
    'themePreset': 'Демо',
  },
  'zh_Hans': <String, String>{
    'menuTitle': '演示代码集…',
    'screenTitle': '演示代码集',
    'addCodex': '添加代码集',
    'editCodex': '编辑代码集',
    'deleteCodex': '删除代码集',
    'dialogAddTitle': '新建代码集',
    'dialogEditTitle': '编辑代码集',
    'codexHint': '助手的系统指令',
    'defaultCodex': '默认代码集',
    'activeCodex': '活动代码集',
    'save': '保存',
    'cancel': '取消',
    'emptyState': '尚无代码集。添加一个以覆盖默认代码集。',
    'unavailable': '配置不可用。',
    'applied': '已保存。',
    'writeFailed': '无法保存更改。',
    'themePreset': '演示',
  },
  'yue': <String, String>{
    'menuTitle': '示範法典…',
    'screenTitle': '示範法典',
    'addCodex': '新增法典',
    'editCodex': '編輯法典',
    'deleteCodex': '刪除法典',
    'dialogAddTitle': '新法典',
    'dialogEditTitle': '編輯法典',
    'codexHint': '助理嘅系統指令',
    'defaultCodex': '預設法典',
    'activeCodex': '使用中嘅法典',
    'save': '儲存',
    'cancel': '取消',
    'emptyState': '仲未有法典。新增一個以取代預設法典。',
    'unavailable': '設定無法使用。',
    'applied': '已儲存。',
    'writeFailed': '儲存唔到改動。',
    'themePreset': '示範',
  },
};

/// Bundles registered through `registerLocalization`.
List<ArbBundle> get demoArbBundles => <ArbBundle>[
  for (final entry in _demoMessages.entries)
    ArbBundle(
      locale: entry.key == 'zh_Hans' ? 'zh-Hans' : entry.key,
      namespace: demoArbNamespace,
      entries: entry.value,
    ),
];

/// Resolves a demo message for the ambient locale.
///
/// Exact locale, then language, then English, then the first bundle; never the
/// raw key. Reading [Localizations.localeOf] makes the screen rebuild on a live
/// language change.
String demoText(BuildContext context, String key) {
  final locale = Localizations.localeOf(context);
  final exact = _demoMessages[_localeKey(locale)];
  final language = _demoMessages[locale.languageCode];
  return exact?[key] ??
      language?[key] ??
      _demoMessages['en']?[key] ??
      _demoMessages.values.first[key] ??
      key;
}

String _localeKey(Locale locale) => <String>[
  locale.languageCode,
  if (locale.scriptCode != null) locale.scriptCode!,
].join('_');
