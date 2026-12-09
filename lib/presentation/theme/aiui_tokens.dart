/// Semantic design tokens of the aiui presentation layer (SPEC §16.2).
///
/// Components never use unrelated numeric or colour constants: they read the
/// ambient [AiuiTokens] (registered as a [ThemeExtension] on [ThemeData]) and
/// use named roles (`spacing.medium`, `palette.primary`, `geometry.radiusSmall`).
/// The token set is projected into a Material 3 [ColorScheme] and [TextTheme]
/// so standard widgets follow the same look, and into an aiset-flutter
/// `AisetTheme` so the embedded settings editor does too (SPEC §16.2).
///
/// The canonical transport between configuration, presets and the `ui.theme`
/// hook is a flat token map (see [AiuiTokenKeys]); [AiuiTokens.fromFlatMap]
/// builds the typed set from it with built-in fallbacks.
library;

// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetTheme;
import 'package:aiset_flutter/aiset_flutter.dart'
    show
        AisetDensity,
        AisetMotion,
        AisetRadii,
        AisetSpacing,
        AisetTypography;
import 'package:aiui_sdk/aiui_sdk.dart' show ThemeBrightness;

/// Flat token names shared by configuration, presets and the `ui.theme` hook.
///
/// The `ui` configuration branch is nested (`spacing.medium`,
/// `palettes.light.primary`); [AiuiTokens.flatFromConfiguration] flattens the
/// selected brightness into these names. A plugin preset or the hook uses the
/// same names, so one token vocabulary covers every source.
abstract final class AiuiTokenKeys {
  /// `spacing.<step>` keys.
  static const String spacingNone = 'spacing.none';
  static const String spacingExtraSmall = 'spacing.extra_small';
  static const String spacingSmall = 'spacing.small';
  static const String spacingMedium = 'spacing.medium';
  static const String spacingLarge = 'spacing.large';
  static const String spacingExtraLarge = 'spacing.extra_large';

  /// Inter-panel gap of the main workspace grid.
  static const String spacingPanelGap = 'spacing.panel_gap';

  /// `density`.
  static const String density = 'density';

  /// `typography.<field>` keys.
  static const String typographyBaseFontSize = 'typography.base_font_size';
  static const String typographyTextScale = 'typography.text_scale';
  static const String typographyLineHeight = 'typography.line_height';
  static const String typographyRespectSystemTextScaling =
      'typography.respect_system_text_scaling';

  /// `palette.<role>` keys (already resolved for one brightness).
  static const List<String> colorRoles = <String>[
    'primary',
    'on_primary',
    'secondary',
    'on_secondary',
    'background',
    'on_background',
    'surface',
    'on_surface',
    'surface_variant',
    'on_surface_variant',
    'outline',
    'info',
    'success',
    'warning',
    'error',
  ];

  /// `geometry.<field>` keys.
  static const String radiusSmall = 'geometry.radius_small';
  static const String radiusMedium = 'geometry.radius_medium';
  static const String radiusLarge = 'geometry.radius_large';
  static const String borderWidth = 'geometry.border_width';

  /// `motion.<field>` keys.
  static const String motionEnabled = 'motion.enabled';
  static const String motionRespectSystemReducedMotion =
      'motion.respect_system_reduced_motion';
  static const String motionDurationScale = 'motion.duration_scale';

  /// `layout.<field>` keys.
  static const String mediumMinWidth = 'layout.medium_min_width';
  static const String expandedMinWidth = 'layout.expanded_min_width';
  static const String contentMaxWidth = 'layout.content_max_width';
  static const String conversationMaxWidth = 'layout.conversation_max_width';
  static const String secondaryPanelWidth = 'layout.secondary_panel_width';

  /// `conversation.<field>` keys.
  static const String showTimestamps = 'conversation.show_timestamps';
  static const String showSpeakerLabels = 'conversation.show_speaker_labels';
  static const String showAudioDescriptions =
      'conversation.show_audio_descriptions';
  static const String showTechnicalDetails =
      'conversation.show_technical_details';
}

/// Spacing scale (logical pixels).
@immutable
final class AiuiSpacing {
  /// Creates a spacing scale.
  const AiuiSpacing({
    this.none = 0,
    this.extraSmall = 4,
    this.small = 8,
    this.medium = 16,
    this.large = 24,
    this.extraLarge = 32,
    double? panelGap,
  }) : panelGap = panelGap ?? small;

  /// No spacing.
  final double none;

  /// Extra-small step.
  final double extraSmall;

  /// Small step.
  final double small;

  /// Medium (default) step.
  final double medium;

  /// Large step.
  final double large;

  /// Extra-large step.
  final double extraLarge;

  /// Gap between panels of the main workspace; defaults to [small].
  final double panelGap;

  /// Returns a copy with selected steps replaced.
  AiuiSpacing copyWith({
    double? none,
    double? extraSmall,
    double? small,
    double? medium,
    double? large,
    double? extraLarge,
    double? panelGap,
  }) => AiuiSpacing(
    none: none ?? this.none,
    extraSmall: extraSmall ?? this.extraSmall,
    small: small ?? this.small,
    medium: medium ?? this.medium,
    large: large ?? this.large,
    extraLarge: extraLarge ?? this.extraLarge,
    panelGap: panelGap ?? this.panelGap,
  );

  /// Linearly interpolates two scales.
  AiuiSpacing lerp(AiuiSpacing other, double t) => AiuiSpacing(
    none: _lerpDouble(none, other.none, t),
    extraSmall: _lerpDouble(extraSmall, other.extraSmall, t),
    small: _lerpDouble(small, other.small, t),
    medium: _lerpDouble(medium, other.medium, t),
    large: _lerpDouble(large, other.large, t),
    extraLarge: _lerpDouble(extraLarge, other.extraLarge, t),
    panelGap: _lerpDouble(panelGap, other.panelGap, t),
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiSpacing &&
      other.none == none &&
      other.extraSmall == extraSmall &&
      other.small == small &&
      other.medium == medium &&
      other.large == large &&
      other.extraLarge == extraLarge &&
      other.panelGap == panelGap;

  @override
  int get hashCode =>
      Object.hash(none, extraSmall, small, medium, large, extraLarge, panelGap);
}

/// The semantic palette roles of SPEC §16.2.
@immutable
final class AiuiPalette {
  /// Creates a palette from explicit role colours.
  const AiuiPalette({
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.onSecondary,
    required this.background,
    required this.onBackground,
    required this.surface,
    required this.onSurface,
    required this.surfaceVariant,
    required this.onSurfaceVariant,
    required this.outline,
    required this.info,
    required this.success,
    required this.warning,
    required this.error,
  });

  /// Builds the built-in light palette.
  factory AiuiPalette.light() => const AiuiPalette(
    primary: Color(0xFF365FDB),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF526078),
    onSecondary: Color(0xFFFFFFFF),
    background: Color(0xFFF7F8FA),
    onBackground: Color(0xFF18202B),
    surface: Color(0xFFFFFFFF),
    onSurface: Color(0xFF18202B),
    surfaceVariant: Color(0xFFE9EDF3),
    onSurfaceVariant: Color(0xFF465163),
    outline: Color(0xFF758195),
    info: Color(0xFF2458B8),
    success: Color(0xFF237A43),
    warning: Color(0xFF8A5800),
    error: Color(0xFFB3261E),
  );

  /// Builds the built-in dark palette.
  factory AiuiPalette.dark() => const AiuiPalette(
    primary: Color(0xFF9BB4FF),
    onPrimary: Color(0xFF0A1B3D),
    secondary: Color(0xFFB9C6E3),
    onSecondary: Color(0xFF20293A),
    background: Color(0xFF12161C),
    onBackground: Color(0xFFE4E8EF),
    surface: Color(0xFF1A1F27),
    onSurface: Color(0xFFE4E8EF),
    surfaceVariant: Color(0xFF2C333E),
    onSurfaceVariant: Color(0xFFC2C8D4),
    outline: Color(0xFF8B94A3),
    info: Color(0xFF8FB4FF),
    success: Color(0xFF6FD39A),
    warning: Color(0xFFF0C36A),
    error: Color(0xFFFFB4AB),
  );

  /// Brand primary.
  final Color primary;

  /// Foreground on [primary].
  final Color onPrimary;

  /// Secondary brand role.
  final Color secondary;

  /// Foreground on [secondary].
  final Color onSecondary;

  /// Page background.
  final Color background;

  /// Foreground on [background].
  final Color onBackground;

  /// Component surface.
  final Color surface;

  /// Foreground on [surface].
  final Color onSurface;

  /// Muted surface.
  final Color surfaceVariant;

  /// Foreground on [surfaceVariant].
  final Color onSurfaceVariant;

  /// Borders and separators.
  final Color outline;

  /// Informational state.
  final Color info;

  /// Success state.
  final Color success;

  /// Warning state.
  final Color warning;

  /// Error state.
  final Color error;

  /// Returns a copy with selected roles replaced.
  AiuiPalette copyWith({
    Color? primary,
    Color? onPrimary,
    Color? secondary,
    Color? onSecondary,
    Color? background,
    Color? onBackground,
    Color? surface,
    Color? onSurface,
    Color? surfaceVariant,
    Color? onSurfaceVariant,
    Color? outline,
    Color? info,
    Color? success,
    Color? warning,
    Color? error,
  }) => AiuiPalette(
    primary: primary ?? this.primary,
    onPrimary: onPrimary ?? this.onPrimary,
    secondary: secondary ?? this.secondary,
    onSecondary: onSecondary ?? this.onSecondary,
    background: background ?? this.background,
    onBackground: onBackground ?? this.onBackground,
    surface: surface ?? this.surface,
    onSurface: onSurface ?? this.onSurface,
    surfaceVariant: surfaceVariant ?? this.surfaceVariant,
    onSurfaceVariant: onSurfaceVariant ?? this.onSurfaceVariant,
    outline: outline ?? this.outline,
    info: info ?? this.info,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    error: error ?? this.error,
  );

  /// Reads the roles named by [values] (`palette.<role>`); absent or malformed
  /// roles keep the value from [fallback] — never from the opposite theme.
  AiuiPalette resolved(
    Map<String, Object?> values, {
    required AiuiPalette fallback,
  }) {
    Color read(String role, Color current) =>
        _parseColor(values['palette.$role']) ?? current;
    return AiuiPalette(
      primary: read('primary', fallback.primary),
      onPrimary: read('on_primary', fallback.onPrimary),
      secondary: read('secondary', fallback.secondary),
      onSecondary: read('on_secondary', fallback.onSecondary),
      background: read('background', fallback.background),
      onBackground: read('on_background', fallback.onBackground),
      surface: read('surface', fallback.surface),
      onSurface: read('on_surface', fallback.onSurface),
      surfaceVariant: read('surface_variant', fallback.surfaceVariant),
      onSurfaceVariant: read('on_surface_variant', fallback.onSurfaceVariant),
      outline: read('outline', fallback.outline),
      info: read('info', fallback.info),
      success: read('success', fallback.success),
      warning: read('warning', fallback.warning),
      error: read('error', fallback.error),
    );
  }

  /// Linearly interpolates two palettes.
  AiuiPalette lerp(AiuiPalette other, double t) => AiuiPalette(
    primary: Color.lerp(primary, other.primary, t)!,
    onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
    secondary: Color.lerp(secondary, other.secondary, t)!,
    onSecondary: Color.lerp(onSecondary, other.onSecondary, t)!,
    background: Color.lerp(background, other.background, t)!,
    onBackground: Color.lerp(onBackground, other.onBackground, t)!,
    surface: Color.lerp(surface, other.surface, t)!,
    onSurface: Color.lerp(onSurface, other.onSurface, t)!,
    surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
    onSurfaceVariant: Color.lerp(onSurfaceVariant, other.onSurfaceVariant, t)!,
    outline: Color.lerp(outline, other.outline, t)!,
    info: Color.lerp(info, other.info, t)!,
    success: Color.lerp(success, other.success, t)!,
    warning: Color.lerp(warning, other.warning, t)!,
    error: Color.lerp(error, other.error, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiPalette &&
      other.primary == primary &&
      other.onPrimary == onPrimary &&
      other.secondary == secondary &&
      other.onSecondary == onSecondary &&
      other.background == background &&
      other.onBackground == onBackground &&
      other.surface == surface &&
      other.onSurface == onSurface &&
      other.surfaceVariant == surfaceVariant &&
      other.onSurfaceVariant == onSurfaceVariant &&
      other.outline == outline &&
      other.info == info &&
      other.success == success &&
      other.warning == warning &&
      other.error == error;

  @override
  int get hashCode => Object.hash(
    primary,
    onPrimary,
    secondary,
    onSecondary,
    background,
    onBackground,
    surface,
    onSurface,
    surfaceVariant,
    onSurfaceVariant,
    outline,
    info,
    success,
    warning,
    error,
  );
}

/// Typography tokens: a base size plus derived role sizes (SPEC §16.2).
@immutable
final class AiuiTypography {
  /// Creates typography tokens.
  const AiuiTypography({
    this.baseFontSize = 16,
    this.textScale = 1,
    this.lineHeight = 1.45,
    this.respectSystemTextScaling = true,
  });

  /// Base size before [textScale].
  final double baseFontSize;

  /// User text scale multiplier.
  final double textScale;

  /// Line-height factor.
  final double lineHeight;

  /// Whether the platform text scaling is applied on top.
  final bool respectSystemTextScaling;

  /// Effective body size.
  double get bodySize => baseFontSize * textScale;

  /// Heading role size.
  double get headingSize => bodySize * 1.5;

  /// Label role size.
  double get labelSize => bodySize * 0.875;

  /// Caption role size.
  double get captionSize => bodySize * 0.75;

  /// Monospace role size.
  double get monospaceSize => bodySize;

  /// Returns a copy with selected fields replaced.
  AiuiTypography copyWith({
    double? baseFontSize,
    double? textScale,
    double? lineHeight,
    bool? respectSystemTextScaling,
  }) => AiuiTypography(
    baseFontSize: baseFontSize ?? this.baseFontSize,
    textScale: textScale ?? this.textScale,
    lineHeight: lineHeight ?? this.lineHeight,
    respectSystemTextScaling:
        respectSystemTextScaling ?? this.respectSystemTextScaling,
  );

  /// Linearly interpolates two typography sets.
  AiuiTypography lerp(AiuiTypography other, double t) => AiuiTypography(
    baseFontSize: _lerpDouble(baseFontSize, other.baseFontSize, t),
    textScale: _lerpDouble(textScale, other.textScale, t),
    lineHeight: _lerpDouble(lineHeight, other.lineHeight, t),
    respectSystemTextScaling: t < 0.5
        ? respectSystemTextScaling
        : other.respectSystemTextScaling,
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiTypography &&
      other.baseFontSize == baseFontSize &&
      other.textScale == textScale &&
      other.lineHeight == lineHeight &&
      other.respectSystemTextScaling == respectSystemTextScaling;

  @override
  int get hashCode => Object.hash(
    baseFontSize,
    textScale,
    lineHeight,
    respectSystemTextScaling,
  );
}

/// Geometry tokens: corner radii and border width.
@immutable
final class AiuiGeometry {
  /// Creates geometry tokens.
  const AiuiGeometry({
    this.radiusSmall = 6,
    this.radiusMedium = 12,
    this.radiusLarge = 20,
    this.borderWidth = 1,
  });

  /// Small corner radius.
  final double radiusSmall;

  /// Medium corner radius.
  final double radiusMedium;

  /// Large corner radius.
  final double radiusLarge;

  /// Border width.
  final double borderWidth;

  /// Returns a copy with selected fields replaced.
  AiuiGeometry copyWith({
    double? radiusSmall,
    double? radiusMedium,
    double? radiusLarge,
    double? borderWidth,
  }) => AiuiGeometry(
    radiusSmall: radiusSmall ?? this.radiusSmall,
    radiusMedium: radiusMedium ?? this.radiusMedium,
    radiusLarge: radiusLarge ?? this.radiusLarge,
    borderWidth: borderWidth ?? this.borderWidth,
  );

  /// Linearly interpolates two geometry sets.
  AiuiGeometry lerp(AiuiGeometry other, double t) => AiuiGeometry(
    radiusSmall: _lerpDouble(radiusSmall, other.radiusSmall, t),
    radiusMedium: _lerpDouble(radiusMedium, other.radiusMedium, t),
    radiusLarge: _lerpDouble(radiusLarge, other.radiusLarge, t),
    borderWidth: _lerpDouble(borderWidth, other.borderWidth, t),
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiGeometry &&
      other.radiusSmall == radiusSmall &&
      other.radiusMedium == radiusMedium &&
      other.radiusLarge == radiusLarge &&
      other.borderWidth == borderWidth;

  @override
  int get hashCode =>
      Object.hash(radiusSmall, radiusMedium, radiusLarge, borderWidth);
}

/// Density level (SPEC §16.2). It changes element sizes but never shrinks touch
/// targets below the Material minimum.
enum AiuiDensity {
  /// Roomy rows.
  comfortable('comfortable', VisualDensity.comfortable, 1.15),

  /// The default.
  standard('standard', VisualDensity.standard, 1.0),

  /// Dense rows.
  compact('compact', VisualDensity.compact, 0.85);

  const AiuiDensity(this.wireName, this.visualDensity, this.scale);

  /// Value stored in `ui.density`.
  final String wireName;

  /// Material density for standard components.
  final VisualDensity visualDensity;

  /// Multiplier applied to spacing where density should matter.
  final double scale;

  /// Parses a stored density value, defaulting to [standard].
  static AiuiDensity parse(Object? value) {
    for (final density in values) {
      if (density.wireName == value) return density;
    }
    return standard;
  }

  /// Resolves a `density` token.
  static AiuiDensity fromFlat(Map<String, Object?> values) =>
      parse(values[AiuiTokenKeys.density]);
}

/// Motion tokens (SPEC §16.2).
@immutable
final class AiuiMotion {
  /// Creates motion tokens.
  const AiuiMotion({
    this.enabled = true,
    this.respectSystemReducedMotion = true,
    this.durationScale = 1,
  });

  /// Whether animations are used.
  final bool enabled;

  /// Whether the platform reduced-motion flag is honoured.
  final bool respectSystemReducedMotion;

  /// Duration multiplier.
  final double durationScale;

  /// Returns a copy with selected fields replaced.
  AiuiMotion copyWith({
    bool? enabled,
    bool? respectSystemReducedMotion,
    double? durationScale,
  }) => AiuiMotion(
    enabled: enabled ?? this.enabled,
    respectSystemReducedMotion:
        respectSystemReducedMotion ?? this.respectSystemReducedMotion,
    durationScale: durationScale ?? this.durationScale,
  );

  /// Linearly interpolates two motion sets.
  AiuiMotion lerp(AiuiMotion other, double t) => AiuiMotion(
    enabled: t < 0.5 ? enabled : other.enabled,
    respectSystemReducedMotion: t < 0.5
        ? respectSystemReducedMotion
        : other.respectSystemReducedMotion,
    durationScale: _lerpDouble(durationScale, other.durationScale, t),
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiMotion &&
      other.enabled == enabled &&
      other.respectSystemReducedMotion == respectSystemReducedMotion &&
      other.durationScale == durationScale;

  @override
  int get hashCode =>
      Object.hash(enabled, respectSystemReducedMotion, durationScale);
}

/// Responsive breakpoints and content widths (SPEC §16.1).
@immutable
final class AiuiLayout {
  /// Creates layout tokens.
  const AiuiLayout({
    this.mediumMinWidth = 720,
    this.expandedMinWidth = 1200,
    this.contentMaxWidth = 1440,
    this.conversationMaxWidth = 800,
    this.secondaryPanelWidth = 320,
  });

  /// Width at which the medium layout starts.
  final double mediumMinWidth;

  /// Width at which the expanded layout starts.
  final double expandedMinWidth;

  /// Maximum content width on very wide screens.
  final double contentMaxWidth;

  /// Maximum conversation text width.
  final double conversationMaxWidth;

  /// Width of the secondary panel.
  final double secondaryPanelWidth;

  /// Chooses a breakpoint from the available width — not the platform name.
  AiuiBreakpoint breakpointFor(double width) {
    if (width >= expandedMinWidth) return AiuiBreakpoint.expanded;
    if (width >= mediumMinWidth) return AiuiBreakpoint.medium;
    return AiuiBreakpoint.compact;
  }

  /// Returns a copy with selected fields replaced.
  AiuiLayout copyWith({
    double? mediumMinWidth,
    double? expandedMinWidth,
    double? contentMaxWidth,
    double? conversationMaxWidth,
    double? secondaryPanelWidth,
  }) => AiuiLayout(
    mediumMinWidth: mediumMinWidth ?? this.mediumMinWidth,
    expandedMinWidth: expandedMinWidth ?? this.expandedMinWidth,
    contentMaxWidth: contentMaxWidth ?? this.contentMaxWidth,
    conversationMaxWidth: conversationMaxWidth ?? this.conversationMaxWidth,
    secondaryPanelWidth: secondaryPanelWidth ?? this.secondaryPanelWidth,
  );

  /// Linearly interpolates two layout sets.
  AiuiLayout lerp(AiuiLayout other, double t) => AiuiLayout(
    mediumMinWidth: _lerpDouble(mediumMinWidth, other.mediumMinWidth, t),
    expandedMinWidth: _lerpDouble(expandedMinWidth, other.expandedMinWidth, t),
    contentMaxWidth: _lerpDouble(contentMaxWidth, other.contentMaxWidth, t),
    conversationMaxWidth: _lerpDouble(
      conversationMaxWidth,
      other.conversationMaxWidth,
      t,
    ),
    secondaryPanelWidth: _lerpDouble(
      secondaryPanelWidth,
      other.secondaryPanelWidth,
      t,
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiLayout &&
      other.mediumMinWidth == mediumMinWidth &&
      other.expandedMinWidth == expandedMinWidth &&
      other.contentMaxWidth == contentMaxWidth &&
      other.conversationMaxWidth == conversationMaxWidth &&
      other.secondaryPanelWidth == secondaryPanelWidth;

  @override
  int get hashCode => Object.hash(
    mediumMinWidth,
    expandedMinWidth,
    contentMaxWidth,
    conversationMaxWidth,
    secondaryPanelWidth,
  );
}

/// The three adaptive layouts of SPEC §16.1.
enum AiuiBreakpoint {
  /// One main area; extra panels become separate screens, tabs or drawers.
  compact,

  /// Main area plus an optional secondary panel.
  medium,

  /// Navigation, dialogue and secondary panels at once.
  expanded,
}

/// Conversation display flags (SPEC §16.2).
@immutable
final class AiuiConversation {
  /// Creates conversation flags.
  const AiuiConversation({
    this.showTimestamps = false,
    this.showSpeakerLabels = true,
    this.showAudioDescriptions = true,
    this.showTechnicalDetails = false,
  });

  /// Whether message timestamps are shown.
  final bool showTimestamps;

  /// Whether speaker labels are shown.
  final bool showSpeakerLabels;

  /// Whether audio descriptions are shown.
  final bool showAudioDescriptions;

  /// Whether technical details are shown.
  final bool showTechnicalDetails;

  /// Returns a copy with selected fields replaced.
  AiuiConversation copyWith({
    bool? showTimestamps,
    bool? showSpeakerLabels,
    bool? showAudioDescriptions,
    bool? showTechnicalDetails,
  }) => AiuiConversation(
    showTimestamps: showTimestamps ?? this.showTimestamps,
    showSpeakerLabels: showSpeakerLabels ?? this.showSpeakerLabels,
    showAudioDescriptions: showAudioDescriptions ?? this.showAudioDescriptions,
    showTechnicalDetails: showTechnicalDetails ?? this.showTechnicalDetails,
  );

  /// Linearly interpolates two flag sets.
  AiuiConversation lerp(AiuiConversation other, double t) => AiuiConversation(
    showTimestamps: t < 0.5 ? showTimestamps : other.showTimestamps,
    showSpeakerLabels: t < 0.5 ? showSpeakerLabels : other.showSpeakerLabels,
    showAudioDescriptions: t < 0.5
        ? showAudioDescriptions
        : other.showAudioDescriptions,
    showTechnicalDetails: t < 0.5
        ? showTechnicalDetails
        : other.showTechnicalDetails,
  );

  @override
  bool operator ==(Object other) =>
      other is AiuiConversation &&
      other.showTimestamps == showTimestamps &&
      other.showSpeakerLabels == showSpeakerLabels &&
      other.showAudioDescriptions == showAudioDescriptions &&
      other.showTechnicalDetails == showTechnicalDetails;

  @override
  int get hashCode => Object.hash(
    showTimestamps,
    showSpeakerLabels,
    showAudioDescriptions,
    showTechnicalDetails,
  );
}

/// The complete semantic token set (SPEC §16.2).
///
/// Registered on [ThemeData.extensions] so every component resolves exactly one
/// token source; also projected into [ColorScheme]/[TextTheme] and an
/// aiset-flutter `AisetTheme`.
@immutable
final class AiuiTokens extends ThemeExtension<AiuiTokens> {
  /// Creates a token set.
  const AiuiTokens({
    required this.spacing,
    required this.palette,
    required this.typography,
    required this.geometry,
    required this.density,
    required this.motion,
    required this.layout,
    required this.conversation,
  });

  /// Built-in tokens for [brightness].
  factory AiuiTokens.builtIn(ThemeBrightness brightness) {
    final dark = brightness == ThemeBrightness.dark;
    return AiuiTokens(
      spacing: const AiuiSpacing(),
      palette: dark ? AiuiPalette.dark() : AiuiPalette.light(),
      typography: const AiuiTypography(),
      geometry: const AiuiGeometry(),
      density: AiuiDensity.standard,
      motion: const AiuiMotion(),
      layout: const AiuiLayout(),
      conversation: const AiuiConversation(),
    );
  }

  /// Flattens the configured `ui` branch into the token transport map.
  ///
  /// Missing roles are omitted so the built-in palette of the SAME brightness
  /// stays in force; the opposite palette is never consulted (SPEC §16.2).
  static Map<String, Object?> flatFromConfiguration(
    Map<String, Object?> ui, {
    required ThemeBrightness brightness,
  }) {
    final flat = <String, Object?>{};
    void copyGroup(String group, Map<String, Object?>? source) {
      if (source == null) return;
      for (final entry in source.entries) {
        flat['$group.${entry.key}'] = entry.value;
      }
    }

    copyGroup('spacing', _map(ui['spacing']));
    final palettes = _map(ui['palettes']);
    copyGroup(
      'palette',
      _map(palettes?[brightness == ThemeBrightness.dark ? 'dark' : 'light']),
    );
    copyGroup('typography', _map(ui['typography']));
    copyGroup('geometry', _map(ui['geometry']));
    copyGroup('motion', _map(ui['motion']));
    copyGroup('layout', _map(ui['layout']));
    copyGroup('conversation', _map(ui['conversation']));
    final density = ui['density'];
    if (density is String) flat[AiuiTokenKeys.density] = density;
    return flat;
  }

  /// Flattens a plugin preset's `defaults` map.
  ///
  /// A preset may use the same nested shape as the `ui` branch or supply flat
  /// token names directly; both forms are accepted so a plugin can keep a
  /// minimal map.
  static Map<String, Object?> flatFromPresetDefaults(
    Map<String, Object?> defaults, {
    required ThemeBrightness brightness,
  }) {
    final flat = <String, Object?>{};
    final nestedGroups = <String>{
      'spacing',
      'palettes',
      'typography',
      'geometry',
      'motion',
      'layout',
      'conversation',
    };
    if (defaults.keys.any(nestedGroups.contains) ||
        defaults.containsKey('density')) {
      flat.addAll(flatFromConfiguration(defaults, brightness: brightness));
    }
    for (final entry in defaults.entries) {
      if (nestedGroups.contains(entry.key)) continue;
      if (entry.key == 'density') {
        if (entry.value is String) flat[AiuiTokenKeys.density] = entry.value;
        continue;
      }
      if (entry.key.contains('.') && _isKnownTokenName(entry.key)) {
        flat[entry.key] = entry.value;
      }
    }
    return flat;
  }

  /// Builds typed tokens from [values] over [fallback] (same brightness).
  factory AiuiTokens.fromFlatMap(
    Map<String, Object?> values, {
    required ThemeBrightness brightness,
    AiuiTokens? fallback,
  }) {
    final base = fallback ?? AiuiTokens.builtIn(brightness);
    double read(String key, double current) {
      final value = values[key];
      if (value is num && value >= 0) return value.toDouble();
      return current;
    }

    bool readBool(String key, bool current) {
      final value = values[key];
      return value is bool ? value : current;
    }

    String readString(String key, String current) {
      final value = values[key];
      return value is String ? value : current;
    }

    final spacing = base.spacing.copyWith(
      none: read(AiuiTokenKeys.spacingNone, base.spacing.none),
      extraSmall: read(
        AiuiTokenKeys.spacingExtraSmall,
        base.spacing.extraSmall,
      ),
      small: read(AiuiTokenKeys.spacingSmall, base.spacing.small),
      medium: read(AiuiTokenKeys.spacingMedium, base.spacing.medium),
      large: read(AiuiTokenKeys.spacingLarge, base.spacing.large),
      extraLarge: read(
        AiuiTokenKeys.spacingExtraLarge,
        base.spacing.extraLarge,
      ),
      panelGap: read(AiuiTokenKeys.spacingPanelGap, base.spacing.panelGap),
    );
    final typography = base.typography.copyWith(
      baseFontSize: read(
        AiuiTokenKeys.typographyBaseFontSize,
        base.typography.baseFontSize,
      ),
      textScale: read(
        AiuiTokenKeys.typographyTextScale,
        base.typography.textScale,
      ),
      lineHeight: read(
        AiuiTokenKeys.typographyLineHeight,
        base.typography.lineHeight,
      ),
      respectSystemTextScaling: readBool(
        AiuiTokenKeys.typographyRespectSystemTextScaling,
        base.typography.respectSystemTextScaling,
      ),
    );
    final geometry = base.geometry.copyWith(
      radiusSmall: read(AiuiTokenKeys.radiusSmall, base.geometry.radiusSmall),
      radiusMedium: read(
        AiuiTokenKeys.radiusMedium,
        base.geometry.radiusMedium,
      ),
      radiusLarge: read(AiuiTokenKeys.radiusLarge, base.geometry.radiusLarge),
      borderWidth: read(AiuiTokenKeys.borderWidth, base.geometry.borderWidth),
    );
    final motion = base.motion.copyWith(
      enabled: readBool(AiuiTokenKeys.motionEnabled, base.motion.enabled),
      respectSystemReducedMotion: readBool(
        AiuiTokenKeys.motionRespectSystemReducedMotion,
        base.motion.respectSystemReducedMotion,
      ),
      durationScale: read(
        AiuiTokenKeys.motionDurationScale,
        base.motion.durationScale,
      ),
    );
    final layout = base.layout.copyWith(
      mediumMinWidth: read(
        AiuiTokenKeys.mediumMinWidth,
        base.layout.mediumMinWidth,
      ),
      expandedMinWidth: read(
        AiuiTokenKeys.expandedMinWidth,
        base.layout.expandedMinWidth,
      ),
      contentMaxWidth: read(
        AiuiTokenKeys.contentMaxWidth,
        base.layout.contentMaxWidth,
      ),
      conversationMaxWidth: read(
        AiuiTokenKeys.conversationMaxWidth,
        base.layout.conversationMaxWidth,
      ),
      secondaryPanelWidth: read(
        AiuiTokenKeys.secondaryPanelWidth,
        base.layout.secondaryPanelWidth,
      ),
    );
    final conversation = base.conversation.copyWith(
      showTimestamps: readBool(
        AiuiTokenKeys.showTimestamps,
        base.conversation.showTimestamps,
      ),
      showSpeakerLabels: readBool(
        AiuiTokenKeys.showSpeakerLabels,
        base.conversation.showSpeakerLabels,
      ),
      showAudioDescriptions: readBool(
        AiuiTokenKeys.showAudioDescriptions,
        base.conversation.showAudioDescriptions,
      ),
      showTechnicalDetails: readBool(
        AiuiTokenKeys.showTechnicalDetails,
        base.conversation.showTechnicalDetails,
      ),
    );
    return AiuiTokens(
      spacing: spacing,
      palette: base.palette.resolved(values, fallback: base.palette),
      typography: typography,
      geometry: geometry,
      density: _parseDensity(
        readString(AiuiTokenKeys.density, base.density.wireName),
      ),
      motion: motion,
      layout: layout,
      conversation: conversation,
    );
  }

  /// Spacing scale.
  final AiuiSpacing spacing;

  /// Colour roles for the resolved brightness.
  final AiuiPalette palette;

  /// Typography tokens.
  final AiuiTypography typography;

  /// Geometry tokens.
  final AiuiGeometry geometry;

  /// Density level.
  final AiuiDensity density;

  /// Motion tokens.
  final AiuiMotion motion;

  /// Responsive layout tokens.
  final AiuiLayout layout;

  /// Conversation display flags.
  final AiuiConversation conversation;

  /// Flattens these tokens into the transport map used by presets and hooks.
  Map<String, Object?> toFlatMap() {
    final flat = <String, Object?>{
      AiuiTokenKeys.spacingNone: spacing.none,
      AiuiTokenKeys.spacingExtraSmall: spacing.extraSmall,
      AiuiTokenKeys.spacingSmall: spacing.small,
      AiuiTokenKeys.spacingMedium: spacing.medium,
      AiuiTokenKeys.spacingLarge: spacing.large,
      AiuiTokenKeys.spacingExtraLarge: spacing.extraLarge,
      AiuiTokenKeys.spacingPanelGap: spacing.panelGap,
      AiuiTokenKeys.density: density.wireName,
      AiuiTokenKeys.typographyBaseFontSize: typography.baseFontSize,
      AiuiTokenKeys.typographyTextScale: typography.textScale,
      AiuiTokenKeys.typographyLineHeight: typography.lineHeight,
      AiuiTokenKeys.typographyRespectSystemTextScaling:
          typography.respectSystemTextScaling,
      AiuiTokenKeys.radiusSmall: geometry.radiusSmall,
      AiuiTokenKeys.radiusMedium: geometry.radiusMedium,
      AiuiTokenKeys.radiusLarge: geometry.radiusLarge,
      AiuiTokenKeys.borderWidth: geometry.borderWidth,
      AiuiTokenKeys.motionEnabled: motion.enabled,
      AiuiTokenKeys.motionRespectSystemReducedMotion:
          motion.respectSystemReducedMotion,
      AiuiTokenKeys.motionDurationScale: motion.durationScale,
      AiuiTokenKeys.mediumMinWidth: layout.mediumMinWidth,
      AiuiTokenKeys.expandedMinWidth: layout.expandedMinWidth,
      AiuiTokenKeys.contentMaxWidth: layout.contentMaxWidth,
      AiuiTokenKeys.conversationMaxWidth: layout.conversationMaxWidth,
      AiuiTokenKeys.secondaryPanelWidth: layout.secondaryPanelWidth,
      AiuiTokenKeys.showTimestamps: conversation.showTimestamps,
      AiuiTokenKeys.showSpeakerLabels: conversation.showSpeakerLabels,
      AiuiTokenKeys.showAudioDescriptions: conversation.showAudioDescriptions,
      AiuiTokenKeys.showTechnicalDetails: conversation.showTechnicalDetails,
    };
    for (final entry in <String, Color>{
      'primary': palette.primary,
      'on_primary': palette.onPrimary,
      'secondary': palette.secondary,
      'on_secondary': palette.onSecondary,
      'background': palette.background,
      'on_background': palette.onBackground,
      'surface': palette.surface,
      'on_surface': palette.onSurface,
      'surface_variant': palette.surfaceVariant,
      'on_surface_variant': palette.onSurfaceVariant,
      'outline': palette.outline,
      'info': palette.info,
      'success': palette.success,
      'warning': palette.warning,
      'error': palette.error,
    }.entries) {
      flat['palette.${entry.key}'] = _encodeColor(entry.value);
    }
    return flat;
  }

  /// The ambient tokens of [context], or the built-in light set when a tree
  /// carries none (widget tests and bare pumping stay total).
  static AiuiTokens of(BuildContext context) =>
      Theme.of(context).extension<AiuiTokens>() ??
      AiuiTokens.builtIn(ThemeBrightness.light);

  /// Projects the palette into a Material 3 [ColorScheme].
  ///
  /// The token model has no container roles yet (see `spec_ui_theme.md` §5.1),
  /// so the Material container colours are derived as a low-opacity tint of the
  /// matching role over [AiuiPalette.surface]. Standard widgets (message
  /// bubbles, chips, cards) therefore keep a coherent look instead of falling
  /// back to a full-strength role colour.
  ColorScheme toColorScheme(Brightness brightness) {
    Color tint(Color role, [double alpha = 0.14]) =>
        Color.alphaBlend(role.withValues(alpha: alpha), palette.surface);
    final primaryContainer = tint(palette.primary);
    // Secondary (tonal) containers are tinted more strongly than the other
    // containers: at 14% a tonal button is nearly indistinguishable from the
    // light surface, so the secondary role gets a clearly visible fill.
    final secondaryContainer = tint(palette.secondary, 0.28);
    final tertiaryContainer = tint(palette.info);
    final errorContainer = tint(palette.error, 0.16);
    final surfaceContainer = Color.alphaBlend(
      palette.surfaceVariant.withValues(alpha: 0.55),
      palette.surface,
    );
    return ColorScheme(
      brightness: brightness,
      primary: palette.primary,
      onPrimary: palette.onPrimary,
      secondary: palette.secondary,
      onSecondary: palette.onSecondary,
      tertiary: palette.info,
      onTertiary: _onColor(palette.info),
      error: palette.error,
      onError: _onColor(palette.error),
      surface: palette.surface,
      onSurface: palette.onSurface,
      surfaceContainerHighest: palette.surfaceVariant,
      onSurfaceVariant: palette.onSurfaceVariant,
      outline: palette.outline,
      outlineVariant: palette.outline.withValues(alpha: 0.5),
    ).copyWith(
      primaryContainer: primaryContainer,
      onPrimaryContainer: _onColor(primaryContainer),
      secondaryContainer: secondaryContainer,
      onSecondaryContainer: _onColor(secondaryContainer),
      tertiaryContainer: tertiaryContainer,
      onTertiaryContainer: _onColor(tertiaryContainer),
      errorContainer: errorContainer,
      onErrorContainer: _onColor(errorContainer),
      surfaceContainerLow: surfaceContainer,
      surfaceContainer: surfaceContainer,
      surfaceContainerHigh: palette.surfaceVariant,
      inverseSurface: palette.onSurface,
      onInverseSurface: palette.surface,
      inversePrimary: palette.primary,
      surfaceTint: palette.primary,
    );
  }

  /// Projects typography into a Material 3 [TextTheme].
  TextTheme toTextTheme() {
    final color = palette.onSurface;
    TextStyle style(double size, FontWeight weight) => TextStyle(
      fontSize: size,
      height: typography.lineHeight,
      fontWeight: weight,
      color: color,
    );
    return TextTheme(
      displayLarge: style(typography.headingSize * 1.4, FontWeight.w700),
      displayMedium: style(typography.headingSize * 1.2, FontWeight.w700),
      displaySmall: style(typography.headingSize, FontWeight.w700),
      headlineLarge: style(typography.headingSize, FontWeight.w700),
      headlineMedium: style(typography.headingSize * 0.95, FontWeight.w600),
      headlineSmall: style(typography.headingSize * 0.9, FontWeight.w600),
      titleLarge: style(typography.headingSize * 0.85, FontWeight.w600),
      titleMedium: style(typography.bodySize * 1.05, FontWeight.w600),
      titleSmall: style(typography.bodySize * 0.95, FontWeight.w600),
      bodyLarge: style(typography.bodySize, FontWeight.w400),
      bodyMedium: style(typography.bodySize, FontWeight.w400),
      bodySmall: style(typography.captionSize, FontWeight.w400),
      labelLarge: style(typography.labelSize, FontWeight.w500),
      labelMedium: style(typography.labelSize * 0.95, FontWeight.w500),
      labelSmall: style(typography.captionSize, FontWeight.w500),
    );
  }

  /// Projects these tokens into a Material 3 [ThemeData].
  ///
  /// The aiset-flutter `AisetTheme` extension is registered as well, so the
  /// embedded settings editor follows the host theme without resetting its
  /// draft (SPEC §16.2).
  ThemeData toThemeData(Brightness brightness) {
    final scheme = toColorScheme(brightness);
    final textTheme = toTextTheme();
    final aisetTheme = toAisetTheme(scheme);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: palette.background,
      visualDensity: density.visualDensity,
      extensions: <ThemeExtension<dynamic>>[
        this,
        aisetTheme,
        aisetTheme.colors,
        aisetTheme.typography,
        aisetTheme.spacing,
        aisetTheme.radii,
        aisetTheme.density,
        aisetTheme.motion,
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.surface,
        foregroundColor: palette.onSurface,
        elevation: 0,
      ),
      dividerTheme: DividerThemeData(
        color: palette.outline.withValues(alpha: 0.5),
        thickness: geometry.borderWidth,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.onSurfaceVariant,
        textColor: palette.onSurface,
        contentPadding: EdgeInsets.symmetric(
          horizontal: spacing.medium * density.scale,
          vertical: spacing.extraSmall * density.scale,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(geometry.radiusSmall),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(geometry.radiusMedium),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(geometry.radiusSmall),
        ),
      ),
    );
  }

  /// Derives an aiset-flutter [AisetTheme] so the settings editor follows the
  /// same host theme (SPEC §16.2) without resetting its draft.
  ///
  /// The colors come from [AisetTheme.fromColorScheme] over [scheme] — the same
  /// scheme this theme builds — so the editor tracks the host palette; the
  /// typography, spacing, radii, density and motion facets are tuned to the
  /// aiui tokens.
  AisetTheme toAisetTheme(ColorScheme scheme) {
    final colors = AisetTheme.fromColorScheme(
      scheme,
      revealHighlight: scheme.surfaceContainerHigh,
    ).colors;
    final typographyFacet = const AisetTypography().copyWith(
      caption: TextStyle(fontSize: typography.captionSize),
      captionEmphasized: TextStyle(
        fontSize: typography.captionSize,
        fontWeight: FontWeight.w600,
      ),
      label: TextStyle(fontSize: typography.labelSize),
      field: TextStyle(fontSize: typography.bodySize),
      control: TextStyle(fontSize: typography.labelSize),
      sectionHeader: TextStyle(
        fontSize: typography.labelSize,
        fontWeight: FontWeight.w600,
      ),
    );
    final spacingFacet = const AisetSpacing().copyWith(
      edge: spacing.small * density.scale,
      inset: spacing.small * density.scale,
      gutter: spacing.medium * density.scale,
      chipGap: spacing.extraSmall * density.scale,
      controlGap: spacing.extraSmall * density.scale,
      buttonGap: spacing.small * density.scale,
      glyphGap: spacing.extraSmall * density.scale,
      fieldPadding: spacing.extraSmall * density.scale,
      fieldVertical: spacing.extraSmall * density.scale,
      bannerPadding: spacing.small * density.scale,
      rowGap: spacing.extraSmall * density.scale,
      formGap: spacing.small * density.scale,
      micro: spacing.none,
      chipPadding: spacing.extraSmall * density.scale,
    );
    final radiiFacet = const AisetRadii().copyWith(
      chip: geometry.radiusSmall,
      button: geometry.radiusSmall,
      borderWidth: geometry.borderWidth,
    );
    final densityFacet = AisetDensity(
      // The public constructor exposes the shipped room; density scales it.
    ).copyWith(rowVertical: spacing.extraSmall * density.scale);
    final motionFacet = const AisetMotion().copyWith(
      revealHighlight: scaledDuration(const Duration(milliseconds: 200)),
      themeFade: scaledDuration(kThemeAnimationDuration),
    );
    return AisetTheme(
      colors: colors,
      typography: typographyFacet,
      spacing: spacingFacet,
      radii: radiiFacet,
      density: densityFacet,
      motion: motionFacet,
    );
  }

  /// Palette roles whose foreground/background pair is under the WCAG AA
  /// contrast for body text (SPEC §16.4 "warning for problematic colours").
  ///
  /// Tokens are never rejected for contrast: the user may still preview and
  /// correct them, but the settings panel shows a visible warning.
  List<String> get lowContrastRoles {
    final pairs = <(String, Color, Color)>[
      ('primary', primaryRole, onPrimaryRole),
      ('secondary', secondaryRole, onSecondaryRole),
      ('background', backgroundRole, onBackgroundRole),
      ('surface', surfaceRole, onSurfaceRole),
      ('surface_variant', surfaceVariantRole, onSurfaceVariantRole),
      ('error', errorRole, onErrorRole),
    ];
    return <String>[
      for (final (name, background, foreground) in pairs)
        if (_contrastRatio(background, foreground) < 4.5) name,
    ];
  }

  Color get primaryRole => palette.primary;
  Color get onPrimaryRole => palette.onPrimary;
  Color get secondaryRole => palette.secondary;
  Color get onSecondaryRole => palette.onSecondary;
  Color get backgroundRole => palette.background;
  Color get onBackgroundRole => palette.onBackground;
  Color get surfaceRole => palette.surface;
  Color get onSurfaceRole => palette.onSurface;
  Color get surfaceVariantRole => palette.surfaceVariant;
  Color get onSurfaceVariantRole => palette.onSurfaceVariant;
  Color get errorRole => palette.error;
  Color get onErrorRole => _onColor(palette.error);

  /// Applies [motion] to a base duration.
  Duration scaledDuration(Duration base) {
    if (!motion.enabled) return Duration.zero;
    return Duration(
      microseconds: (base.inMicroseconds * motion.durationScale).round(),
    );
  }

  @override
  AiuiTokens copyWith({
    AiuiSpacing? spacing,
    AiuiPalette? palette,
    AiuiTypography? typography,
    AiuiGeometry? geometry,
    AiuiDensity? density,
    AiuiMotion? motion,
    AiuiLayout? layout,
    AiuiConversation? conversation,
  }) => AiuiTokens(
    spacing: spacing ?? this.spacing,
    palette: palette ?? this.palette,
    typography: typography ?? this.typography,
    geometry: geometry ?? this.geometry,
    density: density ?? this.density,
    motion: motion ?? this.motion,
    layout: layout ?? this.layout,
    conversation: conversation ?? this.conversation,
  );

  @override
  AiuiTokens lerp(covariant AiuiTokens? other, double t) {
    if (other == null) return this;
    return AiuiTokens(
      spacing: spacing.lerp(other.spacing, t),
      palette: palette.lerp(other.palette, t),
      typography: typography.lerp(other.typography, t),
      geometry: geometry.lerp(other.geometry, t),
      density: t < 0.5 ? density : other.density,
      motion: motion.lerp(other.motion, t),
      layout: layout.lerp(other.layout, t),
      conversation: conversation.lerp(other.conversation, t),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AiuiTokens &&
      other.spacing == spacing &&
      other.palette == palette &&
      other.typography == typography &&
      other.geometry == geometry &&
      other.density == density &&
      other.motion == motion &&
      other.layout == layout &&
      other.conversation == conversation;

  @override
  int get hashCode => Object.hash(
    spacing,
    palette,
    typography,
    geometry,
    density,
    motion,
    layout,
    conversation,
  );
}

/// Parses a token colour (`#RRGGBB`, `#AARRGGBB`, an ARGB int or a [Color]).
Color? aiuiParseColor(Object? value) => _parseColor(value);

/// The WCAG-friendly foreground for [fill] (`black` or `white`), used to derive
/// `on_*` roles that a theme document omits (`spec_ui_theme.md` §7).
Color aiuiOnColor(Color fill) => _onColor(fill);

/// Encodes a colour in the `#AARRGGBB` token form.
String aiuiEncodeColor(Color color) => _encodeColor(color);

const Set<String> _flatTokenNames = <String>{
  AiuiTokenKeys.spacingNone,
  AiuiTokenKeys.spacingExtraSmall,
  AiuiTokenKeys.spacingSmall,
  AiuiTokenKeys.spacingMedium,
  AiuiTokenKeys.spacingLarge,
  AiuiTokenKeys.spacingExtraLarge,
  AiuiTokenKeys.spacingPanelGap,
  AiuiTokenKeys.density,
  AiuiTokenKeys.typographyBaseFontSize,
  AiuiTokenKeys.typographyTextScale,
  AiuiTokenKeys.typographyLineHeight,
  AiuiTokenKeys.typographyRespectSystemTextScaling,
  AiuiTokenKeys.radiusSmall,
  AiuiTokenKeys.radiusMedium,
  AiuiTokenKeys.radiusLarge,
  AiuiTokenKeys.borderWidth,
  AiuiTokenKeys.motionEnabled,
  AiuiTokenKeys.motionRespectSystemReducedMotion,
  AiuiTokenKeys.motionDurationScale,
  AiuiTokenKeys.mediumMinWidth,
  AiuiTokenKeys.expandedMinWidth,
  AiuiTokenKeys.contentMaxWidth,
  AiuiTokenKeys.conversationMaxWidth,
  AiuiTokenKeys.secondaryPanelWidth,
  AiuiTokenKeys.showTimestamps,
  AiuiTokenKeys.showSpeakerLabels,
  AiuiTokenKeys.showAudioDescriptions,
  AiuiTokenKeys.showTechnicalDetails,
};

bool _isKnownTokenName(String name) =>
    _flatTokenNames.contains(name) ||
    AiuiTokenKeys.colorRoles.any((role) => name == 'palette.$role');

AiuiDensity _parseDensity(String wireName) {
  for (final density in AiuiDensity.values) {
    if (density.wireName == wireName) return density;
  }
  return AiuiDensity.standard;
}

Map<String, Object?>? _map(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return null;
}

/// Parses a `#RRGGBB`/`#AARRGGBB` string, an ARGB int or a [Color].
Color? _parseColor(Object? value) {
  if (value is Color) return value;
  if (value is int) return Color(value);
  if (value is! String) return null;
  var text = value.trim();
  if (!text.startsWith('#')) return null;
  text = text.substring(1);
  if (text.length == 6) text = 'FF$text';
  if (text.length != 8) return null;
  final parsed = int.tryParse(text, radix: 16);
  return parsed == null ? null : Color(parsed);
}

String _encodeColor(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

double _lerpDouble(double a, double b, double t) => a + (b - a) * t;

/// WCAG 2.x contrast ratio of [a] and [b].
double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// WCAG-aware foreground for [fill] (the same rule Material 3 needs for the
/// `on*` roles the palette does not state explicitly).
Color _onColor(Color fill) {
  final luminance = fill.computeLuminance();
  final withBlack = (luminance + 0.05) / 0.05;
  final withWhite = 1.05 / (luminance + 0.05);
  return withBlack >= withWhite
      ? const Color(0xFF000000)
      : const Color(0xFFFFFFFF);
}
