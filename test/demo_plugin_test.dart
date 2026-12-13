import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/aiui_shell.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/theme/aiui_theme_provider.dart';
import 'package:aiui/presentation/theme/aiui_tokens.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_demo_plugin/demo.dart'
    show demoBranchPath, demoPluginId, demoTimeToolHandler;
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide Router;
import 'package:flutter_test/flutter_test.dart';

/// A memory-only configuration document with the demo branch pre-filled.
String _document({
  List<String> codices = const <String>[],
  int selected = -1,
  bool featureEnabled = true,
  bool timeEnabled = true,
  bool runtimeEnabled = true,
}) => jsonEncode(<String, Object?>{
  'schema_version': 1,
  'plugins': <String, Object?>{
    demoPluginId: <String, Object?>{
      'enabled': runtimeEnabled,
      'settings': <String, Object?>{
        'enabled': featureEnabled,
        'codices': codices,
        'selected': selected,
      },
    },
  },
  'tools': <String, Object?>{
    'get_current_time': <String, Object?>{'enabled': timeEnabled},
  },
});

Router _emptyRouter() => Router(
  graph: Graph(
    nodes: const <GraphNodeSpec>[],
    connections: const <GraphConnection>[],
    kinds: const <String, NodeKindDescriptor>{},
    subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
  ),
  nodeProvider: (id) => throw UnimplementedError(id),
);

Future<AiuiRuntime> _bootstrap({
  String? document,
  Router? router,
  MemoryStore? memoryStore,
}) => bootstrapAiui(
  locale: 'en',
  router: router,
  taskStore: InMemoryTaskStore(),
  memoryStore: memoryStore ?? InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    includeBraveTools: false,
    memoryStorage: document == null
        ? null
        : AisetMemoryStorage(initialText: document),
  ),
);

Map<String, Object?> _branch(AiuiRuntime runtime) => runtime.registry.services
    .get<PluginSettingsAccess>()
    .readBranch(demoBranchPath);

/// The explicitly stored `ui` subtree (descriptor defaults excluded).
Map<String, Object?>? _storedUi(AiuiRuntime runtime) {
  final stored = runtime.appConfig.controller?.editor.snapshot?.storedTree;
  if (stored is! Map) return null;
  final ui = stored['ui'];
  if (ui is! Map) return null;
  return <String, Object?>{
    for (final entry in ui.entries)
      if (entry.key is String) entry.key as String: entry.value,
  };
}

Widget _demoScreen(AiuiRuntime runtime) {
  final registration = runtime.registry.screens.firstWhere(
    (screen) => screen.route == 'demo/codices',
  );
  return registration.builder(const ScreenContext(route: 'demo/codices'))
      as Widget;
}

Widget _localizedApp(AiuiRuntime runtime, Locale locale) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: locale,
  home: AiuiShell(runtime: runtime),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _dismissPreparedDialog(WidgetTester tester) async {
  final reject = find.byKey(const Key('chat-confirm-reject'));
  if (reject.evaluate().isNotEmpty) {
    await tester.tap(reject);
    await tester.pumpAndSettle();
  }
}

final class _ToolProbeNode implements Node {
  final List<EventPacket> events = <EventPacket>[];

  @override
  String get id => 'probe';

  @override
  String get type => 'probe';

  @override
  List<PortSpec> get inputs => <PortSpec>[PortSpec('event_in', PortType.event)];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => <String>{
    EventKinds.toolStatus,
    EventKinds.toolResult,
  };

  @override
  SettingsRef get settings => SettingsRef('probe');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is EventPacket) events.add(packet);
  }
}

void main() {
  group('DEMO-01/DEMO-02 context codex hook', () {
    test(
      'a selected user codex replaces only the codex and keeps tools',
      () async {
        final router = _emptyRouter();
        final memory = InMemoryMemoryStore();
        await memory.save(
          const MemoryRecord(id: 'm1', text: 'remember me', time: 1),
        );
        final runtime = await _bootstrap(
          document: _document(
            codices: <String>['You are the demo codex.'],
            selected: 0,
          ),
          router: router,
          memoryStore: memory,
        );
        addTearDown(runtime.dispose);

        final session = router.openSession('demo-01');
        final context = await session.contextReady;

        expect(context, isNotNull);
        expect(context!.selectedCodex?.id, 'demo.user.0');
        expect(
          context.selectedCodex?.systemInstructions,
          'You are the demo codex.',
        );
        expect(context.systemInstructions, contains('demo codex'));
        expect(
          context.tools.map((tool) => tool.name),
          containsAll(<String>[
            'get_current_time',
            'memory_read',
            'memory_write',
          ]),
        );
        expect(context.memory, hasLength(1));

        router.closeSession('demo-01');
      },
    );

    test('the default codex or the plugin feature flag leaves the request unchanged', () async {
      for (final document in <String>[
        _document(codices: <String>['User codex'], selected: -1),
        _document(
          codices: <String>['User codex'],
          selected: 0,
          featureEnabled: false,
        ),
      ]) {
        final router = _emptyRouter();
        final runtime = await _bootstrap(document: document, router: router);
        final session = router.openSession('demo-02');
        final context = await session.contextReady;
        expect(context, isNotNull);
        expect(context!.selectedCodex?.id, isNot('demo.user.0'));
        expect(context.systemInstructions, contains('aiui'));
        router.closeSession('demo-02');
        await runtime.dispose();
      }
    });

    test(
      'a runtime-disabled plugin is inert at startup (F-2) and stays editable',
      () async {
        final router = _emptyRouter();
        final runtime = await _bootstrap(
          document: _document(runtimeEnabled: false),
          router: router,
        );
        addTearDown(runtime.dispose);

        final session = router.openSession('demo-02-disabled');
        final context = await session.contextReady;
        expect(context!.selectedCodex?.id, isNot('demo.user.0'));
        expect(
          context.tools.map((tool) => tool.name),
          isNot(contains('get_current_time')),
        );
        expect(runtime.registry.menuItems, isEmpty);
        expect(runtime.registry.screens, isEmpty);
        expect(
          runtime.registry.themePresets.map((preset) => preset.id),
          isNot(contains('demo')),
        );
        // The settings contribution is still collected so the flag stays
        // editable in the generated settings tree.
        expect(
          runtime.registry.settingsBranchRegistrations.map(
            (entry) => entry.branch.path,
          ),
          contains(demoBranchPath),
        );
        router.closeSession('demo-02-disabled');
      },
    );
  });

  group('DEMO-03 settings branch', () {
    test('the branch is declared, edited, exported and imported', () async {
      final runtime = await _bootstrap();
      addTearDown(runtime.dispose);
      expect(
        runtime.registry.settingsBranches.map((b) => b.path),
        contains(demoBranchPath),
      );
      expect(
        runtime.appConfig.options.pluginContributions
            .expand((contribution) => contribution.fragments)
            .map((fragment) => fragment.source),
        anyElement(contains('Demo codices')),
      );

      final controller = runtime.appConfig.controller!;
      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/plugins/demo/settings/selected',
          valueText: '-5',
        ),
      );
      expect(
        (await controller.editor.applyPending()).status,
        isNot(AisetApplyStatus.applied),
      );
      controller.editor.clearStaged();

      await controller.editor.stageOperations(const <AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/plugins/demo/settings/enabled',
          valueText: 'false',
        ),
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/plugins/demo/settings/codices',
          valueText: '["First","Second"]',
        ),
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/plugins/demo/settings/selected',
          valueText: '1',
        ),
      ]);
      final applied = await controller.editor.applyPending();
      expect(applied.status, AisetApplyStatus.applied);

      final branch = _branch(runtime);
      expect(branch['enabled'], isFalse);
      expect(branch['codices'], <String>['First', 'Second']);
      expect(branch['selected'], 1);

      final exported = await controller.export();
      expect(exported.sourceText, contains('First'));

      final fresh = await AppConfigRuntime.open(
        AppConfigBootstrapOptions.memory(
          includeBraveTools: false,
          pluginContributions: runtime.appConfig.options.pluginContributions,
          toolNames: runtime.appConfig.options.toolNames,
          memoryStorage: AisetMemoryStorage(initialText: exported.sourceText!),
        ),
      );
      addTearDown(fresh.dispose);
      final imported = PluginSettingsAccessFixture(fresh)
          .branch(demoBranchPath);
      expect(imported['codices'], <String>['First', 'Second']);
      expect(imported['selected'], 1);
    });
  });

  group('DEMO-04 plugin screen', () {
    testWidgets('add, edit, delete and select codices persist', (tester) async {
      final router = _emptyRouter();
      final runtime = await _bootstrap(document: _document(), router: router);
      _disposeAfterTest(tester, runtime);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: _demoScreen(runtime))),
      );
      await tester.pumpAndSettle();

      Future<void> addCodex(String text) async {
        await tester.tap(find.byKey(const Key('demo-add-codex')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('demo-codex-field')), text);
        await tester.tap(find.byKey(const Key('demo-codex-save')));
        await tester.pumpAndSettle();
      }

      await addCodex('First codex');
      expect(_branch(runtime)['codices'], <String>['First codex']);

      await addCodex('Second codex');
      await tester.tap(find.byKey(const Key('demo-select-1')));
      await tester.pumpAndSettle();
      expect(_branch(runtime)['selected'], 1);

      await tester.tap(find.byKey(const Key('demo-edit-0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('demo-codex-field')),
        'Edited first',
      );
      await tester.tap(find.byKey(const Key('demo-codex-save')));
      await tester.pumpAndSettle();
      expect(_branch(runtime)['codices'], <String>[
        'Edited first',
        'Second codex',
      ]);

      await tester.tap(find.byKey(const Key('demo-delete-0')));
      await tester.pumpAndSettle();
      expect(_branch(runtime)['codices'], <String>['Second codex']);
      expect(_branch(runtime)['selected'], 0);

      // The selected index applies to a new session.
      final session = router.openSession('demo-04');
      final context = await session.contextReady;
      expect(context!.selectedCodex?.systemInstructions, 'Second codex');
      router.closeSession('demo-04');
    });
  });

  group('DEMO-05 get_current_time', () {
    testWidgets(
      'the tool is in the request, executes and emits status/result',
      (tester) async {
        final probe = _ToolProbeNode();
        final graph = Graph(
          nodes: <GraphNodeSpec>[
            const GraphNodeSpec(id: 'probe', type: 'probe'),
          ],
          connections: const <GraphConnection>[],
          kinds: <String, NodeKindDescriptor>{
            'probe': NodeKindDescriptor(
              type: 'probe',
              inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
              supportedEvents: <String>{
                EventKinds.toolStatus,
                EventKinds.toolResult,
              },
            ),
          },
          subscriptions: const <String, Map<String, List<GraphPortRef>>>{
            'probe': <String, List<GraphPortRef>>{'event_in': <GraphPortRef>[]},
          },
        );
        final router = Router(graph: graph, nodeProvider: (id) => probe);
        final runtime = await _bootstrap(
          document: _document(codices: <String>['You are demo.'], selected: 0),
          router: router,
        );
        addTearDown(runtime.dispose);

        final session = router.openSession('demo-05');
        final context = await session.contextReady;
        expect(
          context!.tools.map((tool) => tool.name),
          contains('get_current_time'),
        );

        await runtime.toolRuntime.handleToolCall(
          session,
          EventPacket(
            sid: 'demo-05',
            ttl: 16,
            epoch: 0,
            seq: 1,
            ts: 1,
            src: 'model',
            kind: EventKinds.toolCall,
            payload: const <String, Object?>{
              'name': 'get_current_time',
              'arguments': <String, Object?>{'timezone': 'UTC'},
              'call_id': 'time-1',
            },
          ),
        );
        await router.flush();

        expect(
          probe.events.map((event) => event.kind),
          containsAll(<String>[EventKinds.toolStatus, EventKinds.toolResult]),
        );
        final result = session.contextEntries.where(
          (entry) => entry.kind == SessionContextKinds.toolResult,
        );
        expect(result, hasLength(1));
        expect(result.single.tool, 'get_current_time');
        expect(result.single.data.toString(), contains('iso8601'));
        expect(result.single.isError, isFalse);
        router.closeSession('demo-05');
      },
    );

    test('disabling the tool removes it from the initial request', () async {
      final router = _emptyRouter();
      final runtime = await _bootstrap(
        document: _document(timeEnabled: false),
        router: router,
      );
      addTearDown(runtime.dispose);
      final session = router.openSession('demo-05-off');
      final context = await session.contextReady;
      expect(
        context!.tools.map((tool) => tool.name),
        isNot(contains('get_current_time')),
      );
      router.closeSession('demo-05-off');
    });

    test('the deterministic handler formats a UTC offset', () async {
      final handler = demoTimeToolHandler(
        () => DateTime.utc(2026, 12, 4, 12, 0, 0),
      );
      final result = await handler(
        const ToolCall(
          name: 'get_current_time',
          arguments: <String, Object?>{'timezone': '+02:00'},
        ),
      );
      expect(result, isA<Map<String, Object?>>());
      final map = result! as Map<String, Object?>;
      expect(map['iso8601'], '2026-12-04T14:00:00.000+02:00');
      expect(map['timezone'], '+02:00');
    });
  });

  group('DEMO-07 theme preset and ui.theme hook', () {
    test('the preset is registered and the hook runs last', () async {
      final runtime = await _bootstrap();
      addTearDown(runtime.dispose);

      expect(
        runtime.registry.themePresets.map((preset) => preset.id),
        contains('demo'),
      );
      final catalog = PluginLocalizationCatalog(
        runtime.registry.localizationBundles,
      );
      expect(
        catalog.label('demo.themePreset', const Locale('en'), fallback: ''),
        'Demo',
      );

      final controller = runtime.appConfig.controller!;
      await controller.editor.stageOperations(const <AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/theme_preset',
          valueText: '"demo"',
        ),
      ]);
      expect(
        (await controller.editor.applyPending()).status,
        AisetApplyStatus.applied,
      );

      final resolver = AiuiThemeResolver(runtime.registry);
      final preset = await resolver.resolve(
        values: runtime.appConfig.values,
        brightness: ThemeBrightness.light,
        userUi: _storedUi(runtime),
      );
      expect(preset.palette.primary, const Color(0xFF6A1B9A));

      await controller.editor.stageOperations(const <AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/palettes/light/primary',
          valueText: '"#123456"',
        ),
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/palettes/light/secondary',
          valueText: '"#010203"',
        ),
      ]);
      expect(
        (await controller.editor.applyPending()).status,
        AisetApplyStatus.applied,
      );
      final overridden = await resolver.resolve(
        values: runtime.appConfig.values,
        brightness: ThemeBrightness.light,
        userUi: _storedUi(runtime),
      );
      // User value wins over the preset default ...
      expect(overridden.palette.primary, const Color(0xFF123456));
      // ... and the ui.theme hook runs last, adjusting the accent token.
      expect(overridden.palette.secondary, const Color(0xFF00897B));
    });

    test('the hook is scoped to the Demo preset; other presets keep theirs', () async {
      final runtime = await _bootstrap();
      addTearDown(runtime.dispose);
      final controller = runtime.appConfig.controller!;
      final resolver = AiuiThemeResolver(runtime.registry);

      Future<AiuiTokens> select(
        String preset, {
        bool dark = false,
      }) async {
        await controller.editor.stageOperation(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/theme_preset',
            valueText: jsonEncode(preset),
          ),
        );
        expect(
          (await controller.editor.applyPending()).status,
          AisetApplyStatus.applied,
        );
        return resolver.resolve(
          values: runtime.appConfig.values,
          brightness: dark ? ThemeBrightness.dark : ThemeBrightness.light,
          userUi: _storedUi(runtime),
        );
      }

      // The Demo preset is complete: no role falls back to the cool-grey
      // built-in palette, and its teal accent keeps a readable pair.
      final demo = await select('demo');
      expect(demo.palette.secondary, const Color(0xFF00897B));
      expect(demo.palette.background, const Color(0xFFF7F2FB));
      expect(demo.palette.surfaceVariant, const Color(0xFFEDE3F5));
      expect(demo.lowContrastRoles, isEmpty);

      final demoDark = await select('demo', dark: true);
      expect(demoDark.palette.secondary, const Color(0xFF4DD0C4));
      expect(demoDark.palette.background, const Color(0xFF171021));
      expect(demoDark.lowContrastRoles, isEmpty);

      // Another preset keeps its own secondary/accent instead of the teal
      // override, so the derived on-secondary pair stays valid.
      final signal = await select('signal');
      expect(signal.palette.secondary, const Color(0xFF5B6578));
      expect(signal.lowContrastRoles, isEmpty);

      final signalDark = await select('signal', dark: true);
      expect(signalDark.palette.secondary, const Color(0xFF8B93A7));
      expect(signalDark.lowContrastRoles, isEmpty);
    });
  });

  group('DEMO-08 localization', () {
    testWidgets('the menu and screen follow the language switch', (
      tester,
    ) async {
      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);

      await tester.pumpWidget(_localizedApp(runtime, const Locale('ru')));
      await tester.pumpAndSettle();
      await _dismissPreparedDialog(tester);

      await tester.tap(find.byKey(const Key('aiui-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Демо-кодексы…'), findsOneWidget);
      await tester.tap(find.byKey(const Key('aiui-menu-demo.codices')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('demo-screen-title')), findsOneWidget);
      expect(find.text('Демо-кодексы'), findsWidgets);

      // Replace the whole tree with the next locale; this also resets the
      // navigator stack.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _localizedApp(
          runtime,
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        ),
      );
      await tester.pumpAndSettle();
      await _dismissPreparedDialog(tester);
      await tester.tap(find.byKey(const Key('aiui-menu')));
      await tester.pumpAndSettle();
      expect(find.text('演示代码集…'), findsOneWidget);
    });
  });
}

/// Reads a branch through a real `AppConfigRuntime` for import assertions.
final class PluginSettingsAccessFixture {
  PluginSettingsAccessFixture(this.runtime);

  final AppConfigRuntime runtime;

  Map<String, Object?> branch(String path) {
    Object? current = runtime.values.root;
    for (final segment in path.split('.')) {
      if (current is! Map) return const <String, Object?>{};
      current = current[segment];
    }
    return current is Map
        ? <String, Object?>{
            for (final entry in current.entries) '${entry.key}': entry.value,
          }
        : const <String, Object?>{};
  }
}
