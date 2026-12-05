/// Localization helpers for the presentation layer (SPEC §16.5).
///
/// ARB is the source of UI strings: the generated [AppLocalizations] provides
/// the complete English base and the Russian, Simplified Chinese and Cantonese
/// bundles. Plugin strings arrive as namespaced ARB bundles through
/// `registerLocalization` and are resolved here, with an English fallback and
/// never exposing an internal resource key (I18N-03).
library;

// intl is a transitive Flutter SDK dependency; aiui uses it only through the
// generated localizations and this formatting helper.
// ignore: depend_on_referenced_packages
import 'package:intl/intl.dart';
import 'package:aiui_sdk/aiui_sdk.dart' show ArbBundle, ThemePreset;
import 'package:flutter/widgets.dart';

import '../../settings/app_config_schema.dart';
import '../../l10n/generated/app_localizations.dart';

export '../../l10n/generated/app_localizations.dart';

/// Returns the ambient [AppLocalizations], falling back to English when the
/// tree has no localization delegate (bare widget tests).
AppLocalizations aiuiL10n(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('en'));

/// Localizes a protocol state name; unknown values stay verbatim (they are wire
/// values, not resource keys).
String localizedState(AppLocalizations l10n, String state) => switch (state) {
  'running' => l10n.stateRunning,
  'complete' => l10n.stateComplete,
  'error' => l10n.stateError,
  'pending' => l10n.statePending,
  'started' => l10n.stateStarted,
  'progress' => l10n.stateProgress,
  'completed' => l10n.stateCompleted,
  'failed' => l10n.stateFailed,
  'cancelled' => l10n.stateCancelled,
  _ => state,
};

/// Resolved plugin-localization catalog.
///
/// Keys are namespaced (`namespace.key`); an unnamespaced bundle contributes
/// its keys verbatim. Lookup falls back from the exact locale to its language,
/// then English, then any locale — never to the raw key.
final class PluginLocalizationCatalog {
  /// Builds the catalog from registered bundles.
  PluginLocalizationCatalog(Iterable<ArbBundle> bundles) {
    for (final bundle in bundles) {
      final locale = normalizeLocaleTag(bundle.locale);
      if (locale == null) continue;
      final target = _byLocale.putIfAbsent(locale, () => <String, String>{});
      for (final entry in bundle.entries.entries) {
        final key = bundle.namespace == null || bundle.namespace!.isEmpty
            ? entry.key
            : '${bundle.namespace}.${entry.key}';
        target[key] = entry.value;
      }
    }
  }

  final Map<String, Map<String, String>> _byLocale =
      <String, Map<String, String>>{};

  /// Resolves [key] for [locale], or `null` when no bundle carries it.
  String? resolve(String key, Locale locale) {
    final exact = _byLocale[normalizeLocale(locale)];
    final direct = exact?[key];
    if (direct != null) return direct;
    final language = _byLocale[locale.languageCode];
    final languageMatch = language?[key];
    if (languageMatch != null) return languageMatch;
    final english = _byLocale['en'];
    final englishMatch = english?[key];
    if (englishMatch != null) return englishMatch;
    for (final entries in _byLocale.values) {
      final any = entries[key];
      if (any != null) return any;
    }
    return null;
  }

  /// Resolves a menu/preset label key to text, or [fallback] when absent.
  String label(String key, Locale locale, {required String fallback}) =>
      resolve(key, locale) ?? fallback;
}

/// Resolves a theme preset name (SPEC §16.3).
///
/// Built-in preset keys live in the application ARB (`themeSignal` etc.);
/// plugin presets keep using their namespaced [PluginLocalizationCatalog]
/// bundle. An unresolved key falls back to the preset id, never to the raw key.
String localizedThemePresetName(
  AppLocalizations l10n,
  ThemePreset preset,
  PluginLocalizationCatalog catalog,
  Locale locale,
) => switch (preset.labelKey) {
  'themeSignal' => l10n.themeSignal,
  'themeAurora' => l10n.themeAurora,
  'themeEmber' => l10n.themeEmber,
  _ => catalog.label(preset.labelKey, locale, fallback: preset.id),
};

/// A supported BCP-47 tag normalized to the generated locale key form.
String normalizeLocale(Locale locale) {
  final script = locale.scriptCode;
  final country = locale.countryCode;
  return <String>[
    locale.languageCode.toLowerCase(),
    if (script != null && script.isNotEmpty)
      '${script[0].toUpperCase()}${script.substring(1).toLowerCase()}',
    if (country != null && country.isNotEmpty) country.toUpperCase(),
  ].join('_');
}

/// Parses a BCP-47 tag (`ru`, `zh-Hans`, `zh-Hans-CN`) into a [Locale].
Locale? parseLocaleTag(String? tag) {
  if (tag == null) return null;
  final parts = tag.trim().replaceAll('_', '-').split('-')
    ..removeWhere((part) => part.isEmpty);
  if (parts.isEmpty) return null;
  final language = parts.first.toLowerCase();
  if (language.length < 2) return null;
  String? script;
  String? country;
  for (final part in parts.skip(1)) {
    if (part.length == 4) {
      script = '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}';
    } else if (part.length == 2 || part.length == 3) {
      country = part.toUpperCase();
    }
  }
  return Locale.fromSubtags(
    languageCode: language,
    scriptCode: script,
    countryCode: country,
  );
}

/// Normalizes a bundle locale tag (ARB uses underscores) for catalog keys.
String? normalizeLocaleTag(String tag) => switch (parseLocaleTag(tag)) {
  final locale? => normalizeLocale(locale),
  null => null,
};

/// Finds the supported locale for [wanted], or `null`.
Locale? matchSupportedLocale(Locale wanted, List<Locale> supported) {
  for (final locale in supported) {
    if (locale == wanted) return locale;
  }
  for (final locale in supported) {
    if (locale.languageCode == wanted.languageCode &&
        locale.scriptCode != null &&
        locale.scriptCode == wanted.scriptCode) {
      return locale;
    }
  }
  for (final locale in supported) {
    if (locale.languageCode != wanted.languageCode) continue;
    // Never mix scripts: a requested Hant does not resolve to Hans.
    if (wanted.scriptCode != null && locale.scriptCode != wanted.scriptCode) {
      continue;
    }
    if (wanted.countryCode != null &&
        locale.countryCode != null &&
        locale.countryCode != wanted.countryCode) {
      continue;
    }
    return locale;
  }
  return null;
}

/// The outcome of resolving the configured UI locale.
final class ResolvedLocale {
  /// Creates a resolution.
  const ResolvedLocale({
    required this.locale,
    required this.unsupportedManual,
    required this.followsSystem,
  });

  /// The locale the UI uses.
  final Locale locale;

  /// Whether a configured manual locale had no supported match.
  final bool unsupportedManual;

  /// Whether system changes should update the UI.
  final bool followsSystem;

  /// Whether [locale] is the configured fallback rather than the manual choice.
  bool get usedFallback => unsupportedManual;
}

/// Resolves the UI locale from the `ui.localization` configuration (SPEC §16.5).
///
/// Manual mode wins, then the ordered system preferences, then the configured
/// fallback (English by default). An unsupported manual choice is reported so
/// the UI can show a visible fallback notice instead of an empty screen.
ResolvedLocale resolveUiLocale(
  AppConfigValues values,
  List<Locale> systemLocales, {
  List<Locale>? supported,
}) {
  final supportedLocales = supported ?? AppLocalizations.supportedLocales;
  final fallback =
      parseLocaleTag(values.uiFallbackLocale) ?? const Locale('en');
  final fallbackMatch =
      matchSupportedLocale(fallback, supportedLocales) ??
      (supportedLocales.contains(const Locale('en'))
          ? const Locale('en')
          : supportedLocales.first);
  if (values.uiLocalizationMode == 'manual') {
    final wanted = parseLocaleTag(values.uiSelectedLocale);
    if (wanted == null) {
      return ResolvedLocale(
        locale: fallbackMatch,
        unsupportedManual: false,
        followsSystem: false,
      );
    }
    final match = matchSupportedLocale(wanted, supportedLocales);
    return ResolvedLocale(
      locale: match ?? fallbackMatch,
      unsupportedManual: match == null,
      followsSystem: false,
    );
  }
  for (final candidate in systemLocales) {
    final match = matchSupportedLocale(candidate, supportedLocales);
    if (match != null) {
      return ResolvedLocale(
        locale: match,
        unsupportedManual: false,
        followsSystem: values.uiFollowSystemChanges,
      );
    }
  }
  return ResolvedLocale(
    locale: fallbackMatch,
    unsupportedManual: false,
    followsSystem: values.uiFollowSystemChanges,
  );
}

/// A locale name intl can format with, falling back to English.
String _intlLocale(BuildContext context) {
  final name = aiuiL10n(context).localeName;
  try {
    return Intl.canonicalizedLocale(name);
  } on Object {
    return 'en';
  }
}

/// Formats a timestamp using the ambient locale.
String formatTimestamp(BuildContext context, DateTime timestamp) {
  try {
    return DateFormat.yMd(_intlLocale(context)).add_Hm().format(timestamp);
  } on Object {
    return timestamp.toIso8601String();
  }
}

/// Formats an integer/decimal using the ambient locale.
String formatNumber(BuildContext context, num value) {
  try {
    return NumberFormat.decimalPattern(_intlLocale(context)).format(value);
  } on Object {
    return value.toString();
  }
}

/// Formats a duration using the ambient locale.
String formatDuration(BuildContext context, Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60);
  final hours = duration.inHours;
  final buffer = StringBuffer();
  if (hours > 0) buffer.write('${formatNumber(context, hours)} h ');
  if (minutes > 0) {
    buffer.write('${formatNumber(context, minutes.remainder(60))} min ');
  }
  buffer.write('${formatNumber(context, seconds)} s');
  // The unit letters are latin; a locale-aware design would use
  // RelativeDateTimeFormatter, but Stage 1 only needs a compact duration.
  return buffer.toString().trim();
}
