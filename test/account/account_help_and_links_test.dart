// Help button in every account window and the registration recovery-key link
// (proposal T18).

import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/account_settings_section.dart';
import 'package:aiui/presentation/account/new_user_flow.dart';
import 'package:aiui/presentation/account/no_server_notice_dialog.dart';
import 'package:aiui/presentation/account/recovery_key_display_dialog.dart';
import 'package:aiui/presentation/account/recovery_key_entry.dart';
import 'package:aiui/presentation/account/registration_dialog.dart';
import 'package:aiui/presentation/account/start_screen.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

RecoveryKeyStore _store() => RecoveryKeyStore(FakeRecoveryKeyBackend());

/// Taps [helpKey], expects the help window above the popup, then closes it and
/// expects the originating popup to still be there.
Future<void> _expectHelpRoundTrip(WidgetTester tester, Key helpKey) async {
  expect(find.byKey(helpKey), findsOneWidget);
  await tester.tap(find.byKey(helpKey));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('help-dialog')), findsOneWidget);

  await tester.tap(find.byKey(const Key('help-dialog-close')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('help-dialog')), findsNothing);
  expect(find.byKey(helpKey), findsOneWidget);
}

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
  group('help button', () {
    testWidgets('registration dialog opens help and returns to the dialog', (
      tester,
    ) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(session: session, onClose: () {}),
      );

      expect(find.byTooltip('Help'), findsOneWidget);
      await _expectHelpRoundTrip(tester, const Key('registration-dialog-help'));
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
    });

    testWidgets('registration help shows the registration text', (
      tester,
    ) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(session: session, onClose: () {}),
      );

      await tester.tap(find.byKey(const Key('registration-dialog-help')));
      await tester.pumpAndSettle();
      expect(find.text('About server registration'), findsOneWidget);
      expect(find.textContaining('Registration is optional'), findsOneWidget);
    });

    testWidgets('recovery-key entry opens help and returns', (tester) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RecoveryKeyEntry(session: session, store: _store(), onClose: () {}),
      );

      await _expectHelpRoundTrip(tester, const Key('recovery-key-entry-help'));
      expect(find.byKey(const Key('recovery-key-entry')), findsOneWidget);
    });

    testWidgets('new-user flow opens help and returns', (tester) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        NewUserFlow(
          session: session,
          store: _store(),
          onClose: () {},
          generateWords: () => referenceWords,
        ),
      );

      await _expectHelpRoundTrip(tester, const Key('new-user-help'));
      expect(find.byKey(const Key('new-user-flow')), findsOneWidget);
    });

    testWidgets('start screen opens help and returns', (tester) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        StartScreen(session: session, store: _store(), onClose: () {}),
      );

      await _expectHelpRoundTrip(tester, const Key('start-screen-help'));
      expect(find.byKey(const Key('start-screen')), findsOneWidget);
    });

    testWidgets('recovery-key display opens help and returns', (tester) async {
      await pumpAccountWidget(
        tester,
        RecoveryKeyDisplayDialog(store: _store(), onClose: () {}),
      );

      await _expectHelpRoundTrip(
        tester,
        const Key('recovery-key-display-help'),
      );
      expect(find.byKey(const Key('recovery-key-display')), findsOneWidget);
    });

    testWidgets('no-server notice opens help and returns', (tester) async {
      await pumpAccountWidget(
        tester,
        NoServerNoticeDialog(onConfigureServer: () {}, onOk: () {}),
      );

      await _expectHelpRoundTrip(tester, const Key('no-server-help'));
      expect(find.byKey(const Key('no-server-notice')), findsOneWidget);
    });

    testWidgets('help text follows the UI language', (tester) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(session: session, onClose: () {}),
        locale: const Locale('ru'),
      );

      await tester.tap(find.byKey(const Key('registration-dialog-help')));
      await tester.pumpAndSettle();
      expect(find.text('О регистрации на сервере'), findsWidgets);
      expect(find.textContaining('Регистрация необязательна'), findsOneWidget);
    });
  });

  group('registration actions', () {
    testWidgets('close and register buttons are equal and full width', (
      tester,
    ) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(session: session, onClose: () {}),
      );

      final cancel = tester.getSize(
        find.byKey(const Key('registration-dialog-cancel')),
      );
      final submit = tester.getSize(
        find.byKey(const Key('registration-dialog-submit')),
      );
      expect(cancel.width, moreOrLessEquals(submit.width, epsilon: 0.5));
      // Half of the 520 px dialog minus its padding: clearly not a text-sized
      // button anymore.
      expect(cancel.width, greaterThan(180));
    });

    testWidgets('the warning recovery-key wording opens the key-entry flow', (
      tester,
    ) async {
      var opened = 0;
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(
          session: session,
          onClose: () {},
          onEnterRecoveryKey: () => opened++,
        ),
      );

      final link = _linkSpan(tester, const Key('registration-dialog-warning'));
      expect(link, isNotNull);
      expect(link!.text, 'enter your recovery key on this device');
      (link.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('EMAIL_KNOWN offers the recovery-key link', (tester) async {
      var opened = 0;
      final server = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': false,
          'error': <String, Object?>{'code': 'EMAIL_KNOWN'},
        },
      );
      final session = sessionForServer(server, withReferenceKey: true);
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(
          session: session,
          onClose: () {},
          onEnterRecoveryKey: () => opened++,
        ),
      );

      await tester.enterText(
        find.byKey(const Key('registration-dialog-email')),
        'user@example.com',
      );
      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('This e-mail is already known.'),
        findsOneWidget,
      );
      final link = _linkSpan(tester, const Key('registration-dialog-message'));
      expect(link, isNotNull);
      (link!.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('without a callback the wording is not a link', (tester) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(session: session, onClose: () {}),
      );

      expect(
        _linkSpan(tester, const Key('registration-dialog-warning')),
        isNull,
      );
      expect(
        find.textContaining('enter your recovery key on this device'),
        findsOneWidget,
      );
    });

    testWidgets('the settings register dialog link opens the entry flow', (
      tester,
    ) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        AccountSettingsSection(session: session, store: _store()),
      );

      await tester.tap(find.byKey(const Key('account-settings-register')));
      await tester.pumpAndSettle();
      final link = _linkSpan(tester, const Key('registration-dialog-warning'));
      expect(link, isNotNull);
      (link!.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recovery-key-entry')), findsOneWidget);
    });
  });
}
