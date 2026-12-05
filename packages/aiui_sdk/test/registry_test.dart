import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// Plugin used by the lifecycle and ordering tests.
final class _FakePlugin implements AiuiPlugin {
  _FakePlugin(this.id, {this.onRegister, required this.events});

  @override
  final String id;

  final void Function(AiuiRegistry registry)? onRegister;
  final List<String> events;

  @override
  void register(AiuiRegistry registry) {
    events.add('$id:register');
    onRegister?.call(registry);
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

/// Disposable sample service for scope tests.
final class _SampleService implements AiuiDisposable {
  _SampleService(this.name);

  final String name;
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
  }
}

/// Minimal settings branch used by the registration-surface test.
final class _SampleSettings implements SettingsBranch {
  @override
  String get path => 'plugins.sample.settings';
}

void main() {
  group('freeze (PLG-02)', () {
    test('registration after freeze is an error', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.hook(HookPoints.sessionStart, (input, next) => next(input));
      registry.freeze();

      expect(registry.isFrozen, isTrue);
      expect(
        () =>
            registry.hook(HookPoints.sessionEnd, (input, next) => next(input)),
        throwsStateError,
      );
      expect(
        () => registry.overrideService<String>((base) => '$base!'),
        throwsStateError,
      );
      expect(
        () =>
            registry.overrideWidget(SlotNames.chatWindow, (ctx, base) => base),
        throwsStateError,
      );
      expect(
        () => registry.registerNode('x', (id) => throw UnimplementedError()),
        throwsStateError,
      );
      expect(
        () => registry.registerTool(
          const ToolSpec(name: 't', description: 'd'),
          (call) async => null,
        ),
        throwsStateError,
      );
      expect(
        () => registry.addPlugin(_FakePlugin('late', events: <String>[])),
        throwsStateError,
      );
    });

    test('freezing twice is a no-op', () {
      final registry = AiuiRegistryImpl(logChains: false)..freeze();
      expect(registry.freeze, returnsNormally);
    });
  });

  group('hooks (PLG-03)', () {
    const point = HookPoint<String, String>('test.chain');

    test('a hook with next extends the standard result', () async {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.hook(point, (input, next) async {
        final result = await next(input);
        return '$result,observed';
      });

      final result = await registry.runHook(
        point,
        'start',
        (input) => '$input,standard',
      );

      expect(result, 'start,standard,observed');
    });

    test('a hook without next replaces the standard function', () async {
      final registry = AiuiRegistryImpl(logChains: false);
      var standardRan = false;
      registry.hook(point, (input, next) => 'replaced');

      final result = await registry.runHook(point, 'start', (input) {
        standardRan = true;
        return 'standard';
      });

      expect(result, 'replaced');
      expect(standardRan, isFalse);
    });

    test('the standard function runs when no hooks are registered', () async {
      final registry = AiuiRegistryImpl(logChains: false);
      final result = await registry.runHook(
        point,
        'start',
        (input) => '$input,standard',
      );
      expect(result, 'start,standard');
    });
  });

  group('hook input copyWith (PLG-04)', () {
    test('changing one parameter reaches the standard function only', () async {
      final registry = AiuiRegistryImpl(logChains: false);
      final codex = const CodexSpec(
        id: 'assistant',
        systemInstructions: 'base',
      );
      final tools = <ToolSpec>[
        const ToolSpec(name: 'web_search', description: 'search'),
      ];
      registry.hook(HookPoints.contextBuild, (input, next) {
        return next(
          input.copyWith(systemPrompt: '${input.systemPrompt} brief'),
        );
      });

      late ContextInput seen;
      final result = await registry.runHook(
        HookPoints.contextBuild,
        ContextInput(
          codex: codex,
          systemPrompt: 'system',
          tools: tools,
          memory: const <Object>['memo'],
        ),
        (input) {
          seen = input;
          return ContextResult(system: 'assembled');
        },
      );

      expect(seen.systemPrompt, 'system brief');
      expect(seen.codex, same(codex));
      expect(seen.tools, equals(tools));
      expect(seen.memory, const <Object>['memo']);
      expect(result.system, 'assembled');
    });
  });

  group('priority order (PLG-05)', () {
    const point = HookPoint<String, String>('test.priority');

    test('higher priority runs earlier and outer', () async {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.hook(point, (input, next) async {
        return '<low ${await next(input)}>';
      });
      registry.hook(point, (input, next) async {
        return '<high ${await next(input)}>';
      }, priority: 10);

      final result = await registry.runHook(point, 'x', (input) => input);

      expect(result, '<high <low x>>');
      expect(registry.hookChain('test.priority'), <String>[
        '<direct>',
        '<direct>',
      ]);
    });

    test(
      'equal priorities tie-break by plugin order, then registration',
      () async {
        final events = <String>[];
        final registry = AiuiRegistryImpl(logChains: false);
        final host = AiuiPluginHost(registry);
        host
          ..registry.addPlugin(
            _FakePlugin(
              'second',
              events: events,
              onRegister: (registry) =>
                  registry.hook(point, (input, next) async {
                    return 'second(${await next(input)})';
                  }),
            ),
          )
          ..registry.addPlugin(
            _FakePlugin(
              'first',
              events: events,
              onRegister: (registry) =>
                  registry.hook(point, (input, next) async {
                    return 'first(${await next(input)})';
                  }),
            ),
          );
        host.registerAll();

        final result = await registry.runHook(point, 'x', (input) => input);

        expect(
          result,
          'second(first(x))',
          reason: 'the plugin added first has the earlier plugin order',
        );
        expect(registry.hookChain('test.priority'), <String>[
          'second',
          'first',
        ]);
      },
    );

    test('service replacement chains tie-break by plugin order', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerStandardService<String>(() => 'core');
      final host = AiuiPluginHost(registry);
      host
        ..registry.addPlugin(
          _FakePlugin(
            'second',
            events: <String>[],
            onRegister: (registry) {
              registry.overrideService<String>((base) => '$base-second');
            },
          ),
        )
        ..registry.addPlugin(
          _FakePlugin(
            'first',
            events: <String>[],
            onRegister: (registry) {
              registry.overrideService<String>((base) => '$base-first');
            },
          ),
        );
      host.registerAll();
      host.freeze();

      expect(
        registry.services.get<String>(),
        'core-first-second',
        reason: 'the earlier plugin is the outer replacement',
      );
    });
  });

  group('service overrides (PLG-06)', () {
    test(
      'the factory gets the next lower priority and the chain ends in core',
      () {
        final registry = AiuiRegistryImpl(logChains: false);
        var coreCreations = 0;
        registry.registerStandardService<String>(() {
          coreCreations++;
          return 'core';
        });
        registry.overrideService<String>((base) => '$base-low');
        registry.overrideService<String>((base) => '$base-high', priority: 10);
        registry.freeze();

        final first = registry.services.get<String>();
        final second = registry.services.get<String>();

        expect(first, 'core-low-high');
        expect(second, same(first));
        expect(coreCreations, 1, reason: 'the service is created lazily once');
      },
    );

    test('a service is not constructed before first access', () {
      final registry = AiuiRegistryImpl(logChains: false);
      var created = 0;
      registry.registerStandardService<String>(() {
        created++;
        return 'core';
      });
      registry.freeze();

      expect(created, 0);
      expect(registry.services.get<String>(), 'core');
      expect(created, 1);
    });
  });

  group('hook errors (PLG-07)', () {
    const point = HookPoint<String, String>('test.errors');

    test('an exception is reported with the plugin id and skipped', () async {
      final reported = <RegistryError>[];
      final registry = AiuiRegistryImpl(
        logChains: false,
        errorReporter: reported.add,
      );
      final events = <String>[];
      final host = AiuiPluginHost(registry);
      host.registry
        ..addPlugin(
          _FakePlugin(
            'broken',
            events: events,
            onRegister: (registry) => registry.hook(
              point,
              (input, next) => throw StateError('boom'),
              priority: 10,
            ),
          ),
        )
        ..addPlugin(
          _FakePlugin(
            'observer',
            events: events,
            onRegister: (registry) => registry.hook(
              point,
              (input, next) async => 'observer(${await next(input)})',
            ),
          ),
        );
      host.registerAll();

      final result = await registry.runHook(point, 'x', (input) => input);

      expect(result, 'observer(x)');
      expect(reported, hasLength(1));
      expect(reported.single.kind, RegistryErrorKind.hookException);
      expect(reported.single.pluginId, 'broken');
      expect(reported.single.point, 'test.errors');
    });

    test('a timeout is reported and the chain continues', () async {
      const slowPoint = HookPoint<String, String>(
        'test.timeout',
        timeout: Duration(milliseconds: 20),
      );
      final reported = <RegistryError>[];
      final registry = AiuiRegistryImpl(
        logChains: false,
        errorReporter: reported.add,
      );
      final events = <String>[];
      final host = AiuiPluginHost(registry);
      host.registry
        ..addPlugin(
          _FakePlugin(
            'slow',
            events: events,
            onRegister: (registry) => registry.hook(
              slowPoint,
              (input, next) => Completer<String>().future,
              priority: 10,
            ),
          ),
        )
        ..addPlugin(
          _FakePlugin(
            'observer',
            events: events,
            onRegister: (registry) => registry.hook(
              slowPoint,
              (input, next) async => 'observer(${await next(input)})',
            ),
          ),
        );
      host.registerAll();

      final result = await registry.runHook(slowPoint, 'x', (input) => input);

      expect(result, 'observer(x)');
      expect(reported, hasLength(1));
      expect(reported.single.kind, RegistryErrorKind.hookTimeout);
      expect(reported.single.pluginId, 'slow');
    });

    test('a failure after calling next does not run the chain twice', () async {
      final reported = <RegistryError>[];
      final registry = AiuiRegistryImpl(
        logChains: false,
        errorReporter: reported.add,
      );
      var standardRuns = 0;
      registry.hook(point, (input, next) async {
        await next(input);
        throw StateError('after next');
      });

      final result = await registry.runHook(point, 'x', (input) {
        standardRuns++;
        return 'standard';
      });

      expect(result, 'standard');
      expect(standardRuns, 1);
      expect(reported.single.pluginId, '<direct>');
    });
  });

  group('service scopes (PLG-09)', () {
    test('session services are created per session and destroyed with it', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerStandardService<_SampleService>(
        () => _SampleService('session'),
        scope: ServiceScope.session,
      );
      registry.freeze();
      final first = AiuiSessionScope('s1');
      final second = AiuiSessionScope('s2');

      final a = registry.services.get<_SampleService>(session: first);
      final b = registry.services.get<_SampleService>(session: first);
      final c = registry.services.get<_SampleService>(session: second);

      expect(a, same(b));
      expect(a, isNot(same(c)));
      expect(a.disposed, isFalse);

      first.dispose();
      expect(a.disposed, isTrue);
      expect(c.disposed, isFalse);
      expect(
        () => registry.services.get<_SampleService>(session: first),
        throwsStateError,
      );
      expect(registry.services.get<_SampleService>(session: second), same(c));
    });

    test('a session-scoped service requires a session scope', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerStandardService<_SampleService>(
        () => _SampleService('session'),
        scope: ServiceScope.session,
      );
      registry.freeze();
      expect(() => registry.services.get<_SampleService>(), throwsStateError);
    });

    test('application services are singletons disposed with the registry', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerStandardService<_SampleService>(
        () => _SampleService('app'),
      );
      registry.freeze();

      final first = registry.services.get<_SampleService>();
      final second = registry.services.get<_SampleService>();
      expect(second, same(first));

      registry.dispose();
      expect(first.disposed, isTrue);
      expect(() => registry.services.get<_SampleService>(), throwsStateError);
    });
  });

  group('UI slots', () {
    test('the override chain wraps the core default by priority', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerStandardSlot(
        SlotNames.chatWindow,
        (context, base) => 'core',
      );
      registry.overrideWidget(
        SlotNames.chatWindow,
        (context, base) => '$base-low',
      );
      registry.overrideWidget(
        SlotNames.chatWindow,
        (context, base) => '$base-high',
        priority: 10,
      );

      final content = registry.slots.build(
        SlotNames.chatWindow,
        const SlotBuildContext(slot: SlotNames.chatWindow),
      );

      expect(content, 'core-low-high');
    });

    test('without a core default the innermost builder receives null', () {
      final registry = AiuiRegistryImpl(logChains: false);
      Object? seenBase = 'not-called';
      registry.overrideWidget(SlotNames.appMenu, (context, base) {
        seenBase = base;
        return 'menu';
      });

      final content = registry.slots.build(
        SlotNames.appMenu,
        const SlotBuildContext(slot: SlotNames.appMenu),
      );

      expect(content, 'menu');
      expect(seenBase, isNull);
    });
  });

  group('registration surface', () {
    test('every extension kind is stored and readable after freeze', () {
      final registry = AiuiRegistryImpl(logChains: false);
      final host = AiuiPluginHost(registry);
      registry.addPlugin(
        _FakePlugin(
          'demo',
          events: <String>[],
          onRegister: (registry) {
            registry
              ..registerNode(
                'sample',
                (id) => throw UnimplementedError('not constructed in test'),
              )
              ..registerTool(
                const ToolSpec(
                  name: 'get_current_time',
                  description: 'Returns the current time',
                  mode: ToolMode.request,
                ),
                (call) async => 'now',
              )
              ..registerSettings(_SampleSettings())
              ..registerScreen('/demo', (context) => 'screen')
              ..addMenuItem(
                const MenuItem(
                  id: 'demo',
                  labelKey: 'demo.menu',
                  route: '/demo',
                ),
              )
              ..registerTheme(
                const ThemePreset(id: 'demo', labelKey: 'demo.theme'),
              )
              ..registerLocalization(
                const ArbBundle(
                  locale: 'en',
                  namespace: 'demo',
                  entries: <String, String>{'demo.menu': 'Demo'},
                ),
              )
              ..registerEventHandler('demo', (event) async {})
              ..registerProvider('llm', () => Object())
              ..registerCodex(
                const CodexSpec(id: 'demo-codex', systemInstructions: 'demo'),
              );
          },
        ),
      );
      host.registerAll();
      host.freeze();

      expect(registry.nodeFactory('sample'), isNotNull);
      expect(registry.tool('get_current_time')?.spec.mode, ToolMode.request);
      expect(registry.settingsBranches.single.path, 'plugins.sample.settings');
      expect(registry.screens.single.route, '/demo');
      expect(registry.menuItems.single.id, 'demo');
      expect(registry.themePresets.single.id, 'demo');
      expect(registry.localizationBundles.single.locale, 'en');
      expect(registry.eventHandlers['demo'], hasLength(1));
      expect(registry.providers['llm'], isNotNull);
      expect(registry.codices.single.id, 'demo-codex');
    });
  });

  group('plugin order (PLG-01)', () {
    test('topological then alphabetical', () {
      final order = pluginRegistrationOrder(const <PluginDescriptor>[
        PluginDescriptor(id: 'z', requires: <String>['a']),
        PluginDescriptor(id: 'b'),
        PluginDescriptor(id: 'a'),
      ]);
      expect(order, <String>['a', 'b', 'z']);
    });

    test('unknown requirements, duplicates and cycles fail', () {
      expect(
        () => pluginRegistrationOrder(const <PluginDescriptor>[
          PluginDescriptor(id: 'a', requires: <String>['missing']),
        ]),
        throwsArgumentError,
      );
      expect(
        () => pluginRegistrationOrder(const <PluginDescriptor>[
          PluginDescriptor(id: 'a'),
          PluginDescriptor(id: 'a'),
        ]),
        throwsArgumentError,
      );
      expect(
        () => pluginRegistrationOrder(const <PluginDescriptor>[
          PluginDescriptor(id: 'a', requires: <String>['b']),
          PluginDescriptor(id: 'b', requires: <String>['a']),
        ]),
        throwsArgumentError,
      );
    });
  });

  group('runtime disable (F-2)', () {
    test(
      'a disabled plugin surface is filtered while settings stay collected',
      () {
        final registry = AiuiRegistryImpl(logChains: false);
        registry.addPlugin(
          _FakePlugin(
            'a',
            events: <String>[],
            onRegister: (registry) {
              registry.hook(
                HookPoints.sessionStart,
                (input, next) => next(input),
              );
              registry.registerTool(
                const ToolSpec(name: 'probe', description: 'probe'),
                (call) async => null,
              );
              registry.registerNode(
                'probe',
                (id) => throw UnimplementedError(),
              );
              registry.addMenuItem(
                const MenuItem(
                  id: 'menu',
                  labelKey: 'a.menu',
                  route: 'a/route',
                ),
              );
              registry.registerScreen('a/route', (_) => const Object());
              registry.registerTheme(
                const ThemePreset(id: 'a-theme', labelKey: 'a.theme'),
              );
              registry.registerLocalization(
                const ArbBundle(
                  locale: 'en',
                  namespace: 'a',
                  entries: <String, String>{'menu': 'A'},
                ),
              );
              registry.registerCodex(
                const CodexSpec(id: 'a-codex', systemInstructions: 'a'),
              );
              registry.registerEventHandler('a', (event) async {});
              registry.registerProvider('llm', () => Object());
              registry.registerSettings(
                const SettingsContribution(path: 'plugins.a.settings'),
              );
            },
          ),
        );
        final host = AiuiPluginHost(registry);
        host.registerAll();
        registry.disablePlugin('a');
        host.freeze();

        expect(registry.isPluginRuntimeEnabled('a'), isFalse);
        expect(registry.tool('probe'), isNull);
        expect(registry.resolvedTools, isEmpty);
        expect(registry.nodeFactory('probe'), isNull);
        expect(registry.menuItems, isEmpty);
        expect(registry.screens, isEmpty);
        expect(registry.themePresets, isEmpty);
        expect(registry.localizationBundles, isEmpty);
        expect(registry.codices, isEmpty);
        expect(registry.eventHandlers, isEmpty);
        expect(registry.providers, isEmpty);
        // The settings branch stays collected so the enable flag is editable.
        expect(
          registry.settingsBranches.map((branch) => branch.path),
          contains('plugins.a.settings'),
        );
      },
    );

    test('startAll skips a disabled plugin', () async {
      final events = <String>[];
      final registry = AiuiRegistryImpl(logChains: false);
      registry.addPlugin(_FakePlugin('a', events: events));
      final host = AiuiPluginHost(registry);
      host.registerAll();
      registry.disablePlugin('a');
      host.freeze();

      await host.startAll(AiuiContextImpl(services: registry));
      expect(events, isNot(contains('a:start')));
      await host.disposePlugins();
      expect(events, contains('a:dispose'));
    });
  });
}
