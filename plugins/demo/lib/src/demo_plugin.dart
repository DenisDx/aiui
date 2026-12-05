/// The demo plugin: exercises every SPEC §12 extension point.
///
/// Extension points used:
/// * `context.build` hook — replace only the codex via `copyWith` and call
///   `next`, so the standard builder still adds tools and memory (DEMO-01/02);
/// * `SettingsContribution` branch `plugins.demo.settings` (DEMO-03);
/// * `addMenuItem` + `registerScreen` codices editor (DEMO-04);
/// * `registerTool` `get_current_time` (DEMO-05);
/// * `registerTheme` preset `demo` + the `ui.theme` hook (DEMO-07);
/// * `registerLocalization` namespaced ARB bundles (DEMO-08).
///
/// The plugin imports only `aiui_sdk` and Flutter; it never imports aiui
/// application sources (DEMO-06).
library;

import 'package:aiui_sdk/aiui_sdk.dart';

import 'current_time_tool.dart';
import 'demo_l10n.dart';
import 'demo_screen.dart';
import 'demo_settings.dart';

/// Creates the demo plugin (the generated `plugin.yaml` factory).
AiuiPlugin createDemoPlugin() => DemoPlugin();

/// The demonstration plugin.
final class DemoPlugin implements AiuiPlugin {
  /// Creates the plugin; [clock] is injectable for deterministic tool results.
  DemoPlugin({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  PluginSettingsAccess? _settings;

  @override
  String get id => demoPluginId;

  @override
  void register(AiuiRegistry registry) {
    registry.registerSettings(demoSettingsContribution);
    registry.registerTool(demoTimeToolSpec, demoTimeToolHandler(_clock));
    registry.hook(HookPoints.contextBuild, _onContextBuild);
    registry.hook(HookPoints.uiTheme, _onTheme);
    registry.addMenuItem(
      const MenuItem(
        id: 'demo.codices',
        labelKey: 'demo.menuTitle',
        route: 'demo/codices',
        icon: 'extension',
        order: 10,
      ),
    );
    registry.registerScreen('demo/codices', _buildScreen);
    registry.registerTheme(_demoThemePreset);
    for (final bundle in demoArbBundles) {
      registry.registerLocalization(bundle);
    }
  }

  @override
  Future<void> start(AiuiContext context) async {
    try {
      _settings = context.services.get<PluginSettingsAccess>();
    } on StateError {
      // Embeddings that do not register the settings seam still get a working
      // plugin with descriptor defaults.
      _settings = null;
    }
  }

  @override
  Future<void> dispose() async {
    _settings = null;
  }

  Object _buildScreen(ScreenContext context) =>
      DemoCodicesScreen(access: _settings);

  bool get _featureEnabled {
    final branch = _settings?.readBranch(demoBranchPath);
    final enabled = branch?['enabled'];
    return enabled is bool ? enabled : true;
  }

  /// The user codex selected for new sessions, or `null` for the default.
  CodexSpec? _selectedCodex() {
    if (!_featureEnabled) return null;
    final branch = _settings?.readBranch(demoBranchPath);
    if (branch == null) return null;
    final codices = branch['codices'];
    final selected = branch['selected'];
    if (codices is! List || selected is! int) return null;
    if (selected < 0 || selected >= codices.length) return null;
    final instructions = codices[selected];
    if (instructions is! String || instructions.trim().isEmpty) return null;
    return CodexSpec(
      id: 'demo.user.$selected',
      systemInstructions: instructions,
      role: 'user_demo_codex',
      responseStyle: 'follow_user_request',
      languagePolicy: 'follow_user_language',
      kind: CodexKind.assistant,
    );
  }

  /// Changes only the `codex` field and delegates to the standard builder.
  Future<ContextResult> _onContextBuild(
    ContextInput input,
    Future<ContextResult> Function(ContextInput) next,
  ) {
    final codex = _selectedCodex();
    if (codex == null) return next(input);
    return next(input.copyWith(codex: codex));
  }

  /// Adjusts one accent token after the configuration and every preset.
  Future<ThemeResult> _onTheme(
    ThemeInput input,
    Future<ThemeResult> Function(ThemeInput) next,
  ) async {
    final result = await next(input);
    if (!_featureEnabled) return result;
    final accent = input.brightness == ThemeBrightness.dark
        ? '#4DD0C4'
        : '#00897B';
    return result.copyWith(
      tokens: result.tokens.withToken('palette.secondary', accent),
    );
  }
}

const ThemePreset _demoThemePreset = ThemePreset(
  id: 'demo',
  labelKey: 'demo.themePreset',
  defaults: <String, Object?>{
    'palettes': <String, Object?>{
      'light': <String, Object?>{
        'primary': '#6A1B9A',
        'secondary': '#00897B',
        'surface': '#FBF7FF',
      },
      'dark': <String, Object?>{
        'primary': '#D0A9F5',
        'secondary': '#4DD0C4',
        'surface': '#1A1025',
      },
    },
  },
);
