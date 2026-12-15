import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_fakes.dart';

const String _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

AccountSession _session(FakeAuthServer server) => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(server.handle),
  ),
  keys: AuthKeySet.fromMnemonic(_referenceMnemonic),
);

void main() {
  group('AccountSession', () {
    test('login exposes the issued token and identifier', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384, authAlgMlDsa65],
      );
      final session = _session(server);
      addTearDown(session.dispose);

      expect(session.state, AccountState.unregistered);
      await session.login();

      expect(session.state, AccountState.active);
      expect(session.apiToken, 'issued-api-token');
      expect(session.tokenType, 'Bearer');
      expect(session.tokenExpiresAt, '2026-12-07T01:00:00Z');
      expect(session.selectedAlgorithm, authAlgEcdsaP384);
      expect(session.identifier, isNotNull);
      expect(session.lastOutcomeCode, AuthOutcomeCode.token);
      expect(session.lastError, isNull);
    });

    test('toString never contains the token', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = _session(server);
      addTearDown(session.dispose);
      await session.login();

      final text = session.toString();
      expect(text, isNot(contains('issued-api-token')));
      expect(text, contains('active'));
    });

    test('register sends the e-mail and marks the account pending', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{'ok': true, 'code': 'EMAIL_SENT'},
      );
      final session = _session(server);
      addTearDown(session.dispose);

      await session.register('user@example.com');

      expect(session.state, AccountState.pending);
      expect(session.lastOutcomeCode, AuthOutcomeCode.emailSent);
      expect(session.apiToken, isNull);
      expect(server.proofBodies.single['email'], 'user@example.com');
      expect(server.proofBodies.single['intent'], 'register');
    });

    test('an unknown key becomes unregistered', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'REGISTRATION_REQUIRED',
        },
      );
      final session = _session(server);
      addTearDown(session.dispose);

      await session.login();

      expect(session.state, AccountState.unregistered);
      expect(session.lastOutcomeCode, AuthOutcomeCode.registrationRequired);
    });

    test('a pending registration surfaces wait_seconds', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'CONFIRM_REGISTRATION',
          'wait_seconds': 90,
        },
      );
      final session = _session(server);
      addTearDown(session.dispose);

      await session.login();

      expect(session.state, AccountState.pending);
      expect(session.waitSeconds, 90);
      expect(session.lastOutcomeCode, AuthOutcomeCode.confirmRegistration);
    });

    test('refresh re-challenges and restores the token', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = _session(server);
      addTearDown(session.dispose);

      await session.login();
      expect(session.apiToken, isNotNull);
      final challengesAfterLogin = server.challengeCount;

      session.signOut();
      expect(session.apiToken, isNull);
      expect(session.state, AccountState.unregistered);

      await session.refresh();
      expect(session.apiToken, 'issued-api-token');
      expect(session.state, AccountState.active);
      expect(server.challengeCount, greaterThan(challengesAfterLogin));
    });

    test('refreshForRetry returns the fresh token', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = _session(server);
      addTearDown(session.dispose);

      final token = await session.refreshForRetry();

      expect(token, 'issued-api-token');
      expect(session.apiToken, 'issued-api-token');
      expect(session.state, AccountState.active);
      expect(server.challengeCount, 1);
    });

    test('refreshForRetry stays within the cooldown', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = _session(server);
      addTearDown(session.dispose);

      expect(await session.refreshForRetry(), 'issued-api-token');
      final challenges = server.challengeCount;

      // A second retry inside the cooldown must not reach the server again.
      expect(await session.refreshForRetry(), isNull);
      expect(server.challengeCount, challenges);
    });

    test('a rate limit is stored with its retry_after', () async {
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) => authError(
              'RATE_LIMITED',
              'Try later.',
              status: 429,
              extra: const <String, Object?>{'retry_after': 60},
            ),
          ),
        ),
        keys: AuthKeySet.fromMnemonic(_referenceMnemonic),
      );
      addTearDown(session.dispose);

      await session.login();

      expect(session.state, AccountState.error);
      expect(session.lastError?.code, 'RATE_LIMITED');
      expect(session.lastError?.retryAfterSeconds, 60);
      expect(session.waitSeconds, 60);
      expect(session.apiToken, isNull);
    });

    test('a suspended account maps to the suspended state', () async {
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) => authError(
              'ACCOUNT_SUSPENDED',
              'Account suspended.',
              status: 403,
            ),
          ),
        ),
        keys: AuthKeySet.fromMnemonic(_referenceMnemonic),
      );
      addTearDown(session.dispose);

      await session.login();

      expect(session.state, AccountState.suspended);
      expect(session.lastError?.code, 'ACCOUNT_SUSPENDED');
    });

    test('an INVALID_SIGNATURE outcome fails the session', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'INVALID_SIGNATURE',
        },
      );
      final session = _session(server);
      addTearDown(session.dispose);

      await session.login();

      expect(session.state, AccountState.error);
      expect(session.lastOutcomeCode, AuthOutcomeCode.invalidSignature);
      expect(session.lastError?.code, AuthErrorCodes.invalidSignature);
      expect(session.apiToken, isNull);
    });

    test(
      'login without a recovery key reports a configuration error',
      () async {
        final session = AccountSession(
          client: AuthClient(
            origin: Uri.parse('https://server.test'),
            httpClient: FakeAuthHttpClient(
              (_) => authError('UNAUTHORIZED', 'unused', status: 401),
            ),
          ),
        );
        addTearDown(session.dispose);

        await session.login();

        expect(session.state, AccountState.error);
        expect(session.lastError?.code, AuthErrorCodes.noRecoveryKey);
        expect(session.hasRecoveryKey, isFalse);
      },
    );

    test('restoreFromStore loads the stored phrase and allows login', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.savePhrase(_referenceMnemonic);
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = AccountSession(
        client: AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(server.handle),
        ),
      );
      addTearDown(session.dispose);

      expect(session.hasRecoveryKey, isFalse);
      expect(await session.restoreFromStore(store), isTrue);
      expect(session.hasRecoveryKey, isTrue);

      await session.login();
      expect(session.state, AccountState.active);
      expect(session.apiToken, 'issued-api-token');
    });

    test('useKeys clears a held token and returns to unregistered', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = _session(server);
      addTearDown(session.dispose);
      await session.login();
      expect(session.apiToken, 'issued-api-token');
      expect(session.state, AccountState.active);

      session.useKeys(AuthKeySet.fromMnemonic(_referenceMnemonic));

      expect(session.apiToken, isNull);
      expect(session.state, AccountState.unregistered);
      expect(session.lastOutcomeCode, isNull);
      expect(session.lastError, isNull);
    });

    test('useMnemonic clears a held token', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final session = _session(server);
      addTearDown(session.dispose);
      await session.login();
      expect(session.apiToken, isNotNull);

      session.useMnemonic(_referenceMnemonic);

      expect(session.apiToken, isNull);
      expect(session.state, AccountState.unregistered);
      expect(session.lastOutcomeCode, isNull);
    });
  });
}
