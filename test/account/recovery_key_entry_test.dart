// Widget tests for the 12-word recovery-key entry (proposal T4).

import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/recovery_key_entry.dart';
import 'package:aiui/tools/http_client.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

Future<void> _fillWords(WidgetTester tester, List<String> words) async {
  for (var i = 0; i < words.length; i++) {
    await tester.enterText(
      find.byKey(ValueKey<String>('recovery-key-word-$i')),
      words[i],
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  group('RecoveryKeyEntry', () {
    testWidgets('flags a word outside the dictionary in red', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );

      expect(find.text('Unknown word'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
        'zzzz',
      );
      await tester.pumpAndSettle();
      expect(find.text('Unknown word'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
        'abandon',
      );
      await tester.pumpAndSettle();
      expect(find.text('Unknown word'), findsNothing);
    });

    testWidgets('reports incomplete input without saving', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );

      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter all 12 words.'), findsOneWidget);
      expect(backend.writes, 0);
    });

    testWidgets('rejects a dictionary-only phrase with a bad checksum', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      final badChecksum = <String>[...referenceWords.take(11), 'abandon'];

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );
      await _fillWords(tester, badChecksum);
      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The words do not form a valid recovery key. '
          'Check the order and spelling.',
        ),
        findsOneWidget,
      );
      expect(backend.writes, 0);
      expect(session.hasRecoveryKey, isFalse);
    });

    testWidgets('saves without contacting the server when the box is clear', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final server = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
      );
      final session = sessionForServer(server);
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );

      // The checkbox is checked by default.
      final checkbox = tester.widget<CheckboxListTile>(
        find.byKey(const Key('recovery-key-entry-has-account')),
      );
      expect(checkbox.value, isTrue);

      await _fillWords(tester, referenceWords);
      await tester.ensureVisible(
        find.byKey(const Key('recovery-key-entry-has-account')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recovery-key-entry-has-account')));
      await tester.pumpAndSettle();
      final unchecked = tester.widget<CheckboxListTile>(
        find.byKey(const Key('recovery-key-entry-has-account')),
      );
      expect(unchecked.value, isFalse);

      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();

      expect(backend.writes, 1);
      expect(session.hasRecoveryKey, isTrue);
      expect(server.challengeCount, 0);
      expect(
        find.text('The recovery key was saved on this device.'),
        findsOneWidget,
      );
    });

    testWidgets('logs in and verifies the account when the box is checked', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final server = bothAlgorithmServer(
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'TOKEN',
          'token': 'widget-test-token',
          'token_type': 'Bearer',
        },
      );
      final session = sessionForServer(server);
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );

      await _fillWords(tester, referenceWords);
      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();

      expect(backend.writes, 1);
      expect(server.challengeCount, 1);
      expect(session.state, AccountState.active);
      expect(find.text('Signed in to the server.'), findsOneWidget);
    });

    testWidgets('confirms the local save when the server is unreachable', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final transport = FakeAuthHttpClient(
        (_) => throw const HttpTransportException('offline'),
      );
      final offline = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: transport,
        ),
      );
      addTearDown(offline.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: offline,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );

      await _fillWords(tester, referenceWords);
      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();

      expect(backend.writes, 1);
      expect(offline.hasRecoveryKey, isTrue);
      // The key was saved locally, so both facts are stated.
      expect(
        find.text('The recovery key was saved on this device.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'The server https://server.test could not be reached. '
          'Check the connection and try again.',
        ),
        findsOneWidget,
      );
      expect(offline.state, AccountState.error);
    });

    testWidgets('marks an unknown word invalid for assistive technology', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
        'zzzz',
      );
      await tester.pumpAndSettle();

      final field = tester.getSemantics(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
      );
      expect(field.getSemanticsData().validationResult.name, 'invalid');
      // The error text is attached to the field's semantics (aria-description
      // on the web) rather than only painted.
      expect(field.getSemanticsData().hint, 'Unknown word');

      await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
      await tester.pumpAndSettle();
      final status = tester.getSemantics(
        find.byKey(const Key('recovery-key-entry-status')),
      );
      expect(status.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });
    testWidgets('keeps two columns and the action row visible at 400px', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () {},
        ),
      );

      final first = tester.getTopLeft(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
      );
      final second = tester.getTopLeft(
        find.byKey(const ValueKey<String>('recovery-key-word-1')),
      );
      expect(second.dy, first.dy, reason: 'the first two fields share a row');
      expect(second.dx, greaterThan(first.dx));

      final actionTop = tester
          .getTopLeft(find.byKey(const Key('recovery-key-entry-save')))
          .dy;
      final action = tester.getRect(
        find.byKey(const Key('recovery-key-entry-save')),
      );
      expect(action.bottom, lessThanOrEqualTo(700));

      // The reserved error slot keeps the action row in place.
      await tester.enterText(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
        'zzzz',
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const Key('recovery-key-entry-save'))).dy,
        actionTop,
      );
    });

    testWidgets('offers a QR scan button near the word grid', (tester) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () {},
        ),
      );

      expect(find.byKey(const Key('recovery-key-entry-scan')), findsOneWidget);
      expect(find.text('Scan QR code'), findsOneWidget);
    });

    testWidgets('fillWords installs scanned words in the fields', (
      tester,
    ) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () {},
        ),
      );

      final state = tester.state<RecoveryKeyEntryState>(
        find.byType(RecoveryKeyEntry),
      );
      state.fillWords(referenceWords);
      await tester.pumpAndSettle();

      for (var i = 0; i < referenceWords.length; i++) {
        final field = tester.widget<TextField>(
          find.byKey(ValueKey<String>('recovery-key-word-$i')),
        );
        expect(field.controller!.text, referenceWords[i]);
      }

      // A list of the wrong length is ignored.
      state.fillWords(const <String>['abandon']);
      await tester.pumpAndSettle();
      final first = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
      );
      expect(first.controller!.text, referenceWords.first);
    });

    testWidgets('pasting the whole phrase into one field spreads the words', (
      tester,
    ) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () {},
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('recovery-key-word-0')),
        referenceWords.join(' '),
      );
      await tester.pumpAndSettle();

      for (var i = 0; i < referenceWords.length; i++) {
        final field = tester.widget<TextField>(
          find.byKey(ValueKey<String>('recovery-key-word-$i')),
        );
        expect(field.controller!.text, referenceWords[i]);
      }
    });
  });
}
