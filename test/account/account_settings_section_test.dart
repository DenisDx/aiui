// Widget tests for the settings account section (proposal T4).

import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/l10n/generated/app_localizations.dart';
import 'package:aiui/presentation/account/account_messages.dart';
import 'package:aiui/presentation/account/account_settings_section.dart';
import 'package:aiui/tools/http_client.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

void main() {
  test('every account state has a localized label', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
      accountStateLabel(l10n, AccountState.unconfigured),
      'No recovery key',
    );
    expect(
      accountStateLabel(l10n, AccountState.unregistered),
      'Not registered on the server',
    );
    expect(
      accountStateLabel(l10n, AccountState.pending),
      'Awaiting e-mail confirmation',
    );
    expect(accountStateLabel(l10n, AccountState.active), 'Active');
    expect(accountStateLabel(l10n, AccountState.suspended), 'Suspended');
    expect(accountStateLabel(l10n, AccountState.deleted), 'Deleted');
    expect(accountStateLabel(l10n, AccountState.error), 'Error');
  });

  group('AccountSettingsSection', () {
    testWidgets('reflects the account state and gates registration', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(backend),
        ),
      );

      expect(find.text('Account state: No recovery key'), findsOneWidget);
      final disabled = tester.widget<FilledButton>(
        find.byKey(const Key('account-settings-register')),
      );
      expect(disabled.onPressed, isNull);
      expect(
        find.byKey(const Key('account-settings-show-key')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('account-settings-enter-key')),
        findsOneWidget,
      );

      session.useMnemonic(referencePhrase);
      await tester.pumpAndSettle();

      expect(
        find.text('Account state: Not registered on the server'),
        findsOneWidget,
      );
      final enabled = tester.widget<FilledButton>(
        find.byKey(const Key('account-settings-register')),
      );
      expect(enabled.onPressed, isNotNull);
    });

    testWidgets('register opens the registration dialog', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(backend),
        ),
      );

      await tester.tap(find.byKey(const Key('account-settings-register')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
    });

    testWidgets('show recovery key reads the stored phrase', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(session: session, store: store),
      );

      await tester.tap(find.byKey(const Key('account-settings-show-key')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recovery-key-display')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('mnemonic-word-0')),
        findsOneWidget,
      );
      expect(find.text('1. abandon'), findsOneWidget);
      expect(find.text('12. about'), findsOneWidget);
    });

    testWidgets('show recovery key reports a missing phrase', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(backend),
        ),
      );

      await tester.tap(find.byKey(const Key('account-settings-show-key')));
      await tester.pumpAndSettle();

      expect(
        find.text('No recovery key is stored on this device.'),
        findsOneWidget,
      );
    });

    testWidgets('enter recovery key opens the entry flow', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(backend),
        ),
      );

      await tester.tap(find.byKey(const Key('account-settings-enter-key')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recovery-key-entry')), findsOneWidget);
    });

    testWidgets('surfaces the last exchange error in the section state', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) => throw const HttpTransportException('offline'),
          ),
        ),
        keys: AuthKeySet.fromMnemonic(referencePhrase),
      );
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(backend),
        ),
      );

      await tester.tap(find.byKey(const Key('account-settings-sign-in')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('account-settings-error')), findsOneWidget);
      expect(
        find.text(
          'The server https://server.test could not be reached. '
          'Check the connection and try again.',
        ),
        findsOneWidget,
      );
    });
  });
}
