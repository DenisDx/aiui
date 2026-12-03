import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// Build-time plugin whose registration is a callback.
final class _Plugin implements AiuiPlugin {
  _Plugin(this.id, this.onRegister, {this.onStart, this.onDispose});

  @override
  final String id;

  final void Function(AiuiRegistry registry) onRegister;
  final Future<void> Function()? onStart;
  final Future<void> Function()? onDispose;

  @override
  void register(AiuiRegistry registry) => onRegister(registry);

  @override
  Future<void> start(AiuiContext context) async {
    await onStart?.call();
  }

  @override
  Future<void> dispose() async {
    await onDispose?.call();
  }
}

final class _SampleSettings implements SettingsBranch {
  @override
  String get path => 'plugins.sample.settings';
}

AiuiRegistryImpl _registry({RegistryErrorReporter? reporter}) =>
    AiuiRegistryImpl(logChains: false, errorReporter: reporter);

void main() {
  group('P3-03 service access lifecycle', () {
    test('access before freeze is rejected; the frozen chain is complete', () {
      final registry = _registry();
      registry.registerStandardService<String>(() => 'core');

      expect(() => registry.services.get<String>(), throwsA(isA<StateError>()));

      registry.overrideService<String>((base) => '$base-plugin');

      expect(
        () => registry.services.get<String>(),
        throwsA(isA<StateError>()),
        reason: 'an override registered later must still require freeze',
      );

      registry.freeze();
      expect(registry.services.get<String>(), 'core-plugin');
    });
  });

  group('P3-04 invariant-preserving copyWith', () {
    test('nullable fields can be cleared to null', () {
      final call = const ToolCall(
        name: 't',
        callId: 'call-1',
        sessionId: 's1',
      ).copyWith(callId: null, sessionId: null);
      expect(call.callId, isNull);
      expect(call.sessionId, isNull);

      final context = ContextInput(sessionId: 's1').copyWith(sessionId: null);
      expect(context.sessionId, isNull);

      final callInput = ToolCallInput(
        call: call,
        sessionId: 's1',
      ).copyWith(sessionId: null);
      expect(callInput.sessionId, isNull);

      final resultInput = ToolResultInput(
        call: call,
        result: 'value',
      ).copyWith(result: null);
      expect(resultInput.result, isNull);

      final resultOutput = const ToolResultOutput(result: 'value')
          .copyWith(result: null);
      expect(resultOutput.result, isNull);
    });

    test('copyWith sentinels never collide with caller values', () {
      const marker = Object();

      final output = const ToolResultOutput(result: 'old')
          .copyWith(result: marker);
      expect(output.result, same(marker));

      final input = ToolResultInput(
        call: const ToolCall(name: 't'),
        result: 'old',
      ).copyWith(result: marker);
      expect(input.result, same(marker));

      // A wrong-typed value is an error, not the sentinel that means "keep the
      // current value" (typed nullable fields).
      expect(
        () => const ToolCall(name: 't', callId: 'c').copyWith(callId: marker),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => ContextInput(sessionId: 's1').copyWith(sessionId: marker),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => ContextInput().copyWith(codex: marker),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => ToolCallInput(
          call: const ToolCall(name: 't'),
          sessionId: 's1',
        ).copyWith(sessionId: marker),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => const ToolCallRefused(reason: 'no').copyWith(reason: marker),
        throwsA(isA<TypeError>()),
      );
    });

    test('ToolCallResult has only valid allowed/refused states', () {
      const call = ToolCall(name: 't');
      final allowed = ToolCallResult.allow(call);
      final refused = ToolCallResult.refuse(reason: 'no') as ToolCallRefused;
      final cleared = refused.copyWith(reason: null);

      expect(allowed, isA<ToolCallAllowed>());
      expect(allowed.call, same(call));
      expect(allowed.refused, isFalse);
      expect(allowed.reason, isNull);

      expect(refused, isA<ToolCallRefused>());
      expect(refused.call, isNull);
      expect(refused.refused, isTrue);
      expect(cleared.reason, isNull);

      // Exhaustive switch over the sealed variants: an invalid third state
      // cannot be represented.
      String describe(ToolCallResult result) => switch (result) {
        ToolCallAllowed(:final call) => 'allow ${call.name}',
        ToolCallRefused(:final reason) => 'refuse ${reason ?? '-'}',
      };
      expect(describe(allowed), 'allow t');
      expect(describe(cleared), 'refuse -');
    });
  });

  group('P3-02 core origin is always innermost', () {
    const point = HookPoint<String, String>('test.core-origin');

    for (final coreFirst in <bool>[true, false]) {
      for (final corePriority in <int>[0, 100]) {
        test(
          'hook chain: core first=$coreFirst priority=$corePriority',
          () async {
            final registry = _registry();
            void coreHook() => registry.hook(
              point,
              (input, next) async => 'core(${await next(input)})',
              priority: corePriority,
            );
            if (coreFirst) coreHook();
            final host = AiuiPluginHost(registry);
            registry
              ..addPlugin(
                _Plugin('first', (registry) {
                  registry.hook(
                    point,
                    (input, next) async => 'first(${await next(input)})',
                  );
                }),
              )
              ..addPlugin(
                _Plugin('second', (registry) {
                  registry.hook(
                    point,
                    (input, next) async => 'second(${await next(input)})',
                  );
                }),
              );
            host.registerAll();
            if (!coreFirst) coreHook();
            host.freeze();
            final result = await registry.runHook(point, 'x', (input) => input);

            expect(result, 'first(second(core(x)))');
          },
        );
      }
    }

    test('node, tool and provider winners: plugin beats core default', () {
      for (final coreFirst in <bool>[true, false]) {
        for (final corePriority in <int>[0, 100]) {
          final registry = _registry();
          void registerCore() {
            registry
              ..registerNode(
                'shared',
                (id) => throw UnimplementedError('core node'),
                priority: corePriority,
              )
              ..registerTool(
                const ToolSpec(name: 'shared', description: 'core'),
                (call) async => 'core',
                priority: corePriority,
              )
              ..registerProvider('llm', () => 'core', priority: corePriority);
          }

          if (coreFirst) registerCore();
          final host = AiuiPluginHost(registry);
          registry.addPlugin(
            _Plugin('plugin', (registry) {
              registry
                ..registerNode(
                  'shared',
                  (id) => throw UnimplementedError('plugin node'),
                )
                ..registerTool(
                  const ToolSpec(name: 'shared', description: 'plugin'),
                  (call) async => 'plugin',
                )
                ..registerProvider('llm', () => 'plugin');
            }),
          );
          host.registerAll();
          if (!coreFirst) registerCore();
          host.freeze();

          expect(
            registry.nodeFactory('shared'),
            isNotNull,
            reason: 'core first=$coreFirst priority=$corePriority',
          );
          expect(
            registry.tool('shared')?.spec.description,
            'plugin',
            reason: 'core first=$coreFirst priority=$corePriority',
          );
          expect(
            registry.providers['llm']!(),
            'plugin',
            reason: 'core first=$coreFirst priority=$corePriority',
          );
        }
      }
    });

    test('equal-priority plugins still order by plugin order', () {
      final registry = _registry();
      final host = AiuiPluginHost(registry);
      registry
        ..addPlugin(
          _Plugin('second', (registry) {
            registry.registerTool(
              const ToolSpec(name: 't', description: 'second'),
              (call) async => 'second',
            );
          }),
        )
        ..addPlugin(
          _Plugin('first', (registry) {
            registry.registerTool(
              const ToolSpec(name: 't', description: 'first'),
              (call) async => 'first',
            );
          }),
        );
      host.registerAll();
      host.freeze();

      expect(registry.tool('t')?.spec.description, 'second');
    });
  });

  group('P3-10 resolved tool enumeration', () {
    test(
      'plugin tools are discoverable and disabled is not filtered',
      () async {
        final registry = _registry();
        final host = AiuiPluginHost(registry);
        registry.addPlugin(
          _Plugin('demo', (registry) {
            registry.registerTool(
              const ToolSpec(
                name: 'get_current_time',
                description: 'Returns the current time',
                enabled: false,
              ),
              (call) async => 'now',
            );
          }),
        );
        host.registerAll();
        host.freeze();

        final tools = registry.resolvedTools;
        expect(tools, hasLength(1));
        expect(tools.single.spec.name, 'get_current_time');
        expect(tools.single.spec.enabled, isFalse);
        expect(await tools.single.handler(const ToolCall(name: 'x')), 'now');
      },
    );

    test('replacement winners are deduplicated by name', () {
      final registry = _registry();
      registry.registerTool(
        const ToolSpec(name: 't', description: 'core'),
        (call) async => 'core',
        priority: 100,
      );
      final host = AiuiPluginHost(registry);
      registry
        ..addPlugin(
          _Plugin('low', (registry) {
            registry.registerTool(
              const ToolSpec(name: 't', description: 'low'),
              (call) async => 'low',
            );
          }),
        )
        ..addPlugin(
          _Plugin('high', (registry) {
            registry.registerTool(
              const ToolSpec(name: 't', description: 'high'),
              (call) async => 'high',
              priority: 5,
            );
          }),
        );
      host.registerAll();
      host.freeze();

      final tools = registry.resolvedTools;
      expect(tools, hasLength(1));
      expect(tools.single.spec.description, 'high');
    });
  });

  group('P3-05/H3-01 downstream attribution', () {
    const point = HookPoint<String, String>('test.downstream');

    test('a throwing standard is not blamed on pass-through hooks', () async {
      final reported = <RegistryError>[];
      final registry = _registry(reporter: reported.add);
      registry
        ..hook(point, (input, next) => next(input), priority: 10)
        ..hook(point, (input, next) => next(input));

      await expectLater(
        registry.runHook(point, 'x', (input) => throw StateError('core')),
        throwsA(isA<StateError>()),
      );
      expect(reported, isEmpty);
    });

    test(
      'a slow standard is attributed downstream with no plugin reports',
      () async {
        const slowPoint = HookPoint<String, String>(
          'test.slow-core',
          timeout: Duration(milliseconds: 20),
        );
        final reported = <RegistryError>[];
        final registry = _registry(reporter: reported.add);
        registry.hook(slowPoint, (input, next) => next(input));

        await expectLater(
          registry.runHook(
            slowPoint,
            'x',
            (input) => Completer<String>().future,
          ),
          throwsA(isA<TimeoutException>()),
        );

        expect(reported, hasLength(1));
        expect(reported.single.origin, RegistryErrorOrigin.standard);
        expect(reported.single.pluginId, corePluginId);
        expect(reported.single.kind, RegistryErrorKind.hookTimeout);
      },
    );

    test(
      'a slow lower hook is reported, not its pass-through outer hook',
      () async {
        const slowPoint = HookPoint<String, String>(
          'test.slow-lower',
          timeout: Duration(milliseconds: 20),
        );
        final reported = <RegistryError>[];
        final registry = _registry(reporter: reported.add);
        final host = AiuiPluginHost(registry);
        registry
          ..addPlugin(
            _Plugin('outer', (registry) {
              registry.hook(
                slowPoint,
                (input, next) async => 'outer(${await next(input)})',
                priority: 10,
              );
            }),
          )
          ..addPlugin(
            _Plugin('slow', (registry) {
              registry.hook(
                slowPoint,
                (input, next) => Completer<String>().future,
              );
            }),
          );
        host.registerAll();
        host.freeze();

        final result = await registry.runHook(
          slowPoint,
          'x',
          (input) => 'standard',
        );

        expect(result, 'outer(standard)');
        expect(reported, hasLength(1));
        expect(reported.single.pluginId, 'slow');
        expect(reported.single.origin, RegistryErrorOrigin.plugin);
      },
    );

    test(
      'a timeout after next reuses the result and blames the hook',
      () async {
        const slowPoint = HookPoint<String, String>(
          'test.timeout-after-next',
          timeout: Duration(milliseconds: 20),
        );
        final reported = <RegistryError>[];
        final registry = _registry(reporter: reported.add);
        registry.hook(slowPoint, (input, next) async {
          final result = await next(input);
          await Completer<void>().future;
          return result;
        });

        final result = await registry.runHook(
          slowPoint,
          'x',
          (input) => 'standard',
        );

        expect(result, 'standard');
        expect(reported, hasLength(1));
        expect(reported.single.pluginId, '<direct>');
        expect(reported.single.kind, RegistryErrorKind.hookTimeout);
      },
    );

    test('a plugin TimeoutException while downstream is pending is a plugin '
        'failure and keeps the downstream result', () async {
      const pluginTimeoutPoint = HookPoint<String, String>(
        'test.plugin-timeout-pending',
      );
      final reported = <RegistryError>[];
      final registry = _registry(reporter: reported.add);
      final gate = Completer<void>();
      final host = AiuiPluginHost(registry);
      registry
        ..addPlugin(
          _Plugin('outer', (registry) {
            registry.hook(pluginTimeoutPoint, (input, next) {
              // Start the downstream work, then fail without waiting.
              next(input);
              throw TimeoutException('plugin budget');
            }, priority: 10);
          }),
        )
        ..addPlugin(
          _Plugin('slow', (registry) {
            registry.hook(pluginTimeoutPoint, (input, next) async {
              await gate.future;
              return 'slow(${await next(input)})';
            });
          }),
        );
      host.registerAll();
      host.freeze();

      final result = registry.runHook(
        pluginTimeoutPoint,
        'x',
        (input) => 'standard',
      );
      gate.complete();

      expect(await result, 'slow(standard)');
      expect(reported, hasLength(1));
      expect(reported.single.pluginId, 'outer');
      expect(reported.single.kind, RegistryErrorKind.hookException);
      expect(reported.single.origin, RegistryErrorOrigin.plugin);
      expect(
        reported.any((error) => error.origin == RegistryErrorOrigin.standard),
        isFalse,
      );
    });

    test(
      'a plugin TimeoutException in the last hook is not a core timeout',
      () async {
        const pluginTimeoutPoint = HookPoint<String, String>(
          'test.plugin-timeout-last',
        );
        final reported = <RegistryError>[];
        final registry = _registry(reporter: reported.add);
        final host = AiuiPluginHost(registry);
        registry.addPlugin(
          _Plugin('last', (registry) {
            registry.hook(pluginTimeoutPoint, (input, next) {
              // The standard call is pending when the plugin fails.
              next(input);
              throw TimeoutException('plugin budget');
            });
          }),
        );
        host.registerAll();
        host.freeze();

        final result = await registry.runHook(
          pluginTimeoutPoint,
          'x',
          (input) => 'standard',
        );

        expect(result, 'standard');
        expect(reported, hasLength(1));
        expect(reported.single.pluginId, 'last');
        expect(reported.single.kind, RegistryErrorKind.hookException);
        expect(reported.single.origin, RegistryErrorOrigin.plugin);
      },
    );

    test('a genuine framework timeout is still a plugin timeout', () async {
      const frameworkTimeoutPoint = HookPoint<String, String>(
        'test.framework-timeout',
        timeout: Duration(milliseconds: 20),
      );
      final reported = <RegistryError>[];
      final registry = _registry(reporter: reported.add);
      final host = AiuiPluginHost(registry);
      registry.addPlugin(
        _Plugin('slow', (registry) {
          registry.hook(
            frameworkTimeoutPoint,
            (input, next) => Completer<String>().future,
          );
        }),
      );
      host.registerAll();
      host.freeze();

      final result = await registry.runHook(
        frameworkTimeoutPoint,
        'x',
        (input) => 'standard',
      );

      expect(result, 'standard');
      expect(reported, hasLength(1));
      expect(reported.single.pluginId, 'slow');
      expect(reported.single.kind, RegistryErrorKind.hookTimeout);
      expect(reported.single.origin, RegistryErrorOrigin.plugin);
    });
  });

  group('P3-11 invocation metadata', () {
    const point = HookPoint<String, String>('test.metadata');

    test('session metadata is copied without the hook input', () async {
      final reported = <RegistryError>[];
      final registry = _registry(reporter: reported.add);
      registry.hook(point, (input, next) => throw StateError('boom'));

      await registry.runHook(
        point,
        'sensitive-input',
        (input) => input,
        sid: 's1',
        epoch: 7,
        seq: 42,
      );

      expect(reported.single.sid, 's1');
      expect(reported.single.epoch, 7);
      expect(reported.single.seq, 42);
      expect(reported.single.toString(), isNot(contains('sensitive-input')));
    });

    test('global hooks have no session metadata', () async {
      final reported = <RegistryError>[];
      final registry = _registry(reporter: reported.add);
      registry.hook(point, (input, next) => throw StateError('boom'));

      await registry.runHook(point, 'x', (input) => input);

      expect(reported.single.sid, isNull);
      expect(reported.single.epoch, isNull);
      expect(reported.single.seq, isNull);
    });
  });

  group('P3-06 exception-safe lifecycle', () {
    test('a failed start disposes started plugins and app services', () async {
      final events = <String>[];
      final registry = _registry();
      var serviceDisposed = false;
      registry.registerStandardService<AiuiDisposable>(() {
        return _ServiceProbe(() => serviceDisposed = true);
      });
      registry
        ..addPlugin(
          _Plugin(
            'a',
            (registry) {},
            onStart: () async => events.add('a:start'),
            onDispose: () async => events.add('a:dispose'),
          ),
        )
        ..addPlugin(
          _Plugin(
            'b',
            (registry) {},
            onStart: () async {
              events.add('b:start');
              throw StateError('start failed');
            },
            onDispose: () async => events.add('b:dispose'),
          ),
        )
        ..addPlugin(
          _Plugin(
            'c',
            (registry) {},
            onStart: () async => events.add('c:start'),
            onDispose: () async => events.add('c:dispose'),
          ),
        );
      final host = AiuiPluginHost(registry);
      host.registerAll();
      host.freeze();
      // Force creation so disposal is observable.
      registry.services.get<AiuiDisposable>();

      await expectLater(
        host.startAll(AiuiContextImpl(services: registry.services)),
        throwsA(isA<StateError>()),
      );

      expect(events, <String>['a:start', 'b:start', 'a:dispose']);
      expect(serviceDisposed, isTrue);
      // The failed host is fully cleaned up and does not dispose twice.
      await host.disposeAll();
      expect(events, <String>['a:start', 'b:start', 'a:dispose']);
    });

    test('disposeAll attempts every disposer and aggregates errors', () async {
      final events = <String>[];
      final registry = _registry();
      final service = _ServiceProbe(() => events.add('service:dispose'));
      registry.registerStandardService<AiuiDisposable>(() => service);
      final host = AiuiPluginHost(registry);
      registry
        ..addPlugin(
          _Plugin(
            'a',
            (registry) {},
            onDispose: () async => events.add('a:dispose'),
          ),
        )
        ..addPlugin(
          _Plugin(
            'b',
            (registry) {},
            onDispose: () async {
              events.add('b:dispose');
              throw StateError('dispose failed');
            },
          ),
        )
        ..addPlugin(
          _Plugin(
            'c',
            (registry) {},
            onDispose: () async => events.add('c:dispose'),
          ),
        );
      host.registerAll();
      host.freeze();
      await host.startAll(AiuiContextImpl(services: registry.services));
      registry.services.get<AiuiDisposable>();

      await expectLater(
        host.disposeAll(),
        throwsA(
          isA<AiuiLifecycleException>().having(
            (error) => error.disposalErrors,
            'disposalErrors',
            hasLength(1),
          ),
        ),
      );

      expect(events, <String>[
        'c:dispose',
        'b:dispose',
        'a:dispose',
        'service:dispose',
      ]);
    });
  });

  group('P3-09 generated manifest id check', () {
    test('matching ids pass through and mismatches fail clearly', () {
      final plugin = _Plugin('alpha', (registry) {});
      expect(
        aiuiExpectPluginId(
          plugin,
          expectedId: 'alpha',
          source: 'package:alpha/plugin.dart',
        ),
        same(plugin),
      );
      expect(
        () => aiuiExpectPluginId(
          plugin,
          expectedId: 'beta',
          source: 'package:alpha/plugin.dart',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            allOf(contains('generated plugin id mismatch'), contains('"beta"')),
          ),
        ),
      );
    });
  });

  group('T3-01 freeze covers every registration method', () {
    test('every public registration method throws after freeze', () {
      final registry = _registry()..freeze();
      final plugin = _Plugin('late', (registry) {});
      final attempts = <String, void Function()>{
        'hook': () => registry.hook(
          HookPoints.sessionStart,
          (input, next) => next(input),
        ),
        'overrideService': () =>
            registry.overrideService<String>((base) => base),
        'overrideWidget': () =>
            registry.overrideWidget(SlotNames.chatWindow, (ctx, base) => base),
        'registerNode': () =>
            registry.registerNode('x', (id) => throw UnimplementedError()),
        'registerTool': () => registry.registerTool(
          const ToolSpec(name: 't', description: 'd'),
          (call) async => null,
        ),
        'registerSettings': () => registry.registerSettings(_SampleSettings()),
        'registerScreen': () =>
            registry.registerScreen('/screen', (context) => 'screen'),
        'addMenuItem': () => registry.addMenuItem(
          const MenuItem(id: 'i', labelKey: 'k', route: '/screen'),
        ),
        'registerTheme': () =>
            registry.registerTheme(const ThemePreset(id: 'p', labelKey: 'k')),
        'registerLocalization': () => registry.registerLocalization(
          const ArbBundle(locale: 'en', entries: <String, String>{}),
        ),
        'registerEventHandler': () =>
            registry.registerEventHandler('p', (event) async {}),
        'registerProvider': () =>
            registry.registerProvider('llm', () => Object()),
        'registerCodex': () => registry.registerCodex(
          const CodexSpec(id: 'c', systemInstructions: 's'),
        ),
        'addPlugin': () => registry.addPlugin(plugin),
        'registerStandardService': () =>
            registry.registerStandardService<String>(() => 'core'),
        'registerStandardSlot': () =>
            registry.registerStandardSlot('slot', (ctx, base) => base),
      };
      for (final entry in attempts.entries) {
        expect(
          entry.value,
          throwsA(isA<StateError>()),
          reason: '${entry.key} must be rejected after freeze (PLG-02)',
        );
      }
    });
  });
}

/// Disposable service recording its disposal.
final class _ServiceProbe implements AiuiDisposable {
  _ServiceProbe(this.onDispose);

  final void Function() onDispose;

  @override
  void dispose() => onDispose();
}
