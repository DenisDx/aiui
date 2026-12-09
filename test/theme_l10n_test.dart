import 'dart:convert';
import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/main.dart';
import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/chat_page.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/theme/aiui_builtin_themes.dart';
import 'package:aiui/presentation/theme/aiui_theme_provider.dart';
import 'package:aiui/presentation/theme/aiui_tokens.dart';
import 'package:aiui/presentation/ui_content.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart'
    show AisetApplyStatus, AisetTheme;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _PresetPlugin implements AiuiPlugin {
  @override
  String get id => 'test_theme_preset';

  @override
  void register(AiuiRegistry registry) {
    registry.registerTheme(
      const ThemePreset(
        id: 'brand',
        labelKey: 'brand.preset',
        defaults: <String, Object?>{
          'palettes': <String, Object?>{
            'light': <String, Object?>{'primary': '#00AA00'},
            'dark': <String, Object?>{'primary': '#00BB00'},
          },
        },
      ),
      priority: 1,
    );
    registry.registerLocalization(
      const ArbBundle(
        locale: 'en',
        namespace: 'brand',
        entries: <String, String>{'preset': 'Brand'},
      ),
    );
  }

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}

final class _AppendTokenProvider implements ThemeProvider {
  _AppendTokenProvider(this.base);

  final ThemeProvider base;

  @override
  Future<ThemeTokens> resolve(
    ThemeTokens tokens,
    ThemeBrightness brightness,
  ) async {
    final resolved = await base.resolve(tokens, brightness);
    return resolved.withToken('spacing.medium', 21.0);
  }
}

final class _ProbeBackend implements ChatBackend {
  @override
  Stream<EventPacket> get displayEvents => const Stream<EventPacket>.empty();

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) => true;

  @override
  bool attach(Attachment attachment) => true;

  @override
  bool cancel() => true;

  @override
  bool respondConfirmation(String callId, {required bool allow}) => true;
}

void main() {
  group('semantic tokens', () {
    test('project into Material 3 and register the aiset extension', () {
      final tokens = AiuiTokens.builtIn(ThemeBrightness.light);
      final scheme = tokens.toColorScheme(Brightness.light);
      expect(scheme.primary, const Color(0xFF365FDB));
      expect(scheme.surface, const Color(0xFFFFFFFF));
      expect(scheme.onSurfaceVariant, const Color(0xFF465163));

      final data = tokens.toThemeData(Brightness.light);
      expect(data.extension<AiuiTokens>(), same(tokens));
      expect(data.extension<AisetTheme>(), isNotNull);
      expect(data.textTheme.bodyLarge?.fontSize, 16);
      expect(data.textTheme.titleLarge?.fontSize, closeTo(20.4, 0.001));
      expect(data.visualDensity, VisualDensity.standard);
    });

    test('read the ui branch, never the opposite palette', () {
      final flat = <String, Object?>{
        ...AiuiTokens.builtIn(ThemeBrightness.light).toFlatMap(),
        ...AiuiTokens.flatFromConfiguration(<String, Object?>{
          'spacing': <String, Object?>{'medium': 20},
          'palettes': <String, Object?>{
            'light': <String, Object?>{'primary': '#112233'},
            'dark': <String, Object?>{'primary': '#445566'},
          },
          'typography': <String, Object?>{
            'base_font_size': 18,
            'text_scale': 1.2,
          },
          'density': 'compact',
        }, brightness: ThemeBrightness.light),
      };
      final tokens = AiuiTokens.fromFlatMap(
        flat,
        brightness: ThemeBrightness.light,
      );
      expect(tokens.spacing.medium, 20);
      expect(tokens.palette.primary, const Color(0xFF112233));
      expect(tokens.typography.bodySize, closeTo(21.6, 0.001));
      expect(tokens.density, AiuiDensity.compact);

      // The dark build of the same configuration uses the dark palette.
      final darkFlat = <String, Object?>{
        ...AiuiTokens.builtIn(ThemeBrightness.dark).toFlatMap(),
        ...AiuiTokens.flatFromConfiguration(<String, Object?>{
          'palettes': <String, Object?>{
            'light': <String, Object?>{'primary': '#112233'},
            'dark': <String, Object?>{'primary': '#445566'},
          },
        }, brightness: ThemeBrightness.dark),
      };
      expect(
        AiuiTokens.fromFlatMap(
          darkFlat,
          brightness: ThemeBrightness.dark,
        ).palette.primary,
        const Color(0xFF445566),
      );
    });

    test('spacing.panel_gap defaults to small and is configurable', () {
      final builtIn = AiuiTokens.builtIn(ThemeBrightness.light);
      expect(builtIn.spacing.panelGap, builtIn.spacing.small);
      expect(builtIn.toFlatMap()[AiuiTokenKeys.spacingPanelGap], 8);
      // A spacing scale that only overrides the small step follows it.
      expect(const AiuiSpacing(small: 12).panelGap, 12);

      final flat = <String, Object?>{
        ...builtIn.toFlatMap(),
        ...AiuiTokens.flatFromConfiguration(<String, Object?>{
          'spacing': <String, Object?>{'panel_gap': 12},
        }, brightness: ThemeBrightness.light),
      };
      final tokens = AiuiTokens.fromFlatMap(
        flat,
        brightness: ThemeBrightness.light,
      );
      expect(tokens.spacing.panelGap, 12);
      expect(tokens.spacing.panelGap, isNot(tokens.spacing.small));
    });

    test('reports low-contrast palette roles without rejecting them', () {
      final flat = <String, Object?>{
        ...AiuiTokens.builtIn(ThemeBrightness.light).toFlatMap(),
        'palette.primary': '#FFFFFF',
        'palette.on_primary': '#FFFFFF',
      };
      final tokens = AiuiTokens.fromFlatMap(
        flat,
        brightness: ThemeBrightness.light,
      );
      expect(tokens.palette.primary, const Color(0xFFFFFFFF));
      expect(tokens.lowContrastRoles, contains('primary'));
    });

    test(
      'preset defaults lose to user values; the ui.theme hook wins last',
      () async {
        final registry = AiuiRegistryImpl(logChains: false);
        registry.registerTheme(
          const ThemePreset(
            id: 'brand',
            labelKey: 'brand',
            defaults: <String, Object?>{
              'palettes': <String, Object?>{
                'light': <String, Object?>{'primary': '#00FF00'},
                'dark': <String, Object?>{},
              },
            },
          ),
        );
        registry.hook<ThemeInput, ThemeResult>(HookPoints.uiTheme, (
          input,
          next,
        ) async {
          final result = await next(input);
          return result.copyWith(
            tokens: result.tokens.withToken('palette.primary', '#0000FF'),
          );
        });
        registry.freeze();

        final values = AppConfigValues.fromRoot(<String, Object?>{
          'ui': <String, Object?>{
            'theme_preset': 'brand',
            'palettes': <String, Object?>{
              'light': <String, Object?>{'primary': '#123456'},
              'dark': <String, Object?>{},
            },
          },
        });
        final tokens = await AiuiThemeResolver(registry)
            .resolve(values: values, brightness: ThemeBrightness.light);
        // The user value beat the preset; the hook then had the last word.
        expect(tokens.palette.primary, const Color(0xFF0000FF));
      },
    );

    test(
      'a plugin ThemeProvider override is the resolution mechanism',
      () async {
        final registry = AiuiRegistryImpl(logChains: false);
        registry.registerStandardService<ThemeProvider>(
          () => AiuiHookThemeProvider(registry),
        );
        registry.overrideService<ThemeProvider>(
          (base) => _AppendTokenProvider(base),
        );
        registry.freeze();
        final tokens = await AiuiThemeResolver(registry).resolve(
          values: AppConfigValues.fromRoot(null),
          brightness: ThemeBrightness.light,
        );
        expect(tokens.spacing.medium, 21);
      },
    );
  });

  group('built-in themes', () {
    List<ThemePreset> readPresets() =>
        parseBuiltInThemePresets(File('assets/themes.json').readAsStringSync());

    test(
      'the tracked asset defines three presets in both brightnesses',
      () async {
        final presets = readPresets();
        expect(presets.map((preset) => preset.id), builtInThemePresetIds);
        expect(presets.map((preset) => preset.labelKey), <String>[
          'themeSignal',
          'themeAurora',
          'themeEmber',
        ]);
        for (final preset in presets) {
          final palettes = preset.defaults['palettes'] as Map<String, Object?>;
          final light = (palettes['light'] as Map).cast<String, Object?>();
          final dark = (palettes['dark'] as Map).cast<String, Object?>();
          expect(light['primary'], isA<String>());
          expect(dark['primary'], isA<String>());
          expect(light['primary'], isNot(dark['primary']));
          // Derived on-colours and the tertiary-to-info mapping are present.
          expect(light['on_primary'], isA<String>());
          expect(dark['on_secondary'], isA<String>());
          expect(light['info'], isA<String>());
          final spacing = (preset.defaults['spacing'] as Map)
              .cast<String, Object?>();
          expect(spacing['panel_gap'], 8);
          expect(preset.defaults['geometry'], isA<Map>());
          expect(preset.defaults['typography'], isA<Map>());
        }
        final signal = presets.firstWhere((preset) => preset.id == 'signal');
        final light = ((signal.defaults['palettes'] as Map)['light'] as Map)
            .cast<String, Object?>();
        expect(light['primary'], '#1f5fd6');
        expect(light['info'], '#2b7a7c');
        expect(aiuiParseColor(light['on_primary']), const Color(0xFFFFFFFF));
      },
    );

    test('a built-in preset resolves to light and dark palettes', () async {
      final registry = AiuiRegistryImpl(logChains: false);
      for (final preset in readPresets()) {
        registry.registerTheme(preset);
      }
      registry.freeze();
      final resolver = AiuiThemeResolver(registry);
      final values = AppConfigValues.fromRoot(<String, Object?>{
        'ui': <String, Object?>{'theme_preset': 'aurora'},
      });
      final light = await resolver.resolve(
        values: values,
        brightness: ThemeBrightness.light,
        userUi: const <String, Object?>{},
      );
      final dark = await resolver.resolve(
        values: values,
        brightness: ThemeBrightness.dark,
        userUi: const <String, Object?>{},
      );
      expect(light.palette.primary, const Color(0xFF5B36D6));
      expect(dark.palette.primary, const Color(0xFF9B7BFF));
      expect(light.palette.surface, const Color(0xFFFFFFFF));
      expect(dark.palette.background, const Color(0xFF0D0B16));
    });

    test('preset names are localized in every delivered UI locale', () {
      const expected = <String, String>{
        'en': 'Signal',
        'ru': 'Сигнал',
        'zh': '信号',
        'zh-Hans': '信号',
        'yue': '訊號',
      };
      const preset = ThemePreset(id: 'signal', labelKey: 'themeSignal');
      for (final entry in expected.entries) {
        final locale = parseLocaleTag(entry.key)!;
        final l10n = lookupAppLocalizations(locale);
        expect(l10n.themeSignal, entry.value, reason: entry.key);
        expect(
          localizedThemePresetName(
            l10n,
            preset,
            PluginLocalizationCatalog(const <ArbBundle>[]),
            locale,
          ),
          entry.value,
          reason: entry.key,
        );
      }
    });
  });

  group('localization', () {
    test('manual, system and unsupported locales resolve per SPEC §16.5', () {
      final manual = AppConfigValues.fromRoot(<String, Object?>{
        'ui': <String, Object?>{
          'localization': <String, Object?>{
            'mode': 'manual',
            'selected_locale': 'ru',
          },
        },
      });
      expect(
        resolveUiLocale(manual, const <Locale>[Locale('en')]).locale,
        const Locale('ru'),
      );

      final unsupported = AppConfigValues.fromRoot(<String, Object?>{
        'ui': <String, Object?>{
          'localization': <String, Object?>{
            'mode': 'manual',
            'selected_locale': 'fr',
            'fallback_locale': 'en',
          },
        },
      });
      final resolved = resolveUiLocale(unsupported, const <Locale>[
        Locale('en'),
      ]);
      expect(resolved.locale, const Locale('en'));
      expect(resolved.unsupportedManual, isTrue);

      final system = AppConfigValues.fromRoot(<String, Object?>{
        'ui': <String, Object?>{
          'localization': <String, Object?>{'mode': 'system'},
        },
      });
      expect(
        resolveUiLocale(system, const <Locale>[
          Locale('de'),
          Locale('ru'),
        ]).locale,
        const Locale('ru'),
      );

      // Different Chinese scripts are never mixed without a rule.
      final traditional = AppConfigValues.fromRoot(<String, Object?>{
        'ui': <String, Object?>{
          'localization': <String, Object?>{
            'mode': 'manual',
            'selected_locale': 'zh-Hant',
            'fallback_locale': 'en',
          },
        },
      });
      final scripted = resolveUiLocale(traditional, const <Locale>[
        Locale('en'),
      ]);
      expect(scripted.locale, const Locale('en'));
      expect(scripted.unsupportedManual, isTrue);
      expect(
        resolveUiLocale(
          AppConfigValues.fromRoot(<String, Object?>{
            'ui': <String, Object?>{
              'localization': <String, Object?>{
                'mode': 'manual',
                'selected_locale': 'zh-Hans',
              },
            },
          }),
          const <Locale>[Locale('en')],
        ).locale,
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
    });

    test('every delivered ARB bundle is key- and placeholder-complete', () {
      Map<String, dynamic> read(String file) =>
          jsonDecode(File('lib/l10n/$file').readAsStringSync())
              as Map<String, dynamic>;

      final template = read('app_en.arb');
      final keys = template.keys
          .where((key) => !key.startsWith('@') && key != '@@locale')
          .toSet();
      for (final file in const <String>[
        'app_ru.arb',
        'app_zh.arb',
        'app_zh_Hans.arb',
        'app_yue.arb',
      ]) {
        final bundle = read(file);
        expect(
          bundle.keys.where((key) => !key.startsWith('@')),
          containsAll(keys),
          reason: '$file is missing messages',
        );
        for (final key in keys) {
          final metadata = template['@$key'];
          if (metadata is Map && metadata['placeholders'] is Map) {
            expect(
              bundle['@$key']?['placeholders'],
              isNotNull,
              reason: '$file has no placeholder metadata for $key',
            );
          }
        }
      }
    });

    testWidgets('all five UI locales change visible strings', (tester) async {
      const expectedTitles = <String, String>{
        'en': 'aiui chat demo',
        'ru': 'демо-чат aiui',
        'zh': 'aiui 聊天演示',
        'zh-Hans': 'aiui 聊天演示',
        'yue': 'aiui 對話示範',
      };
      const expectedEmpty = <String, String>{
        'en': 'No messages yet',
        'ru': 'Сообщений пока нет',
        'zh': '还没有消息',
        'zh-Hans': '还没有消息',
        'yue': '仲未有訊息',
      };
      for (final entry in expectedTitles.entries) {
        final locale = parseLocaleTag(entry.key)!;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Localizations(
              locale: locale,
              delegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                DefaultWidgetsLocalizations.delegate,
              ],
              child: Builder(
                builder: (context) {
                  final l10n = aiuiL10n(context);
                  return Column(
                    children: <Widget>[
                      Text(l10n.chatDemoTitle),
                      Text(l10n.chatNoMessages),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget, reason: entry.key);
        expect(
          find.text(expectedEmpty[entry.key]!),
          findsOneWidget,
          reason: entry.key,
        );
      }
    });
  });

  group('H3-03 checked UI content adapter', () {
    Future<void> pumpAdapter(WidgetTester tester, Object? Function() build) {
      return tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) =>
                buildUiContent(context, build, debugLabel: 'demo.route'),
          ),
        ),
      );
    }

    testWidgets('a widget passes through', (tester) async {
      await pumpAdapter(tester, () => const Text('plugin content'));
      expect(find.text('plugin content'), findsOneWidget);
      expect(find.byType(UiContentError), findsNothing);
    });

    testWidgets('a non-widget result is contained', (tester) async {
      await pumpAdapter(tester, () => 42);
      expect(find.byType(UiContentError), findsOneWidget);
      expect(
        find.text('The screen builder returned an unsupported content type.'),
        findsOneWidget,
      );
    });

    testWidgets('a throwing builder is contained', (tester) async {
      await pumpAdapter(tester, () => throw StateError('boom'));
      expect(find.byType(UiContentError), findsOneWidget);
      expect(find.text('The screen could not be built.'), findsOneWidget);
    });
  });

  group('live application', () {
    Future<AiuiRuntime> bootstrap() => bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      plugins: <AiuiPlugin>[_PresetPlugin()],
    );

    Widget app(AiuiRuntime runtime) => AiuiApp(runtime: runtime);

    Future<void> dismissPreparedDialog(WidgetTester tester) async {
      final reject = find.byKey(const Key('chat-confirm-reject'));
      if (reject.evaluate().isNotEmpty) {
        await tester.tap(reject);
        await tester.pumpAndSettle();
      }
    }

    testWidgets('theme and language changes are live and keep the session', (
      tester,
    ) async {
      final runtime = await bootstrap();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(runtime.dispose);
      });
      // An empty endpoint registers the setup prompt, a locale-sensitive panel
      // in the no-voice workspace.
      await runtime.appConfig.controller!.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/server/endpoint',
          valueText: '""',
        ),
      );
      await runtime.appConfig.controller!.editor.applyPending();
      await tester.pumpWidget(app(runtime));
      await tester.pumpAndSettle();
      await dismissPreparedDialog(tester);
      expect(find.text('Server not configured.'), findsOneWidget);

      final controller = runtime.appConfig.controller!;
      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/palettes/light/primary',
          valueText: '"#112233"',
        ),
      );
      await controller.editor.applyPending();
      await tester.pumpAndSettle();

      var material = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(material.theme!.colorScheme.primary, const Color(0xFF112233));
      expect(find.text('Server not configured.'), findsOneWidget);

      await controller.editor.stageOperations(const <AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/localization/mode',
          valueText: '"manual"',
        ),
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/localization/selected_locale',
          valueText: '"ru"',
        ),
      ]);
      await controller.editor.applyPending();
      await tester.pumpAndSettle();

      material = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(material.locale, const Locale('ru'));
      expect(find.text('Сервер не настроен.'), findsOneWidget);
      expect(find.byKey(const Key('panel-server_config')), findsOneWidget);

      // An invalid draft is refused by the common validation/apply pipeline and
      // the last working configuration stays active (SPEC §16.4).
      final beforePrimary = material.theme!.colorScheme.primary;
      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/theme_mode',
          valueText: '"neon"',
        ),
      );
      final refused = await controller.editor.applyPending();
      expect(refused.status, isNot(AisetApplyStatus.applied));
      await tester.pumpAndSettle();
      expect(runtime.appConfig.values.uiThemeMode, isNot('neon'));
      final still = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(still.theme!.colorScheme.primary, beforePrimary);
    });

    testWidgets('a registered preset is selectable and changes colours live', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final runtime = await bootstrap();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(runtime.dispose);
      });
      await tester.pumpWidget(app(runtime));
      await tester.pumpAndSettle();
      await dismissPreparedDialog(tester);

      await tester.tap(find.byKey(const Key('aiui-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiui-menu-settings')));
      await tester.pumpAndSettle();

      // The appearance section is collapsed in the basic mode.
      await tester.tap(find.text('Appearance and language'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settings-theme-preset')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-theme-preset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Brand').last);
      await tester.pumpAndSettle();

      expect(runtime.appConfig.values.uiThemePreset, 'brand');
      final material = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(material.theme!.colorScheme.primary, const Color(0xFF00AA00));

      // Cancel discards an unapplied appearance draft.
      final controller = runtime.appConfig.controller!;
      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/theme_mode',
          valueText: '"dark"',
        ),
      );
      expect(controller.editor.isDirty, isTrue);
      final cancel = find.byKey(const Key('settings-cancel-appearance'));
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(controller.editor.isDirty, isFalse);
      expect(runtime.appConfig.values.uiThemeMode, isNot('dark'));

      // Reset-all restores the built-in defaults in the same document.
      final reset = find.byKey(const Key('settings-reset-appearance'));
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(runtime.appConfig.values.uiThemePreset, 'default');
      expect(runtime.appConfig.values.uiThemeMode, 'system');
    });
    testWidgets('built-in Signal preset is selectable and applies live', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final runtime = await bootstrap();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(runtime.dispose);
      });
      await tester.pumpWidget(app(runtime));
      await tester.pumpAndSettle();
      await dismissPreparedDialog(tester);

      final names = runtime.registry.themePresets.map((preset) => preset.id);
      expect(names, containsAll(<String>['signal', 'aurora', 'ember']));

      await tester.tap(find.byKey(const Key('aiui-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiui-menu-settings')));
      await tester.pumpAndSettle();

      // The appearance section is collapsed in the basic mode.
      await tester.tap(find.text('Appearance and language'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings-theme-preset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Signal').last);
      await tester.pumpAndSettle();

      expect(runtime.appConfig.values.uiThemePreset, 'signal');
      final material = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(material.theme!.colorScheme.primary, const Color(0xFF1F5FD6));
      expect(
        material.theme!.colorScheme.primaryContainer,
        isNot(material.theme!.colorScheme.primary),
      );

      // The dark variant of the same preset is respected by theme_mode.
      final controller = runtime.appConfig.controller!;
      await controller.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/theme_mode',
          valueText: '"dark"',
        ),
      );
      await controller.editor.applyPending();
      await tester.pumpAndSettle();
      final dark = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(dark.themeMode, ThemeMode.dark);
      expect(dark.darkTheme!.colorScheme.primary, const Color(0xFF4F8CFF));
    });
  });

  group('adaptive layout', () {
    testWidgets('the expanded shell hides the menu the panel duplicates', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(runtime.dispose);
      });
      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      final reject = find.byKey(const Key('chat-confirm-reject'));
      if (reject.evaluate().isNotEmpty) {
        await tester.tap(reject);
        await tester.pumpAndSettle();
      }

      // The secondary panel exposes the same actions, so the app-bar popup
      // would only duplicate it.
      expect(find.byKey(const Key('aiui-menu')), findsNothing);
      expect(
        find.byKey(const Key('workspace-secondary-panel')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('shell-nav-settings')), findsOneWidget);

      // Below the expanded breakpoint there is no secondary panel, so the
      // menu button is the only entry point and must return.
      tester.view.physicalSize = const Size(1000, 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('aiui-menu')), findsOneWidget);
    });

    testWidgets('expanded adds the secondary panel and keeps typed text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = ChatPresentationModel(backend: _ProbeBackend());
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChatPage(model: model),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-secondary-panel')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('chat-input')), 'keep me');
      tester.view.physicalSize = const Size(500, 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-secondary-panel')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('chat-input')))
            .controller!
            .text,
        'keep me',
      );
    });
  });
}
