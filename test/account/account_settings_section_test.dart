// Widget tests for the settings account section (proposal T4).

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/l10n/generated/app_localizations.dart';
import 'package:aiui/presentation/account/account_messages.dart';
import 'package:aiui/presentation/account/account_settings_section.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

/// The tappable span of [key]'s rich sentence, or `null` when it has none.
TextSpan? _linkSpan(WidgetTester tester, Key key) {
  final richText = tester.widget<RichText>(
    find.descendant(of: find.byKey(key), matching: find.byType(RichText)),
  );
  TextSpan? findLink(InlineSpan span) {
    if (span is! TextSpan) return null;
    if (span.recognizer != null) return span;
    for (final child in span.children ?? const <InlineSpan>[]) {
      final match = findLink(child);
      if (match != null) return match;
    }
    return null;
  }

  return findLink(richText.text);
}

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
    expect(accountStateLabel(l10n, AccountState.active), 'Registered');
    expect(accountStateLabel(l10n, AccountState.suspended), 'Suspended');
    expect(accountStateLabel(l10n, AccountState.deleted), 'Deleted');
    expect(accountStateLabel(l10n, AccountState.error), 'Error');
  });

  group('AccountSettingsSection', () {
    testWidgets('shows registration only while unregistered', (tester) async {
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
      expect(
        find.byKey(const Key('account-settings-register')),
        findsNothing,
      );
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

    testWidgets('registered account hides registration and offers the link', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) async => authError('NOT_FOUND', 'No transport in this test.'),
          ),
        ),
        keys: AuthKeySet.fromMnemonic(referencePhrase),
        apiToken: 'issued-api-token',
      );
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(backend),
        ),
      );

      expect(find.text('Account state: Registered'), findsOneWidget);
      expect(
        find.byKey(const Key('account-settings-register')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('account-settings-re-register')),
        findsOneWidget,
      );
    });

    testWidgets('re-register warning continues to e-mail registration', (
      tester,
    ) async {
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) async => authError('NOT_FOUND', 'No transport in this test.'),
          ),
        ),
        keys: AuthKeySet.fromMnemonic(referencePhrase),
        apiToken: 'issued-api-token',
      );
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
        ),
      );

      await tester.tap(find.byKey(const Key('account-settings-re-register')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('re-register-warning-dialog')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('re-register-warning-continue')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('re-register-warning-dialog')),
        findsNothing,
      );
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
      final field = tester.widget<TextField>(
        find.byKey(const Key('registration-dialog-email')),
      );
      expect(field.enabled, isTrue);
    });

    testWidgets('creating a new recovery key drops the token and state', (
      tester,
    ) async {
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) async => authError('NOT_FOUND', 'No transport in this test.'),
          ),
        ),
        keys: AuthKeySet.fromMnemonic(referencePhrase),
        apiToken: 'issued-api-token',
      );
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
        ),
      );

      await tester.tap(find.byKey(const Key('account-settings-re-register')));
      await tester.pumpAndSettle();

      final link = _linkSpan(
        tester,
        const Key('re-register-warning-body'),
      );
      expect(link, isNotNull);
      (link!.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('new-user-flow')), findsOneWidget);
      expect(session.apiToken, isNull);
      expect(session.state, AccountState.unregistered);

      await tester.tap(find.byKey(const Key('new-user-close')));
      await tester.pumpAndSettle();

      expect(
        find.text('Account state: Not registered on the server'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('account-settings-register')),
        findsOneWidget,
      );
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

    testWidgets('a completed entry closes the dialog and shows the result', (
      tester,
    ) async {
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
      for (var i = 0; i < referenceWords.length; i++) {
        await tester.enterText(
          find.byKey(ValueKey<String>('recovery-key-word-$i')),
          referenceWords[i],
        );
      }
      await tester.pumpAndSettle();
      // Clear "has account" so the save does not contact a server.
      await tester.ensureVisible(
        find.byKey(const Key('recovery-key-entry-has-account')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recovery-key-entry-has-account')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();

      expect(backend.writes, 1);
      expect(find.byKey(const Key('recovery-key-entry')), findsNothing);
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(
        (snack.content as Text).data,
        'The recovery key was saved on this device.',
      );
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

    testWidgets('edits application.name through the config pipeline', (
      tester,
    ) async {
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

      await pumpAccountWidget(
        tester,
        AccountSettingsSection(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          appConfig: runtime.appConfig,
        ),
      );

      final field = find.byKey(const Key('account-settings-name'));
      expect(field, findsOneWidget);
      expect(
        tester.widget<TextField>(field).controller!.text,
        'Aiui',
      );
      await tester.enterText(field, 'Alice');
      await tester.tap(find.byKey(const Key('account-settings-name-save')));
      await tester.pumpAndSettle();

      expect(runtime.appConfig.applicationName, 'Alice');
    });
  });
}
