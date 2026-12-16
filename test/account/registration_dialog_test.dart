// Widget tests for the server registration dialog (proposal T4).

import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/presentation/account/email_sent_dialog.dart';
import 'package:aiui/presentation/account/registration_dialog.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

Future<AccountSession> _pumpDialog(
  WidgetTester tester,
  FakeAuthServer server,
) async {
  final session = sessionForServer(server, withReferenceKey: true);
  addTearDown(session.dispose);
  await pumpAccountWidget(
    tester,
    RegistrationDialog(session: session, onClose: () {}),
  );
  return session;
}

Future<void> _register(WidgetTester tester, String email) async {
  await tester.enterText(
    find.byKey(const Key('registration-dialog-email')),
    email,
  );
  await tester.tap(find.byKey(const Key('registration-dialog-submit')));
  await tester.pumpAndSettle();
}

void main() {
  group('RegistrationDialog', () {
    testWidgets('maps EMAIL_SENT to a check-your-e-mail message', (
      tester,
    ) async {
      final server = bothAlgorithmServer();
      final session = await _pumpDialog(tester, server);

      await _register(tester, 'user@example.com');

      expect(
        find.text('Check your e-mail to confirm the registration.'),
        findsOneWidget,
      );
      expect(session.state, AccountState.pending);
      expect(server.proofBodies.single['email'], 'user@example.com');
    });

    testWidgets('EMAIL_SENT hands off to the e-mail confirmation dialog', (
      tester,
    ) async {
      final server = bothAlgorithmServer();
      final session = sessionForServer(server, withReferenceKey: true);
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        Builder(
          builder: (context) => TextButton(
            key: const Key('open-registration'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => RegistrationDialog(
                session: session,
                onClose: () => Navigator.of(dialogContext).pop(),
                onEmailSent: (email) {
                  Navigator.of(dialogContext).pop();
                  showDialog<void>(
                    context: context,
                    builder: (emailContext) => EmailSentDialog(
                      email: email,
                      onClose: () => Navigator.of(emailContext).pop(),
                    ),
                  );
                },
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-registration')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);

      await _register(tester, 'user@example.com');

      expect(find.byKey(const Key('registration-dialog')), findsNothing);
      expect(find.byKey(const Key('email-sent-dialog')), findsOneWidget);
      expect(find.textContaining('user@example.com'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      await tester.tap(find.byKey(const Key('email-sent-dialog-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('email-sent-dialog')), findsNothing);
      expect(find.byKey(const Key('registration-dialog')), findsNothing);
      expect(find.byKey(const Key('open-registration')), findsOneWidget);
    });

    testWidgets('maps REGISTRATION_REQUIRED to an e-mail-required message', (
      tester,
    ) async {
      final server = bothAlgorithmServer(
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'REGISTRATION_REQUIRED',
        },
      );
      final session = await _pumpDialog(tester, server);

      await _register(tester, 'user@example.com');

      expect(
        find.text('An e-mail address is required to register this key.'),
        findsOneWidget,
      );
      expect(session.state, AccountState.unregistered);
    });

    testWidgets('shows wait_seconds for CONFIRM_REGISTRATION', (tester) async {
      final server = bothAlgorithmServer(
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'CONFIRM_REGISTRATION',
          'wait_seconds': 30,
        },
      );
      final session = await _pumpDialog(tester, server);

      await _register(tester, 'user@example.com');

      expect(
        find.text(
          'This recovery key is already awaiting confirmation. '
          'Try again in 30 s.',
        ),
        findsOneWidget,
      );
      expect(session.state, AccountState.pending);
      expect(session.waitSeconds, 30);
    });

    testWidgets('shows wait_seconds for WAIT_TO_CHANGE_EMAIL', (tester) async {
      final server = bothAlgorithmServer(
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'WAIT_TO_CHANGE_EMAIL',
          'wait_seconds': 45,
        },
      );
      await _pumpDialog(tester, server);

      await _register(tester, 'user@example.com');

      expect(
        find.text(
          'A different e-mail address was requested for this key recently. '
          'Try again in 45 s.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows retry_after for RATE_LIMITED', (tester) async {
      final server = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': false,
          'error': <String, Object?>{
            'code': 'RATE_LIMITED',
            'message': 'Slow down.',
            'retry_after': 20,
          },
        },
      );
      final session = await _pumpDialog(tester, server);

      await _register(tester, 'user@example.com');

      expect(
        find.text('Too many requests. Try again in 20 s.'),
        findsOneWidget,
      );
      expect(session.state, AccountState.error);
      expect(session.lastError?.code, 'RATE_LIMITED');
    });

    testWidgets('maps EMAIL_KNOWN to a clear message', (tester) async {
      final server = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': false,
          'error': <String, Object?>{
            'code': 'EMAIL_KNOWN',
            'message': 'Known address.',
          },
        },
      );
      await _pumpDialog(tester, server);

      await _register(tester, 'user@example.com');

      expect(
        find.textContaining('This e-mail is already known.'),
        findsOneWidget,
      );
    });

    testWidgets('validates the e-mail locally before calling the server', (
      tester,
    ) async {
      final server = bothAlgorithmServer();
      await _pumpDialog(tester, server);

      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Enter an e-mail address.'), findsOneWidget);

      await _register(tester, 'not-an-address');
      expect(find.text('Enter a valid e-mail address.'), findsOneWidget);
      expect(server.challengeCount, 0);
    });

    testWidgets('exposes the e-mail error and announces the status', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final server = bothAlgorithmServer();
      await _pumpDialog(tester, server);

      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();

      final field = tester.getSemantics(
        find.byKey(const Key('registration-dialog-email')),
      );
      expect(field.getSemanticsData().validationResult.name, 'invalid');
      expect(field.getSemanticsData().hint, 'Enter an e-mail address.');

      await _register(tester, 'user@example.com');
      final message = tester.getSemantics(
        find.byKey(const Key('registration-dialog-message')),
      );
      expect(message.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });

    testWidgets('onboarding shows the view-key line only before an attempt', (
      tester,
    ) async {
      final server = bothAlgorithmServer();
      final session = sessionForServer(server, withReferenceKey: true);
      addTearDown(session.dispose);
      var opened = 0;
      var attempts = 0;
      await pumpAccountWidget(
        tester,
        RegistrationDialog(
          session: session,
          onClose: () {},
          onboarding: true,
          onViewCurrentKey: () => opened++,
          onRegisterAttempt: () => attempts++,
        ),
      );

      expect(
        find.byKey(const Key('registration-dialog-view-key')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const Key('registration-dialog-view-key')),
      );
      await tester.pumpAndSettle();
      await tester.tapOnText(
        find.textRange.ofSubstring('view your current recovery key'),
      );
      await tester.pumpAndSettle();
      expect(opened, 1);

      await tester.enterText(
        find.byKey(const Key('registration-dialog-email')),
        'user@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const Key('registration-dialog-submit')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();

      expect(attempts, 1);
      expect(
        find.byKey(const Key('registration-dialog-view-key')),
        findsNothing,
      );
    });

    testWidgets('removes the header close icon and stacks email before register', (
      tester,
    ) async {
      final server = bothAlgorithmServer();
      await _pumpDialog(tester, server);

      expect(
        find.byKey(const Key('registration-dialog-close-icon')),
        findsNothing,
      );
      final explanation = tester.getRect(
        find.text(
          'Enter an e-mail to register this recovery key on the server. '
          'You can also do this later.',
        ),
      );
      final email = tester.getRect(
        find.byKey(const Key('registration-dialog-email')),
      );
      final submit = tester.getRect(
        find.byKey(const Key('registration-dialog-submit')),
      );
      final cancel = tester.getRect(
        find.byKey(const Key('registration-dialog-cancel')),
      );
      expect(email.top, greaterThanOrEqualTo(explanation.bottom));
      expect(submit.top, greaterThanOrEqualTo(email.bottom));
      expect(submit.width, greaterThan(180));
      expect(cancel.width, moreOrLessEquals(submit.width, epsilon: 0.5));
      expect(
        find.byKey(const Key('registration-dialog-view-key')),
        findsNothing,
      );
    });

    testWidgets('is localized', (tester) async {
      final server = bothAlgorithmServer();
      final session = sessionForServer(server);
      addTearDown(session.dispose);
      await pumpAccountWidget(
        tester,
        RegistrationDialog(session: session, onClose: () {}),
        locale: const Locale('ru'),
      );

      expect(find.text('Регистрация на сервере'), findsWidgets);
      expect(find.text('E-mail'), findsOneWidget);
    });
  });
}
