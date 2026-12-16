// Widget tests for the new-user recovery-key window (proposal T4).

import 'dart:convert';

import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/new_user_flow.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

void main() {
  group('NewUserFlow', () {
    testWidgets('generates, saves and reveals a valid 12-word phrase', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var closed = 0;

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: store,
          onClose: () => closed++,
          generateWords: () => referenceWords,
        ),
      );

      expect(find.byKey(const Key('new-user-flow')), findsOneWidget);
      expect(
        find.text('The recovery key was saved on this device.'),
        findsOneWidget,
      );
      expect(backend.writes, 1);
      final stored = jsonDecode(backend.text!) as Map<String, Object?>;
      expect(stored['mnemonic'], referencePhrase);
      expect(session.hasRecoveryKey, isTrue);

      // The words stay hidden until "view now".
      expect(
        find.byKey(const ValueKey<String>('mnemonic-word-0')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('new-user-view-now')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('mnemonic-word-0')),
        findsOneWidget,
      );
      expect(find.text('1. abandon'), findsOneWidget);
      expect(find.text('12. about'), findsOneWidget);
      expect(find.byKey(const Key('new-user-copy')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('new-user-hide')));
      await tester.tap(find.byKey(const Key('new-user-hide')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('mnemonic-word-0')),
        findsNothing,
      );

      // "Done" was removed; the header close button ends the flow.
      expect(find.byKey(const Key('new-user-done')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('new-user-close')));
      await tester.tap(find.byKey(const Key('new-user-close')));
      expect(closed, 1);
    });

    testWidgets('reports a save failure and keeps the words visible', (
      tester,
    ) async {
      final store = RecoveryKeyStore(_FailingBackend());
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: store,
          onClose: () {},
          generateWords: () => referenceWords,
        ),
      );

      expect(find.text('The recovery key could not be saved.'), findsOneWidget);
      expect(
        find.textContaining('The recovery key is not saved.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('new-user-retry-save')), findsOneWidget);
      expect(session.hasRecoveryKey, isFalse);

      await tester.tap(find.byKey(const Key('new-user-view-now')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('mnemonic-word-0')),
        findsOneWidget,
      );
    });

    testWidgets('offers optional registration by e-mail', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
          generateWords: () => referenceWords,
        ),
      );

      expect(find.textContaining('Registration is optional'), findsOneWidget);
      // Registration is the primary action.
      expect(
        tester.widget(find.byKey(const Key('new-user-register'))),
        isA<FilledButton>(),
      );
      expect(find.byKey(const Key('new-user-skip')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-user-register')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
    });

    testWidgets('closing the e-mail notice also closes the flow', (
      tester,
    ) async {
      final server = bothAlgorithmServer();
      final session = sessionForServer(server);
      addTearDown(session.dispose);
      var closed = 0;

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () => closed++,
          generateWords: () => referenceWords,
        ),
      );

      await tester.tap(find.byKey(const Key('new-user-register')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('registration-dialog-email')),
        'user@example.com',
      );
      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('email-sent-dialog')), findsOneWidget);
      expect(find.byKey(const Key('new-user-flow')), findsOneWidget);

      await tester.tap(find.byKey(const Key('email-sent-dialog-close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('email-sent-dialog')), findsNothing);
      expect(closed, 1);
    });

    testWidgets('cancelling registration keeps the flow open', (tester) async {
      final server = bothAlgorithmServer();
      final session = sessionForServer(server);
      addTearDown(session.dispose);
      var closed = 0;

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () => closed++,
          generateWords: () => referenceWords,
        ),
      );

      await tester.tap(find.byKey(const Key('new-user-register')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('registration-dialog-cancel')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('registration-dialog')), findsNothing);
      expect(find.byKey(const Key('new-user-flow')), findsOneWidget);
      expect(closed, 0);
    });

    testWidgets('continue without registration shows the no-server notice', (
      tester,
    ) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var configured = 0;
      var external = 0;
      var closed = 0;

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () => closed++,
          generateWords: () => referenceWords,
          onConfigureServer: () => configured++,
          onExternalConfig: () => external++,
        ),
      );

      final skip = find.byKey(const Key('new-user-skip'));
      expect(skip, findsOneWidget);
      expect(tester.widget(skip), isA<TextButton>());
      await tester.ensureVisible(skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('no-server-notice')), findsOneWidget);
      expect(find.text('Not connected to a server'), findsOneWidget);
      expect(
        find.textContaining('but you are not connected to any server'),
        findsOneWidget,
      );
      // The widget tests run on the VM, where kIsWeb is false, so the
      // external-configuration link is present.
      expect(find.byKey(const Key('no-server-external')), findsOneWidget);

      await tester.tap(find.byKey(const Key('no-server-external')));
      await tester.pumpAndSettle();
      expect(external, 1);
      expect(find.byKey(const Key('no-server-notice')), findsNothing);

      // "Configure server now" reports to the host.
      await tester.ensureVisible(skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('no-server-configure')));
      await tester.pumpAndSettle();
      expect(configured, 1);
      expect(find.byKey(const Key('no-server-notice')), findsNothing);

      // "OK, close this window" ends the flow; the key is already saved.
      await tester.ensureVisible(skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('no-server-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no-server-notice')), findsNothing);
      expect(closed, 1);
      expect(session.hasRecoveryKey, isTrue);
    });

    testWidgets('header language switcher reports the chosen tag', (
      tester,
    ) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      String? selected;

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () {},
          generateWords: () => referenceWords,
          onSelectLocale: (tag) => selected = tag,
        ),
      );

      final switcher = find.byKey(const Key('new-user-language'));
      expect(switcher, findsOneWidget);
      await tester.tap(switcher);
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Русский'),
          matching: find.byWidgetPredicate(
            (widget) => widget is PopupMenuItem<String>,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(selected, 'ru');
    });

    testWidgets('viewExisting shows the stored key without generating', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var generated = 0;

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: store,
          viewExisting: true,
          onClose: () {},
          generateWords: () {
            generated++;
            return referenceWords;
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(generated, 0);
      expect(backend.writes, 1);
      expect(find.text('Your recovery key'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('mnemonic-word-0')),
        findsOneWidget,
      );
      expect(find.text('1. abandon'), findsOneWidget);
      expect(session.hasRecoveryKey, isFalse);
      expect(find.byKey(const Key('new-user-register')), findsNothing);
    });

    testWidgets('surfaces a clipboard failure instead of ignoring it', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          throw PlatformException(code: 'copy_fail');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
          onClose: () {},
          generateWords: () => referenceWords,
        ),
      );

      await tester.tap(find.byKey(const Key('new-user-view-now')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('new-user-copy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-user-copy')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Copy is not available here — '
          'select the words and copy them manually.',
        ),
        findsOneWidget,
      );
    });
  });
}

/// A recovery-key backend that fails every write (storage-error path).
final class _FailingBackend implements RecoveryKeyBackend {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String text) async {
    throw const RecoveryKeyStoreException('storage_error', 'Write failed.');
  }

  @override
  Future<void> clear() async {}
}
