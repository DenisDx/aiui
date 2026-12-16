// Widget tests for the account identity fields (timezone and location).

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/account_settings_section.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind;
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

void main() {
  testWidgets(
    'timezone dropdown and location field write application fields',
    (tester) async {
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
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      // A non-IANA device default must be treated as unset, not crash the
      // dropdown with a value absent from its items.
      final controller = runtime.appConfig.controller!;
      await controller.editor.stageOperations(<AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/application/timezone',
          valueText: jsonEncode('MSK'),
        ),
      ]);
      await controller.editor.applyPending();
      expect(runtime.appConfig.timezone, 'MSK');

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          appConfig: runtime.appConfig,
          showIdentity: true,
        ),
      );

      final dropdown = find.byKey(const Key('account-settings-timezone'));
      expect(dropdown, findsOneWidget);
      expect(find.text('Not set'), findsOneWidget);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('UTC').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('account-settings-timezone-save')),
      );
      await tester.pumpAndSettle();
      expect(runtime.appConfig.timezone, 'UTC');

      final location = find.byKey(const Key('account-settings-location'));
      expect(location, findsOneWidget);
      await tester.enterText(location, 'Moscow');
      await tester.tap(find.byKey(const Key('account-settings-location-save')));
      await tester.pumpAndSettle();
      expect(runtime.appConfig.location, 'Moscow');
    },
  );
}
