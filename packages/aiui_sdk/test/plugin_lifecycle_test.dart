import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// Plugin recording the lifecycle calls it receives.
final class _RecordingPlugin implements AiuiPlugin {
  _RecordingPlugin(this.id, this.events);

  @override
  final String id;

  final List<String> events;

  @override
  void register(AiuiRegistry registry) {
    events.add('$id:register');
  }

  @override
  Future<void> start(AiuiContext context) async {
    events.add('$id:start');
  }

  @override
  Future<void> dispose() async {
    events.add('$id:dispose');
  }
}

void main() {
  test(
    'lifecycle order is register all, freeze, start all, dispose all',
    () async {
      final events = <String>[];
      final registry = AiuiRegistryImpl(logChains: false);
      final host = AiuiPluginHost(registry);
      registry
        ..addPlugin(_RecordingPlugin('a', events))
        ..addPlugin(_RecordingPlugin('b', events));

      host.registerAll();
      expect(events, <String>['a:register', 'b:register']);
      expect(registry.isFrozen, isFalse);

      host.freeze();
      expect(registry.isFrozen, isTrue);

      await host.startAll(
        AiuiContextImpl(services: registry.services, locale: 'en'),
      );
      expect(events, <String>[
        'a:register',
        'b:register',
        'a:start',
        'b:start',
      ]);

      await host.disposeAll();
      await host.disposeAll();
      expect(events, <String>[
        'a:register',
        'b:register',
        'a:start',
        'b:start',
        'b:dispose',
        'a:dispose',
      ]);
    },
  );

  test('start before freeze and freeze before register are rejected', () async {
    final registry = AiuiRegistryImpl(logChains: false);
    final host = AiuiPluginHost(registry);

    expect(
      () => host.freeze(),
      throwsStateError,
      reason: 'registration must run first',
    );
    expect(
      () => host.startAll(AiuiContextImpl(services: registry.services)),
      throwsStateError,
    );
  });

  test('a plugin cannot register after the registry is frozen', () {
    final registry = AiuiRegistryImpl(logChains: false);
    final host = AiuiPluginHost(registry);
    registry.addPlugin(_RecordingPlugin('a', <String>[]));
    host.registerAll();
    host.freeze();

    expect(() => registry.beginPluginRegistration('late', 1), throwsStateError);
  });

  test('plugins are sealed before registration starts', () {
    final registry = AiuiRegistryImpl(logChains: false);
    final host = AiuiPluginHost(registry);
    registry.addPlugin(_RecordingPlugin('a', <String>[]));
    host.registerAll();

    expect(
      () => registry.addPlugin(_RecordingPlugin('b', <String>[])),
      throwsStateError,
    );
  });

  test('duplicate plugin ids are rejected', () {
    final registry = AiuiRegistryImpl(logChains: false);
    registry.addPlugin(_RecordingPlugin('a', <String>[]));
    expect(
      () => registry.addPlugin(_RecordingPlugin('a', <String>[])),
      throwsStateError,
    );
  });

  test('generated registration helper requires a plugin catalog', () {
    expect(
      () => aiuiRegisterPlugin(
        _RegistryOnly(),
        _RecordingPlugin('a', <String>[]),
      ),
      throwsArgumentError,
    );
  });
}

/// A registry that is not a plugin catalog.
final class _RegistryOnly implements AiuiRegistry {
  @override
  AiuiServices get services => throw UnimplementedError();

  @override
  void addMenuItem(MenuItem item, {int priority = 0}) {}

  @override
  void hook<I, O>(HookPoint<I, O> point, HookFn<I, O> fn, {int priority = 0}) {}

  @override
  void overrideService<T>(T Function(T base) factory, {int priority = 0}) {}

  @override
  void overrideWidget(String slot, SlotBuilder builder, {int priority = 0}) {}

  @override
  void registerCodex(CodexSpec codex) {}

  @override
  void registerEventHandler(String pluginId, EventHandlerFn fn) {}

  @override
  void registerLocalization(ArbBundle bundle) {}

  @override
  void registerNode(String kind, NodeFactoryFn factory, {int priority = 0}) {}

  @override
  void registerProvider(
    String kind,
    ProviderFactoryFn factory, {
    int priority = 0,
  }) {}

  @override
  void registerScreen(String route, ScreenBuilder builder) {}

  @override
  void registerSettings(SettingsBranch branch) {}

  @override
  void registerTheme(ThemePreset preset, {int priority = 0}) {}

  @override
  void registerTool(ToolSpec spec, ToolHandler handler, {int priority = 0}) {}
}
