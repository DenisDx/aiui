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

      await tester.ensureVisible(find.byKey(const Key('new-user-done')));
      await tester.tap(find.byKey(const Key('new-user-done')));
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
      await tester.tap(find.byKey(const Key('new-user-register')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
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
