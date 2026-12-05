/// The demo plugin's settings branch (SPEC §12.2).
///
/// The branch is `plugins.demo.settings` and contains the plugin's own
/// `enabled` flag, the user codices and the selected index (`-1` = default).
/// The `plugins.demo.enabled` flag next to it is the host runtime enable
/// (SPEC §11.2, F-2); this branch controls the plugin's features while it runs.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Plugin id; matches `plugin.yaml` and `plugins.<id>.enabled`.
const String demoPluginId = 'demo';

/// Configuration branch of the demo plugin.
const String demoBranchPath = 'plugins.demo.settings';

const String _enabledMount =
    '/root/children/plugins/children/demo/children/settings/children/enabled';
const String _codicesMount =
    '/root/children/plugins/children/demo/children/settings/children/codices';
const String _selectedMount =
    '/root/children/plugins/children/demo/children/settings/children/selected';

/// Descriptor fragments and defaults of the demo branch.
///
/// Each fragment declares one field; the host mounts them into the main
/// configuration descriptor under `plugins.demo.settings`.
const SettingsContribution demoSettingsContribution = SettingsContribution(
  path: demoBranchPath,
  fragments: <SettingsFragment>[
    SettingsFragment(
      source:
          "{ root: { type: 'bool', title: 'Enable demo features', "
          "description: 'When on, the demo hook, time tool and theme accent are active.', "
          "default: true, apply: 'restart' } }",
      mount: _enabledMount,
    ),
    SettingsFragment(
      source:
          "{ root: { type: 'array', title: 'Demo codices', "
          "description: 'User codices selectable for new sessions.', "
          "apply: 'restart', children: { type: 'string', max_length: 65536 } } }",
      mount: _codicesMount,
    ),
    SettingsFragment(
      source:
          "{ root: { type: 'int', title: 'Selected demo codex', "
          "description: 'Index of the active codex; -1 keeps the default codex.', "
          "default: -1, minimum: -1, apply: 'restart' } }",
      mount: _selectedMount,
    ),
  ],
  defaults: <String, Object?>{
    'plugins': <String, Object?>{
      'demo': <String, Object?>{
        'settings': <String, Object?>{
          'enabled': true,
          'codices': <Object?>[],
          'selected': -1,
        },
      },
    },
  },
);
