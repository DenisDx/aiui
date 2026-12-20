import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/ml_dsa65.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_fakes.dart';

const String _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

AuthClient _client(HttpClientPort http) =>
    AuthClient(origin: Uri.parse('https://server.test'), httpClient: http);

void main() {
  group('selectAuthAlgorithm', () {
    test('prefers P-384 when offered', () {
      expect(
        selectAuthAlgorithm(<String>[
          authAlgEcdsaP384,
          authAlgMlDsa65,
        ], authAlgEcdsaP384),
        authAlgEcdsaP384,
      );
    });

    test('falls back to ML-DSA-65 when P-384 is absent', () {
      expect(
        selectAuthAlgorithm(<String>[authAlgMlDsa65], authAlgEcdsaP384),
        authAlgMlDsa65,
      );
    });

    test('returns null when nothing is producible', () {
      expect(
        selectAuthAlgorithm(<String>['rsa-2048'], authAlgEcdsaP384),
        isNull,
      );
    });

    test('treats an unadvertised list as the preferred algorithm', () {
      expect(
        selectAuthAlgorithm(const <String>[], authAlgEcdsaP384),
        authAlgEcdsaP384,
      );
    });
  });

  group('AuthClient round-trip', () {
    test('challenge -> sign -> proof returns TOKEN', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384, authAlgMlDsa65],
      );
      final http = FakeAuthHttpClient(server.handle);
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      final attempt = await _client(http).login(keys);

      expect(attempt.outcome, isA<AuthTokenOutcome>());
      final token = attempt.outcome as AuthTokenOutcome;
      expect(token.token, 'issued-api-token');
      expect(token.tokenType, 'Bearer');
      expect(attempt.algorithm, authAlgEcdsaP384);
      expect(attempt.identifier, keys.key(authAlgEcdsaP384).identifier);
      expect(server.lastSignatureValid, isTrue);

      expect(http.requests, hasLength(2));
      expect(http.requests.first.url.path, '/api/v1/auth/challenge');
      expect(http.requests.last.url.path, '/api/v1/auth/proof');
      final challengeBody = server.challengeBodies.single;
      expect(
        challengeBody['pubkey'],
        keys.key(authAlgEcdsaP384).publicKeyBase64Url,
      );
      expect(challengeBody.containsKey('identifier'), isFalse);
      expect(challengeBody['alg'], authAlgEcdsaP384);
      expect(challengeBody['intent'], 'token');
      final proofBody = server.proofBodies.single;
      expect(proofBody['alg'], authAlgEcdsaP384);
      expect(proofBody['intent'], 'token');
      expect(proofBody['force_recreate'], isFalse);
      expect(proofBody.containsKey('email'), isFalse);
      expect(proofBody['signature'], isA<String>());
      expect(
        proofBody['public_key'],
        keys.key(authAlgEcdsaP384).publicKeyBase64Url,
      );
    });

    test(
      'authenticate(forceRecreate: true) sends force_recreate: true',
      () async {
        final server = FakeAuthServer(
          supportedAlgorithms: <String>[authAlgEcdsaP384],
        );
        final http = FakeAuthHttpClient(server.handle);
        final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

        await _client(http).authenticate(
          keys: keys,
          intent: AuthIntent.token,
          forceRecreate: true,
        );

        expect(server.proofBodies.single['force_recreate'], isTrue);
      },
    );

    test('register sends email and maps EMAIL_SENT', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{'ok': true, 'code': 'EMAIL_SENT'},
      );
      final http = FakeAuthHttpClient(server.handle);
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      final attempt = await _client(http).register(keys, 'user@example.com');

      expect(attempt.outcome, isA<AuthEmailSentOutcome>());
      expect(attempt.outcome.code, AuthOutcomeCode.emailSent);
      expect(server.lastSignatureValid, isTrue);
      final proofBody = server.proofBodies.single;
      expect(proofBody['intent'], 'register');
      expect(proofBody['email'], 'user@example.com');
    });

    test('maps REGISTRATION_REQUIRED', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'REGISTRATION_REQUIRED',
        },
      );
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      final attempt = await _client(FakeAuthHttpClient(server.handle))
          .login(keys);

      expect(attempt.outcome, isA<AuthRegistrationRequiredOutcome>());
      expect(attempt.outcome.code, AuthOutcomeCode.registrationRequired);
    });

    test('surfaces CONFIRM_REGISTRATION wait_seconds', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'CONFIRM_REGISTRATION',
          'wait_seconds': 42,
        },
      );
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      final attempt = await _client(FakeAuthHttpClient(server.handle))
          .login(keys);

      expect(attempt.outcome, isA<AuthConfirmRegistrationOutcome>());
      expect(
        (attempt.outcome as AuthConfirmRegistrationOutcome).waitSeconds,
        42,
      );
    });
  });

  group('algorithm fallback', () {
    test('selects ML-DSA-65 and signs with the matching key', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgMlDsa65],
      );
      final http = FakeAuthHttpClient(server.handle);
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);
      final mlDsaKey = keys.key(authAlgMlDsa65);

      final attempt = await _client(http).login(keys);

      expect(attempt.outcome, isA<AuthTokenOutcome>());
      expect(attempt.algorithm, authAlgMlDsa65);
      expect(attempt.identifier, mlDsaKey.identifier);
      expect(server.lastSignatureValid, isTrue);

      // P-384 is tried first, then a fresh challenge is requested for the
      // ML-DSA-65 public key before signing.
      expect(server.challengeCount, 2);
      expect(server.challengeBodies.first['alg'], authAlgEcdsaP384);
      expect(server.challengeBodies.last['alg'], authAlgMlDsa65);
      expect(
        server.challengeBodies.last['pubkey'],
        mlDsaKey.publicKeyBase64Url,
      );

      final proofBody = server.proofBodies.single;
      expect(proofBody['alg'], authAlgMlDsa65);
      final publicKey = decodeBase64Url('${proofBody['public_key']}');
      final signature = decodeBase64Url('${proofBody['signature']}');
      final message = buildAuthMessage(
        alg: authAlgMlDsa65,
        identifier: mlDsaKey.identifier,
        nonce: '${proofBody['nonce']}',
        timestamp: proofBody['timestamp'] as int,
      );
      expect(verifyMlDsa65(publicKey, message, signature), isTrue);
      expect(publicKey.length, mlDsa65PublicKeyBytes);
    });

    test('reports a clear unsupported-algorithm error', () async {
      final server = FakeAuthServer(supportedAlgorithms: <String>['rsa-2048']);
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      await expectLater(
        _client(FakeAuthHttpClient(server.handle)).login(keys),
        throwsA(
          isA<AuthClientException>()
              .having(
                (error) => error.code,
                'code',
                AuthErrorCodes.unsupportedAlgorithm,
              )
              .having(
                (error) => error.kind,
                'kind',
                AuthErrorKind.unsupportedAlgorithm,
              ),
        ),
      );
      expect(server.proofBodies, isEmpty);
    });
  });

  group('error mapping', () {
    test('RATE_LIMITED carries retry_after', () async {
      final http = FakeAuthHttpClient(
        (_) => authError(
          'RATE_LIMITED',
          'Too many attempts.',
          status: 429,
          extra: const <String, Object?>{'retry_after': 120},
        ),
      );
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      await expectLater(
        _client(http).login(keys),
        throwsA(
          isA<AuthClientException>()
              .having((error) => error.code, 'code', 'RATE_LIMITED')
              .having((error) => error.retryAfterSeconds, 'retry', 120)
              .having((error) => error.statusCode, 'status', 429),
        ),
      );
    });

    test('NONCE_INVALID and UNAUTHORIZED are distinct server errors', () async {
      final nonce = FakeAuthHttpClient(
        (_) => authError('NONCE_INVALID', 'Expired nonce.'),
      );
      final unauthorized = FakeAuthHttpClient(
        (_) => authError('UNAUTHORIZED', 'No token.', status: 401),
      );
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      await expectLater(
        _client(nonce).login(keys),
        throwsA(
          isA<AuthClientException>()
              .having((error) => error.code, 'code', 'NONCE_INVALID')
              .having((error) => error.kind, 'kind', AuthErrorKind.server),
        ),
      );
      await expectLater(
        _client(unauthorized).login(keys),
        throwsA(
          isA<AuthClientException>()
              .having((error) => error.code, 'code', 'UNAUTHORIZED')
              .having(
                (error) => error.kind,
                'kind',
                AuthErrorKind.unauthorized,
              ),
        ),
      );
    });

    test(
      'INVALID_SIGNATURE is an ok:true outcome, distinct from errors',
      () async {
        final server = FakeAuthServer(
          supportedAlgorithms: <String>[authAlgEcdsaP384],
          proofOutcome: const <String, Object?>{
            'ok': true,
            'code': 'INVALID_SIGNATURE',
          },
        );
        final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

        final attempt = await _client(FakeAuthHttpClient(server.handle))
            .login(keys);

        expect(attempt.outcome, isA<AuthInvalidSignatureOutcome>());
        expect(attempt.outcome.code, AuthOutcomeCode.invalidSignature);
      },
    );

    test('a transport failure is a network error without secrets', () async {
      final http = FakeAuthHttpClient(
        (_) => throw const HttpTransportException('connection refused'),
      );
      final keys = AuthKeySet.fromMnemonic(_referenceMnemonic);

      try {
        await _client(http).login(keys);
        fail('expected AuthClientException');
      } on AuthClientException catch (error) {
        expect(error.kind, AuthErrorKind.network);
        expect(error.code, AuthErrorCodes.networkError);
        expect(error.toString(), isNot(contains(_referenceMnemonic)));
        expect(error.toString(), isNot(contains('issued-api-token')));
      }
    });

    test('constructor rejects a relative origin and an unknown algorithm', () {
      expect(
        () => AuthClient(
          origin: Uri.parse('/relative'),
          httpClient: FakeAuthHttpClient(
            (_) => authJson(const <String, Object?>{}),
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => AuthClient(
          origin: Uri.parse('https://server.test'),
          httpClient: FakeAuthHttpClient(
            (_) => authJson(const <String, Object?>{}),
          ),
          preferredAlgorithm: 'rsa-2048',
        ),
        throwsArgumentError,
      );
    });
  });
}
