/// Theme resolution (SPEC §16.3).
///
/// Resolution order: built-in defaults → selected preset → effective `ui`
/// values (the main document wins over plugin defaults) → `ThemeProvider`
/// (whose standard implementation runs the `ui.theme` hook last). The result is
/// recomputed live whenever the one `AppConfig` changes; no separate theme store
/// exists.
library;

// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../../settings/app_config_schema.dart';
import 'aiui_tokens.dart';

/// The standard [ThemeProvider]: runs the `ui.theme` hook over the tokens.
final class AiuiHookThemeProvider implements ThemeProvider {
  /// Creates the provider over the application registry.
  const AiuiHookThemeProvider(this.registry);

  /// Registry that owns the hook chain.
  final AiuiRegistryImpl registry;

  @override
  Future<ThemeTokens> resolve(
    ThemeTokens tokens,
    ThemeBrightness brightness,
  ) async {
    final result = await registry.runHook<ThemeInput, ThemeResult>(
      HookPoints.uiTheme,
      ThemeInput(tokens: tokens, brightness: brightness),
      (input) => ThemeResult(tokens: input.tokens),
    );
    return result.tokens;
  }
}

/// Resolves the effective design tokens for one brightness.
final class AiuiThemeResolver {
  /// Creates a resolver over [registry].
  const AiuiThemeResolver(this.registry);

  /// The application registry (presets, `ui.theme` hook, ThemeProvider).
  final AiuiRegistryImpl registry;

  /// Resolves tokens for [brightness] from [values].
  ///
  /// The selected preset contributes defaults first, then the effective `ui`
  /// values override them, so user values always win over a preset
  /// (SPEC §16.3). The provider runs last so a plugin hook has the final word.
  Future<AiuiTokens> resolve({
    required AppConfigValues values,
    required ThemeBrightness brightness,
    Map<String, Object?>? userUi,
  }) async {
    final builtIn = AiuiTokens.builtIn(brightness);
    final flat = <String, Object?>{...builtIn.toFlatMap()};
    final selectedId = values.uiThemePreset;
    if (selectedId.isNotEmpty && selectedId != 'default') {
      ThemePreset? selected;
      for (final preset in registry.themePresets) {
        if (preset.id == selectedId) {
          selected = preset;
          break;
        }
      }
      if (selected != null) {
        flat.addAll(
          AiuiTokens.flatFromPresetDefaults(
            selected.defaults,
            brightness: brightness,
          ),
        );
      }
    }
    // Only explicitly stored `ui` values override a preset; descriptor
    // defaults must not do so (otherwise a preset could never change a role).
    // When no stored document is available the effective values are the best
    // fallback.
    flat.addAll(
      AiuiTokens.flatFromConfiguration(
        userUi ?? values.ui,
        brightness: brightness,
      ),
    );
    final provider = _provider();
    final resolved = await provider.resolve(ThemeTokens(flat), brightness);
    return AiuiTokens.fromFlatMap(
      resolved.values,
      brightness: brightness,
      fallback: builtIn,
    );
  }

  ThemeProvider _provider() {
    try {
      return registry.services.get<ThemeProvider>();
    } on StateError {
      // Tests and embeddings may not register the standard service; the hook
      // chain still provides the documented last-word behaviour.
      return AiuiHookThemeProvider(registry);
    }
  }
}

/// Maps the configured `ui.theme_mode` to a Material [ThemeMode].
ThemeMode themeModeFrom(String value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

/// The brightness a theme mode resolves to for a platform brightness.
Brightness resolveBrightness(ThemeMode mode, Brightness platform) =>
    switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platform,
    };
