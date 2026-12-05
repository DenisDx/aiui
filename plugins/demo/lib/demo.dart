/// Demo plugin entrypoint (SPEC §12).
///
/// The generated `lib/generated/plugins.g.dart` calls [createDemoPlugin] and
/// hands the instance to the registry in the build-time order.
library;

import 'src/demo_plugin.dart';

export 'src/current_time_tool.dart' show demoTimeToolHandler, demoTimeToolSpec;
export 'src/demo_l10n.dart' show demoArbBundles;
export 'src/demo_plugin.dart' show DemoPlugin, createDemoPlugin;
export 'src/demo_settings.dart'
    show demoBranchPath, demoPluginId, demoSettingsContribution;
