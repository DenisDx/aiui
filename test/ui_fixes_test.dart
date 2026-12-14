// Regression tests for the web smoke-test UI fixes (UI-01..UI-05, UI-07).

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/main.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: const AppConfigBootstrapOptions.memory(),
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

Future<void> _applyLocalization(
  AiuiRuntime runtime, {
  required String mode,
  String? locale,
}) async {
  final editor = runtime.appConfig.controller!.editor;
  await editor.stageOperations(<AisetOperation>[
    AisetOperation(
      kind: AisetOperationKind.set,
      path: '/ui/localization/mode',
      valueText: jsonEncode(mode),
    ),
    if (locale != null)
      AisetOperation(
        kind: AisetOperationKind.set,
        path: '/ui/localization/selected_locale',
        valueText: jsonEncode(locale),
      ),
  ]);
  final outcome = await editor.applyPending();
  expect(outcome.status, AisetApplyStatus.applied);
}

void main() {
  group('UI-01 Cantonese framework localizations', () {
    testWidgets('yue resolves Material, Cupertino and app strings', (
      tester,
    ) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('yue'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: aiuiLocalizationsDelegates,
          home: Builder(
            builder: (context) {
              captured = context;
              return Text(AppLocalizations.of(context)!.chatDemoTitle);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        Localizations.of<MaterialLocalizations>(
          captured,
          MaterialLocalizations,
        ),
        isNotNull,
      );
      expect(
        Localizations.of<CupertinoLocalizations>(
          captured,
          CupertinoLocalizations,
        ),
        isNotNull,
      );
      expect(AppLocalizations.of(captured), isNotNull);
      expect(Localizations.localeOf(captured), const Locale('yue'));
      expect(find.text('aiui 對話示範'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('frameworkSafeLocale keeps yue and falls back for unknown locales', () {
      expect(frameworkSafeLocale(const Locale('yue')).fellBack, isFalse);
      expect(
        frameworkSafeLocale(const Locale('yue')).locale,
        const Locale('yue'),
      );
      final unknown = frameworkSafeLocale(const Locale('xx'));
      expect(unknown.fellBack, isTrue);
      expect(unknown.locale, const Locale('en'));
      expect(frameworkSafeLocale(const Locale('ru')).fellBack, isFalse);
    });

    testWidgets('the live app switches to and back from yue without throwing', (
      tester,
    ) async {
      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);
      // Empty endpoint raises the setup prompt, giving a locale-sensitive
      // visible string in the no-voice workspace.
      await runtime.appConfig.controller!.editor.stageOperation(
        const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/server/endpoint',
          valueText: '""',
        ),
      );
      await runtime.appConfig.controller!.editor.applyPending();

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      await _dismissPreparedDialog(tester);
      expect(find.text('Server not configured.'), findsOneWidget);

      await _applyLocalization(runtime, mode: 'manual', locale: 'yue');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('伺服器未設定。'), findsOneWidget);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
        const Locale('yue'),
      );

      await _applyLocalization(runtime, mode: 'manual', locale: 'en');
      await tester.pumpAndSettle();
      expect(find.text('Server not configured.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('UI-04 CJK fallback warm-up', () {
    testWidgets('the warm-up text is laid out from startup', (tester) async {
      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pump();
      expect(
        find.byKey(const Key('cjk-fallback-warmup'), skipOffstage: false),
        findsOneWidget,
      );
      final text = tester.widget<Text>(
        find.byKey(const Key('cjk-fallback-warmup'), skipOffstage: false),
      );
      expect(text.data, contains('廣東話'));
      expect(text.data, contains('简体'));
      // The default `server.endpoint` gives this runtime an account session, so
      // the shell schedules the start screen after the first frame; settle it so
      // no zero-duration timer outlives the test.
      await tester.pumpAndSettle();
    });
  });

  group('UI-05 shell navigation ink', () {
    testWidgets('expanded layout builds shell ListTiles without the '
        'invisible-ink report', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final errors = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previous);

      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);
      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      await _dismissPreparedDialog(tester);

      expect(find.byKey(const Key('shell-nav-settings')), findsOneWidget);
      expect(find.byKey(const Key('shell-nav-codices')), findsOneWidget);
      final tileErrors = errors.where(
        (details) => details.exception.toString().contains(
          'ListTile background color or ink splashes may be invisible',
        ),
      );
      expect(tileErrors, isEmpty);
    });
  });

  group('UI-02/UI-03 appearance confirmation', () {
    testWidgets('the applied notice is in the new locale and lives on the '
        'settings route', (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);
      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      await _dismissPreparedDialog(tester);

      await tester.tap(find.byKey(const Key('aiui-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aiui-menu-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      // The appearance section is collapsed in the basic mode.
      await tester.tap(find.text('Appearance and language'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-language')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Русский').last);
      await tester.pumpAndSettle();

      expect(find.text('Настройки'), findsOneWidget);
      expect(
        find.text('Изменения оформления применены.'),
        findsOneWidget,
        reason: 'the notice uses the newly applied locale',
      );
      expect(
        find.text('Appearance changes were applied.'),
        findsNothing,
        reason: 'the previous locale must not leak into the notice',
      );
      // The snackbar is owned by the settings route.
      expect(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(SnackBar),
        ),
        findsOneWidget,
      );

      // Returning to chat disposes the scoped messenger, so the notice cannot
      // linger over the composer.
      Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Изменения оформления применены.'), findsNothing);
    });
  });

  group('UI-07 aiset modified value label', () {
    testWidgets('a modified string value keeps one pair of quotes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: aiuiLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(
            appConfig: runtime.appConfig,
            registry: runtime.registry,
            filePicker: runtime.configFilePicker,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The modified-value row lives in the full tree editor.
      final advanced = find.byKey(const Key('settings-advanced-mode'));
      await tester.ensureVisible(advanced);
      await tester.pumpAndSettle();
      await tester.tap(advanced);
      await tester.pumpAndSettle();
      // The added Set mode section can push the link below a short viewport.
      await tester.ensureVisible(
        find.byKey(const Key('settings-all-settings')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-all-settings')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('settings-advanced-warning-confirm')),
      );
      await tester.pumpAndSettle();

      final editor = runtime.appConfig.controller!.editor;
      await editor.stageOperations(<AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/theme_preset',
          valueText: jsonEncode('signal'),
        ),
      ]);
      await tester.pump();

      final row = find.byKey(
        const ValueKey<String>('row-edit:/ui/theme_preset'),
        skipOffstage: false,
      );
      expect(row, findsOneWidget);
      final label = tester.getSemantics(row).label;
      expect(label, 'New value: /ui/theme_preset\n"signal"');
      expect(label.endsWith('""'), isFalse);
      handle.dispose();
    });
  });
}
