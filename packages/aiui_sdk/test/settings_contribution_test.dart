import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('a plugin settings contribution keeps its owner and fields', () {
    final registry = AiuiRegistryImpl(logChains: false);
    const contribution = SettingsContribution(
      path: 'plugins.demo.settings',
      fragments: <SettingsFragment>[
        SettingsFragment(
          source: "{ root: { type: 'string' } }",
          mount: '/root/children/plugins/children/demo/children/settings',
        ),
      ],
      defaults: <String, Object?>{
        'plugins': <String, Object?>{
          'demo': <String, Object?>{
            'settings': <String, Object?>{'greeting': 'hi'},
          },
        },
      },
      migrations: <SettingsMigration>[
        SettingsMigration(fromVersion: 0, step: _bumpVersion),
      ],
    );

    final host = AiuiPluginHost(registry);
    registry.addPlugin(_SettingsPlugin(contribution));
    host.registerAll();
    host.freeze();

    final registrations = registry.settingsBranchRegistrations;
    expect(registrations, hasLength(1));
    final registration = registrations.single;
    expect(registration.pluginId, 'demo');
    expect(registration.branch, same(contribution));
    expect(registration.branch.path, 'plugins.demo.settings');

    final branch = registration.branch as SettingsContribution;
    expect(branch.fragments.single.mount, contains('/settings'));
    expect(branch.fragments.single.source, contains("type: 'string'"));
    expect(branch.defaults['plugins'], isA<Map<String, Object?>>());
    expect(branch.migrations.single.fromVersion, 0);
    expect(
      branch.migrations.single.step('{ schema_version: 0 }'),
      contains('schema_version: 1'),
    );
  });

  test('settings branches keep registration order with their owner ids', () {
    final registry = AiuiRegistryImpl(logChains: false);
    const first = SettingsContribution(path: 'plugins.first.settings');
    const second = SettingsContribution(path: 'plugins.second.settings');
    final host = AiuiPluginHost(registry);
    registry.addPlugin(_SettingsPlugin(first, id: 'first'));
    registry.addPlugin(_SettingsPlugin(second, id: 'second'));
    host.registerAll();
    host.freeze();

    expect(
      registry.settingsBranchRegistrations.map((entry) => entry.pluginId),
      <String>['first', 'second'],
    );
    expect(
      registry.settingsBranchRegistrations.map((entry) => entry.branch.path),
      <String>['plugins.first.settings', 'plugins.second.settings'],
    );
  });
}

String _bumpVersion(String source) =>
    source.replaceFirst('schema_version: 0', 'schema_version: 1');

final class _SettingsPlugin implements AiuiPlugin {
  const _SettingsPlugin(this.contribution, {this.id = 'demo'});

  final SettingsContribution contribution;

  @override
  final String id;

  @override
  void register(AiuiRegistry registry) =>
      registry.registerSettings(contribution);

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}
