// Widget tests for the settings danger zone (proposal T11).

import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/delete_all_section.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

void main() {
  testWidgets('danger zone confirms and runs the wipe', (tester) async {
    final backend = FakeRecoveryKeyBackend();
    final store = RecoveryKeyStore(backend);
    await store.save(referenceWords);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    var wiped = 0;

    await pumpAccountWidget(
      tester,
      DeleteAllSettingsSection(
        onDeleteAll: () async => wiped++,
        session: session,
        store: store,
      ),
    );

    expect(find.byKey(const Key('settings-danger-zone')), findsOneWidget);
    expect(find.text('Danger zone'), findsOneWidget);
    final button = find.byKey(const Key('settings-delete-all'));
    expect(button, findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delete-all-dialog')), findsOneWidget);
    expect(find.text('Delete all data?'), findsOneWidget);
    expect(
      find.text(
        'All data will be deleted from this device '
        '(settings, keys and everything else).',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('You can save the configuration file first'),
      findsOneWidget,
    );

    // "View key" shows the stored words above the confirmation.
    await tester.tap(find.byKey(const Key('delete-all-view-key')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recovery-key-display')), findsOneWidget);
    expect(find.text('1. abandon'), findsOneWidget);
    await tester.tap(find.byKey(const Key('recovery-key-display-close')));
    await tester.pumpAndSettle();

    // The confirmation is still open after closing the key dialog.
    await tester.tap(find.byKey(const Key('delete-all-confirm')));
    await tester.pumpAndSettle();

    expect(wiped, 1);
    expect(find.byKey(const Key('delete-all-dialog')), findsNothing);
  });

  testWidgets('the confirmation offers a default-focused cancel', (
    tester,
  ) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    var wiped = 0;

    await pumpAccountWidget(
      tester,
      DeleteAllSettingsSection(
        onDeleteAll: () async => wiped++,
        session: session,
        store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      ),
    );

    await tester.tap(find.byKey(const Key('settings-delete-all')));
    await tester.pumpAndSettle();

    final cancel = find.byKey(const Key('delete-all-cancel'));
    expect(cancel, findsOneWidget);
    expect(tester.widget<TextButton>(cancel).autofocus, isTrue);

    await tester.tap(cancel);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delete-all-dialog')), findsNothing);
    expect(wiped, 0);
  });

  testWidgets('danger zone header carries a help button', (tester) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);

    await pumpAccountWidget(
      tester,
      DeleteAllSettingsSection(
        onDeleteAll: () async {},
        session: session,
        store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      ),
    );

    final help = find.descendant(
      of: find.byKey(const Key('settings-danger-zone')),
      matching: find.byTooltip('Help'),
    );
    expect(help, findsOneWidget);

    await tester.tap(help);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('help-dialog')), findsOneWidget);
    expect(find.text('About the danger zone'), findsOneWidget);
  });

  testWidgets('view key is hidden when no recovery key exists', (tester) async {
    final backend = FakeRecoveryKeyBackend();
    final session = sessionWithoutKey();
    addTearDown(session.dispose);

    await pumpAccountWidget(
      tester,
      DeleteAllSettingsSection(
        onDeleteAll: () async {},
        session: session,
        store: RecoveryKeyStore(backend),
      ),
    );

    await tester.tap(find.byKey(const Key('settings-delete-all')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delete-all-view-key')), findsNothing);
    expect(find.byKey(const Key('delete-all-confirm')), findsOneWidget);
  });
}
