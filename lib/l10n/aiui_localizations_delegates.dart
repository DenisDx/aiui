/// Framework localizations for the delivered UI locales (SPEC §16.5).
///
/// Cantonese (`yue`) is a delivered UI bundle, but the Flutter SDK ships no
/// Material or Cupertino translations for it. Removing `yue` from the supported
/// locales would drop a delivered language, so its framework strings are
/// delegated to Traditional Chinese instead: the surrounding application
/// strings still come from the `yue` ARB bundle, while framework chrome (date
/// pickers, tooltips, semantics) uses the closest available translation.
library;

// ignore_for_file: deprecated_member_use

import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart' show MaterialLocalizations;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'generated/app_localizations.dart';

/// Locale whose Material/Cupertino strings stand in for Cantonese.
const Locale yueFrameworkLocale = Locale.fromSubtags(
  languageCode: 'zh',
  scriptCode: 'Hant',
);

/// Material localizations that also resolve `yue`.
class AiuiMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  /// Creates the delegate.
  const AiuiMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'yue' ||
      GlobalMaterialLocalizations.delegate.isSupported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    final target = locale.languageCode == 'yue' ? yueFrameworkLocale : locale;
    return GlobalMaterialLocalizations.delegate.load(target);
  }

  @override
  bool shouldReload(
    covariant LocalizationsDelegate<MaterialLocalizations> old,
  ) => false;
}

/// Cupertino localizations that also resolve `yue`.
class AiuiCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  /// Creates the delegate.
  const AiuiCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'yue' ||
      GlobalCupertinoLocalizations.delegate.isSupported(locale);

  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    final target = locale.languageCode == 'yue' ? yueFrameworkLocale : locale;
    return GlobalCupertinoLocalizations.delegate.load(target);
  }

  @override
  bool shouldReload(
    covariant LocalizationsDelegate<CupertinoLocalizations> old,
  ) => false;
}

/// Whether [locale] has Material and Cupertino translations available.
///
/// An unsupported locale must never produce a broken tree: the root falls back
/// to English and shows the existing unsupported-locale notice instead.
bool aiuiSupportsFrameworkLocalizations(Locale locale) =>
    const AiuiMaterialLocalizationsDelegate().isSupported(locale) &&
    const AiuiCupertinoLocalizationsDelegate().isSupported(locale);

/// The locale to install, falling back to English when framework strings for
/// [locale] are unavailable.
({Locale locale, bool fellBack}) frameworkSafeLocale(Locale locale) =>
    aiuiSupportsFrameworkLocalizations(locale)
    ? (locale: locale, fellBack: false)
    : (locale: const Locale('en'), fellBack: true);

/// Application delegates with the `yue`-aware framework delegates.
const List<LocalizationsDelegate<dynamic>> aiuiLocalizationsDelegates =
    <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      AiuiMaterialLocalizationsDelegate(),
      AiuiCupertinoLocalizationsDelegate(),
      GlobalWidgetsLocalizations.delegate,
    ];
