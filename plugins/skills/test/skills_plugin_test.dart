// Plugin registration: menu item, screen, localization and ServerAccess.

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skills_package/skills.dart';

import 'fake_skills_server.dart';

void main() {
  test('registers menu, screen and five localization bundles', () async {
    final access = FakeSkillsServer();
    final registry = AiuiRegistryImpl();
    registry.registerStandardService<ServerAccess>(() => access);
    aiuiRegisterPlugin(registry, createSkillsPlugin());
    final host = AiuiPluginHost(registry);
    host.registerAll();
    host.freeze();
    await host.startAll(AiuiContextImpl(services: registry, locale: 'en'));

    final menu = registry.menuItems.single;
    expect(menu.id, 'skills.menu');
    expect(menu.labelKey, 'skills.menuTitle');
    expect(menu.route, 'skills');

    final screen = registry.screens.single;
    expect(screen.route, 'skills');
    final built = screen.builder(const ScreenContext(route: 'skills'));
    expect(built, isA<SkillsScreen>());
    expect((built as SkillsScreen).access, same(access));

    expect(
      registry.localizationBundles.map((bundle) => bundle.locale),
      containsAll(<String>['en', 'ru', 'zh', 'zh-Hans', 'yue']),
    );
    expect(
      registry.localizationBundles.every(
        (bundle) => bundle.namespace == 'skills',
      ),
      isTrue,
    );

    await host.disposeAll();
  });
}
