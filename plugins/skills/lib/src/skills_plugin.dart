/// The skills plugin: adds the server skills editor to the main menu.
///
/// The plugin imports only `aiui_sdk` and Flutter. Its server bytes go through
/// the SDK [ServerAccess] service resolved in `start`, never through an app
/// import or its own HTTP client.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

import 'skills_l10n.dart';
import 'skills_screen.dart';

/// Creates the skills plugin (the generated `plugin.yaml` factory).
AiuiPlugin createSkillsPlugin() => SkillsPlugin();

/// Server skills editor plugin (stage 1).
final class SkillsPlugin implements AiuiPlugin {
  /// Creates the plugin.
  SkillsPlugin();

  ServerAccess? _access;

  @override
  String get id => 'skills';

  @override
  void register(AiuiRegistry registry) {
    registry.addMenuItem(
      const MenuItem(
        id: 'skills.menu',
        labelKey: 'skills.menuTitle',
        route: 'skills',
        icon: 'auto_stories',
        order: 20,
      ),
    );
    registry.registerScreen('skills', _buildScreen);
    for (final bundle in skillsArbBundles) {
      registry.registerLocalization(bundle);
    }
  }

  @override
  Future<void> start(AiuiContext context) async {
    try {
      _access = context.services.get<ServerAccess>();
    } on StateError {
      // Embeddings without the server-access seam still register the screen;
      // it shows the explicit "sign in to a server" notice.
      _access = null;
    }
  }

  @override
  Future<void> dispose() async {
    _access = null;
  }

  Object _buildScreen(ScreenContext context) => SkillsScreen(access: _access);
}
