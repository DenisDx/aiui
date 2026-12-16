// Widget tests for the "no recovery key" start screen (proposal T4).

import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/start_screen.dart';
import 'package:aiui/presentation/theme/aiui_tokens.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

void main() {
  group('StartScreen', () {
    testWidgets('shows both primary actions, close and the deferred line', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var closed = 0;
      var newUser = 0;
      var enterKey = 0;
      var loadConfig = 0;

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () => closed++,
          onNewUser: () => newUser++,
          onEnterRecoveryKey: () => enterKey++,
          onLoadConfig: () => loadConfig++,
        ),
      );

      expect(find.byKey(const Key('start-screen')), findsOneWidget);
      expect(
        find.textContaining('aiui can use external services'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('start-screen-load-config-link')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('start-screen-reuse-email-note')),
        findsOneWidget,
      );
      expect(find.text('New user'), findsOneWidget);
      expect(find.text('Existing user: enter key'), findsOneWidget);
      expect(find.byKey(const Key('start-screen-load-config')), findsNothing);

      final recover = tester.widget<Text>(
        find.byKey(const Key('start-screen-recover-from-server')),
      );
      expect(
        recover.style?.color,
        AiuiTokens.of(tester.element(find.byKey(const Key('start-screen'))))
            .palette
            .onSurfaceVariant,
      );
      expect(
        find.ancestor(
          of: find.byKey(const Key('start-screen-recover-from-server')),
          matching: find.byType(TextButton),
        ),
        findsNothing,
      );
      expect(find.text('Not available yet.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('start-screen-new-user')));
      await tester.tap(find.byKey(const Key('start-screen-enter-key')));
      await tester.tapOnText(find.textRange.ofSubstring('load it'));
      await tester.tap(find.byKey(const Key('start-screen-close')));
      expect(newUser, 1);
      expect(enterKey, 1);
      expect(loadConfig, 1);
      expect(closed, 1);
      // Closing or choosing an action creates no key.
      expect(backend.writes, 0);
      expect(session.hasRecoveryKey, isFalse);
    });

    testWidgets('hides itself once the session has a recovery key', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var hidden = 0;

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
          onHidden: () => hidden++,
        ),
      );
      expect(find.byKey(const Key('start-screen')), findsOneWidget);
      expect(hidden, 0);

      session.useMnemonic(referencePhrase);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('start-screen')), findsNothing);
      expect(hidden, 1);
    });

    testWidgets('hides itself when the store already holds a phrase', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: store,
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
        ),
      );

      expect(find.byKey(const Key('start-screen')), findsNothing);
    });

    testWidgets('allowWithKey keeps the screen visible with a stored key', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: store,
          allowWithKey: true,
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
        ),
      );

      expect(find.byKey(const Key('start-screen')), findsOneWidget);
    });

    testWidgets('is localized', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
        ),
        locale: const Locale('ru'),
      );

      expect(find.text('Новый пользователь'), findsOneWidget);
      expect(find.text('Существующий пользователь: ввести ключ'), findsOneWidget);
      expect(find.textContaining('загрузите его'), findsOneWidget);
    });

    testWidgets('shows the scan button beside the key entry button', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var scanned = 0;

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
          onScanQr: () => scanned++,
        ),
      );

      final enter = find.byKey(const Key('start-screen-enter-key'));
      final scan = find.byKey(const Key('start-screen-scan-qr'));
      expect(enter, findsOneWidget);
      expect(scan, findsOneWidget);

      final enterRect = tester.getRect(enter);
      final scanRect = tester.getRect(scan);
      expect(scanRect.center.dy, closeTo(enterRect.center.dy, 1));
      expect(scanRect.left, greaterThanOrEqualTo(enterRect.right));
      expect(tester.widget<IconButton>(scan).tooltip, 'Scan QR code');

      await tester.tap(scan);
      expect(scanned, 1);
    });

    testWidgets('hides the scan button without onScanQr', (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
        ),
      );

      expect(find.byKey(const Key('start-screen-enter-key')), findsOneWidget);
      expect(find.byKey(const Key('start-screen-scan-qr')), findsNothing);
    });

    testWidgets('header language switcher reports the chosen tag', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      String? selected;

      await pumpAccountWidget(
        tester,
        StartScreen(
          session: session,
          store: RecoveryKeyStore(backend),
          onClose: () {},
          onNewUser: () {},
          onEnterRecoveryKey: () {},
          onSelectLocale: (tag) => selected = tag,
        ),
      );

      final switcher = find.byKey(const Key('start-screen-language'));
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
  });
}
