import 'package:aiui/presentation/theme/aiui_tokens.dart';
import 'package:aiui_sdk/aiui_sdk.dart' show ThemeBrightness;
import 'package:aiset_flutter/aiset_flutter.dart' show AisetColors, AisetTheme;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The settings screen embeds aiset's `AisetEditor`, which reads `AisetTheme`
// from the ambient `ThemeData`. Both brightnesses must carry the extension and
// derive its colors from the same `ColorScheme` the theme builds, so the
// editor follows the aiui palette with no separate mapping (SPEC §16.2;
// `proposal_ui_update1.md` §11).
void main() {
  group('aiui ThemeData carries the aiset editor theme', () {
    for (final (brightness, themeBrightness) in <(Brightness, ThemeBrightness)>[
      (Brightness.light, ThemeBrightness.light),
      (Brightness.dark, ThemeBrightness.dark),
    ]) {
      test('$brightness derives AisetTheme from the built ColorScheme', () {
        final tokens = AiuiTokens.builtIn(themeBrightness);
        final data = tokens.toThemeData(brightness);

        final aiset = data.extension<AisetTheme>();
        expect(aiset, isNotNull,
            reason: 'the editor must find an AisetTheme extension');

        final scheme = data.colorScheme;
        expect(aiset!.colors.accent, scheme.primary);
        expect(aiset.colors.shellBackground, scheme.surface);
        expect(aiset.colors.error, scheme.error);
        expect(aiset.colors.fieldText, scheme.onSurface);
        expect(aiset.colors.secondaryText, scheme.onSurfaceVariant);
        expect(aiset.colors.border, scheme.outline);
        expect(aiset.colors.disabledText, scheme.outlineVariant);
        expect(aiset.colors.revealHighlight, scheme.surfaceContainerHigh);

        // The individual facets are registered as well, matching the umbrella.
        expect(data.extension<AisetColors>(), equals(aiset.colors));
      });
    }
  });
}
