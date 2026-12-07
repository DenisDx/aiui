/// Built-in theme presets loaded from the tracked `assets/themes.json`.
///
/// The asset keeps the theme-format draft (`spec_ui_theme.md`) as the single
/// source: three presets, each with a light and a dark variant. This adapter
/// maps the document into the aiui token vocabulary (SPEC §16.2) and derives
/// the `on_*` roles the documents omit (`spec_ui_theme.md` §7).
///
/// Not mapped in this pass: `focus_ring` and `link` have no distinct token role
/// yet (they currently follow `primary`), and the document's typography roles
/// collapse to the aiui base size/line height.
library;

import 'dart:convert';

import 'package:aiui_sdk/aiui_sdk.dart' show ThemePreset;
import 'package:flutter/services.dart'
    show AssetBundle, ServicesBinding, rootBundle;

import 'aiui_tokens.dart';

/// Tracked asset that holds the built-in theme documents.
const String builtInThemesAssetPath = 'assets/themes.json';

/// Preset ids exposed by the built-in asset, in display order.
const List<String> builtInThemePresetIds = <String>[
  'signal',
  'aurora',
  'ember',
];

/// ARB keys of the built-in preset names.
const Map<String, String> builtInThemeLabelKeys = <String, String>{
  'signal': 'themeSignal',
  'aurora': 'themeAurora',
  'ember': 'themeEmber',
};

/// Loads and parses the built-in presets from [bundle] (or the root bundle).
///
/// A plain unit test may run without a Flutter services binding; in that case
/// there is no asset bundle and an empty list is returned. Once a binding
/// exists, a missing or malformed asset is an explicit error, not a silent
/// fallback.
Future<List<ThemePreset>> loadBuiltInThemePresets({AssetBundle? bundle}) async {
  final resolved = bundle ?? _rootBundleIfBound();
  if (resolved == null) return const <ThemePreset>[];
  // Read the bytes directly: the default root bundle caches `loadString`
  // futures, which is unsafe across independent test zones.
  final data = await resolved.load(builtInThemesAssetPath);
  final source = utf8.decode(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
  return parseBuiltInThemePresets(source);
}

AssetBundle? _rootBundleIfBound() {
  try {
    ServicesBinding.instance;
    return rootBundle;
  } on Object {
    return null;
  }
}

/// Parses the theme-document array into the three built-in presets.
///
/// Each preset inherits from `base`, then combines its `-day` and `-night`
/// variants into `palettes.light`/`palettes.dark`. Shared spacing, geometry,
/// density and base typography are mapped once and apply to both brightnesses.
List<ThemePreset> parseBuiltInThemePresets(String source) {
  final decoded = jsonDecode(source);
  final Object? raw = decoded is List
      ? decoded
      : decoded is Map && decoded['themes'] is List
      ? decoded['themes']
      : null;
  if (raw is! List) {
    throw const FormatException(
      'the theme asset must be an array of theme documents',
    );
  }
  final documents = <String, Map<String, Object?>>{};
  for (final entry in raw) {
    final document = _stringMap(entry);
    final id = document?['id'];
    if (document == null || id is! String || id.isEmpty) {
      throw const FormatException('every theme document needs a string id');
    }
    documents[id] = document;
  }
  Map<String, Object?> effective(String id, [Set<String>? stack]) {
    final document = documents[id];
    if (document == null) {
      throw FormatException('theme "$id" is missing from the asset');
    }
    final parent = document['parent'];
    if (parent == null) return document;
    if (parent is! String) {
      throw FormatException('theme "$id" has a non-string parent');
    }
    final chain = stack ?? <String>{};
    if (!chain.add(id)) {
      throw FormatException('theme inheritance cycle at "$id"');
    }
    final resolved = _deepMerge(effective(parent, chain), document);
    chain.remove(id);
    return resolved;
  }

  final presets = <ThemePreset>[];
  for (final id in builtInThemePresetIds) {
    final dayId = '$id-day';
    final nightId = '$id-night';
    if (!documents.containsKey(dayId) || !documents.containsKey(nightId)) {
      throw FormatException('preset "$id" needs "$dayId" and "$nightId"');
    }
    final day = effective(dayId);
    final night = effective(nightId);
    presets.add(
      ThemePreset(
        id: id,
        labelKey: builtInThemeLabelKeys[id]!,
        defaults: <String, Object?>{
          ..._sharedTokens(night),
          'palettes': <String, Object?>{
            'light': _paletteMap(day),
            'dark': _paletteMap(night),
          },
        },
      ),
    );
  }
  return presets;
}

/// Maps the aiui token roles from one effective theme document.
///
/// `tertiary` maps to the aiui `info` role (the Material tertiary role); the
/// missing `on_primary`/`on_secondary`/`on_error` roles are derived with the
/// WCAG rule. `focus_ring`/`link` have no token role yet and are ignored.
Map<String, Object?> _paletteMap(Map<String, Object?> document) {
  final colors = _stringMap(document['colors']) ?? const <String, Object?>{};
  final palette = <String, Object?>{};
  void copy(String source, String target) {
    final value = colors[source];
    if (value is String && aiuiParseColor(value) != null) {
      palette[target] = value;
    }
  }

  void deriveOn(String source, String target) {
    final fill = aiuiParseColor(colors[source]);
    if (fill != null) palette[target] = aiuiEncodeColor(aiuiOnColor(fill));
  }

  copy('primary', 'primary');
  copy('secondary', 'secondary');
  copy('tertiary', 'info');
  for (final role in const <String>[
    'background',
    'on_background',
    'surface',
    'on_surface',
    'surface_variant',
    'on_surface_variant',
    'outline',
    'error',
    'success',
    'warning',
  ]) {
    copy(role, role);
  }
  deriveOn('primary', 'on_primary');
  deriveOn('secondary', 'on_secondary');
  deriveOn('error', 'on_error');
  return palette;
}

/// Shared, brightness-independent token values from the effective document.
Map<String, Object?> _sharedTokens(Map<String, Object?> document) {
  final tokens = <String, Object?>{};
  final spacing = _stringMap(document['spacing']);
  if (spacing != null) {
    final mapped = <String, Object?>{
      for (final entry in _spacingRoles.entries)
        if (spacing[entry.key] is num) entry.value: spacing[entry.key],
    };
    if (mapped.isNotEmpty) tokens['spacing'] = mapped;
  }
  final shape = _stringMap(document['shape']);
  if (shape != null) {
    final mapped = <String, Object?>{
      for (final entry in _shapeRoles.entries)
        if (shape[entry.key] is num) entry.value: shape[entry.key],
      if (shape['border_width'] is num) 'border_width': shape['border_width'],
    };
    if (mapped.isNotEmpty) tokens['geometry'] = mapped;
  }
  final typography = _stringMap(document['typography']);
  final body = _stringMap(_stringMap(typography?['roles'])?['body']);
  if (body != null) {
    final mapped = <String, Object?>{
      if (body['size'] is num) 'base_font_size': body['size'],
      if (body['line_height'] is num) 'line_height': body['line_height'],
    };
    if (mapped.isNotEmpty) tokens['typography'] = mapped;
  }
  final density = _stringMap(document['flutter'])?['density'];
  if (density is String && density.isNotEmpty) tokens['density'] = density;
  return tokens;
}

const Map<String, String> _spacingRoles = <String, String>{
  'xs': 'extra_small',
  'sm': 'small',
  'md': 'medium',
  'lg': 'large',
  'xl': 'extra_large',
  'panel_gap': 'panel_gap',
};

const Map<String, String> _shapeRoles = <String, String>{
  'radius_sm': 'radius_small',
  'radius_md': 'radius_medium',
  'radius_lg': 'radius_large',
};

Map<String, Object?> _deepMerge(
  Map<String, Object?> base,
  Map<String, Object?> overlay,
) {
  final merged = <String, Object?>{...base};
  for (final entry in overlay.entries) {
    final existing = _stringMap(merged[entry.key]);
    final incoming = _stringMap(entry.value);
    merged[entry.key] = existing != null && incoming != null
        ? _deepMerge(existing, incoming)
        : entry.value;
  }
  return merged;
}

Map<String, Object?>? _stringMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return null;
}
