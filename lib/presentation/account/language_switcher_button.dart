/// Compact language switcher for account dialog headers (SPEC §16.5).
///
/// Shows the current UI language by its autonym and lists every supported
/// locale. Selecting one reports its BCP-47 tag; the host persists the choice
/// through the one `AppConfig` and the root application re-resolves the locale.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// Popup that lists the supported UI languages and reports the chosen tag.
class LanguageSwitcherButton extends StatelessWidget {
  /// Creates the switcher.
  ///
  /// [onSelectLocale] receives the BCP-47 tag of the selected language; when it
  /// is `null` the menu stays inert (callers hide the button instead).
  const LanguageSwitcherButton({super.key, this.onSelectLocale});

  /// Receives the BCP-47 tag of the selected language.
  final ValueChanged<String>? onSelectLocale;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final current =
        matchSupportedLocale(
          Localizations.localeOf(context),
          AppLocalizations.supportedLocales,
        ) ??
        const Locale('en');
    final currentTag = current.toLanguageTag();
    return PopupMenuButton<String>(
      tooltip: l10n.settingsLanguage,
      onSelected: onSelectLocale,
      itemBuilder: (context) => <PopupMenuEntry<String>>[
        for (final locale in AppLocalizations.supportedLocales)
          CheckedPopupMenuItem<String>(
            value: locale.toLanguageTag(),
            checked: locale.toLanguageTag() == currentTag,
            child: Text(languageSwitcherAutonym(locale)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.language, size: 18),
            const SizedBox(width: 4),
            Text(languageSwitcherAutonym(current)),
          ],
        ),
      ),
    );
  }
}

/// The autonym (native name) of a supported UI language.
String languageSwitcherAutonym(Locale locale) =>
    switch (locale.toLanguageTag()) {
      'en' => 'English',
      'ru' => 'Русский',
      'yue' => '粵語',
      'zh' => '中文',
      'zh-Hans' => '简体中文',
      _ => locale.toLanguageTag(),
    };
