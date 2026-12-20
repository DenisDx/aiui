/// aiui key-authentication client (proposal T3).
///
/// Implements the challenge → sign → proof exchange of
/// `spec_aiui_user_auth.md` §6–§9 and `docs/aiui_client_api.md` §3.1–§3.6 over
/// the injectable [HttpClientPort]. The client is deliberately free of UI and
/// persistence: it derives the signing key for the chosen algorithm, signs the
/// domain-separated message and returns a typed outcome.
///
/// Wire shape:
///
/// - `POST /api/v1/auth/challenge` `{pubkey, alg, intent}` → `CHALLENGE`;
/// - `POST /api/v1/auth/proof` `{alg, public_key, nonce, signature, timestamp,
///   intent, email?}` → `TOKEN` / `EMAIL_SENT` / `REGISTRATION_REQUIRED` /
///   `CONFIRM_REGISTRATION` / `WAIT_TO_CHANGE_EMAIL` / `INVALID_SIGNATURE`.
///
/// `ok:false` envelopes become a typed [AuthClientException] carrying the
/// machine-readable server code (`NONCE_INVALID`, `RATE_LIMITED`,
/// `UNAUTHORIZED`, …). Public keys and signatures use unpadded base64url. The
/// challenge request carries the raw public key as `pubkey`; the server derives
/// and returns the base58check `identifier` from `identifier.dart`, which is
/// then echoed in the signed message.
///
/// **Secrets.** The recovery mnemonic is never sent and never appears in an
/// error message or `toString`; only public keys, signatures and the API token
/// cross the wire.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../tools/http_client.dart';
import 'auth_message.dart';
import 'signing_keys.dart';

/// Default per-exchange deadline for auth requests.
const Duration aiuiAuthRequestTimeout = Duration(seconds: 10);

/// The wire order used when a server offer must be resolved.
const List<String> authAlgorithmOrder = <String>[
  authAlgEcdsaP384,
  authAlgMlDsa65,
];

/// Why a key-authentication exchange failed.
enum AuthErrorKind {
  /// The exchange failed before a response was available.
  network,

  /// The key/signature was rejected or the request was unauthenticated.
  unauthorized,

  /// The server answered with an `ok:false` envelope or an HTTP error status.
  server,

  /// The response did not follow the documented envelope or field contract.
  protocol,

  /// No algorithm offered by the server can be produced by this client.
  unsupportedAlgorithm,

  /// The client has no usable recovery key.
  configuration,
}

/// Stable machine-readable auth failure codes (server codes and local ones).
abstract final class AuthErrorCodes {
  /// The server challenge nonce was missing, expired or already used.
  static const String nonceInvalid = 'NONCE_INVALID';

  /// The server rejected the signature (error envelope).
  static const String signatureInvalid = 'SIGNATURE_INVALID';

  /// A limit tripped; [AuthClientException.retryAfterSeconds] carries the wait.
  static const String rateLimited = 'RATE_LIMITED';

  /// The e-mail address is already known (anti-enumeration code).
  static const String emailKnown = 'EMAIL_KNOWN';

  /// A registration for the address/key is already pending.
  static const String registrationPending = 'REGISTRATION_PENDING';

  /// The account is suspended.
  static const String accountSuspended = 'ACCOUNT_SUSPENDED';

  /// The account was deleted.
  static const String accountDeleted = 'ACCOUNT_DELETED';

  /// The account quota was exceeded.
  static const String quotaExceeded = 'QUOTA_EXCEEDED';

  /// A hard server limit was reached.
  static const String limitReached = 'LIMIT_REACHED';

  /// The request was not authenticated.
  static const String unauthorized = 'UNAUTHORIZED';

  /// The server rejected the signature as an `ok:true` outcome.
  static const String invalidSignature = 'INVALID_SIGNATURE';

  /// Transport failure before a response was available.
  static const String networkError = 'network_error';

  /// The response could not be interpreted.
  static const String invalidResponse = 'invalid_response';

  /// The server offers no algorithm this client can produce.
  static const String unsupportedAlgorithm = 'unsupported_algorithm';

  /// The client has no recovery key configured.
  static const String noRecoveryKey = 'no_recovery_key';

  /// A local storage/operation failure inside the auth layer.
  static const String clientError = 'client_error';
}

/// The requested auth operation.
enum AuthIntent {
  /// Ask for a fresh API token.
  token('token'),

  /// Register the key (optionally with an e-mail).
  register('register');

  const AuthIntent(this.wire);

  /// The wire spelling.
  final String wire;
}

/// The machine-readable outcome of a successfully transported proof exchange.
enum AuthOutcomeCode {
  /// An API token was issued.
  token('TOKEN'),

  /// Registration or key change accepted; the e-mail was sent.
  emailSent('EMAIL_SENT'),

  /// Unknown key and no e-mail was supplied.
  registrationRequired('REGISTRATION_REQUIRED'),

  /// The key is already pending confirmation.
  confirmRegistration('CONFIRM_REGISTRATION'),

  /// A pending key wants a different e-mail address.
  waitToChangeEmail('WAIT_TO_CHANGE_EMAIL'),

  /// The signature did not match the key/challenge.
  invalidSignature('INVALID_SIGNATURE');

  const AuthOutcomeCode(this.wire);

  /// The wire spelling.
  final String wire;
}

/// A typed auth failure.
///
/// [message] may carry the server's explanation; [toString] deliberately omits
/// it so a diagnostic cannot dump a credential, the recovery key or a token.
final class AuthClientException implements Exception {
  /// Creates a failure.
  const AuthClientException(
    this.code,
    this.message, {
    this.kind = AuthErrorKind.server,
    this.statusCode,
    this.retryAfterSeconds,
  });

  /// Machine-readable code (`NONCE_INVALID`, `RATE_LIMITED`, …).
  final String code;

  /// Human-readable explanation; never contains a secret.
  final String message;

  /// Category used by the session and the UI.
  final AuthErrorKind kind;

  /// HTTP status when a response was received.
  final int? statusCode;

  /// For [AuthErrorCodes.rateLimited], the server-provided wait.
  final int? retryAfterSeconds;

  @override
  String toString() => 'AuthClientException($code, $kind)';
}

/// One server challenge (`CHALLENGE`).
final class AuthChallenge {
  /// Creates a challenge.
  const AuthChallenge({
    required this.nonce,
    required this.identifier,
    required this.timestamp,
    this.supportedAlgorithms = const <String>[],
    this.expiresAt,
  });

  /// The opaque value echoed into the signed message and the proof.
  final String nonce;

  /// The identifier the server bound the challenge to.
  final String identifier;

  /// Integer Unix seconds echoed into the signed message.
  final int timestamp;

  /// The ordered algorithms the server currently accepts.
  final List<String> supportedAlgorithms;

  /// Challenge expiry, when the server published it.
  final String? expiresAt;
}

/// A signing key with its algorithm, identifier and raw public bytes.
final class AuthSigningKey {
  /// Wraps [signer]; prefer the named constructors.
  AuthSigningKey({
    required this.alg,
    required this.publicKey,
    required this.identifier,
    required Uint8List Function(Uint8List message) signer,
  }) {
    _signer = signer;
  }

  /// Wraps an ECDSA P-384 key from `signing_keys.dart`.
  factory AuthSigningKey.p384(P384SigningKey key) => AuthSigningKey(
    alg: authAlgEcdsaP384,
    publicKey: key.publicKey,
    identifier: key.identifier,
    signer: key.sign,
  );

  /// Wraps an ML-DSA-65 key from `signing_keys.dart`.
  factory AuthSigningKey.mlDsa65(MlDsa65SigningKey key) => AuthSigningKey(
    alg: authAlgMlDsa65,
    publicKey: key.publicKey,
    identifier: key.identifier,
    signer: key.sign,
  );

  /// Algorithm id (`ecdsa-p384` or `ml-dsa-65`).
  final String alg;

  /// Raw single-algorithm public-key bytes.
  final Uint8List publicKey;

  /// The base58check identifier derived from [publicKey].
  final String identifier;

  late Uint8List Function(Uint8List message) _signer;

  /// Signs [message], returning the algorithm's signature bytes.
  Uint8List sign(Uint8List message) => _signer(message);

  /// The public key as unpadded base64url.
  String get publicKeyBase64Url => base64UrlNoPadding(publicKey);

  @override
  String toString() => 'AuthSigningKey($alg)';
}

/// Lazily derives and caches signing keys from a recovery mnemonic.
///
/// Both algorithms are derived from the same phrase; each has its own
/// identifier because the identifier hashes the algorithm's public key.
final class AuthKeySet {
  /// Creates a key set from a recovery [mnemonic].
  AuthKeySet.fromMnemonic(this._mnemonic, {String passphrase = ''})
    // ignore: prefer_initializing_formals
    : _passphrase = passphrase,
      _provided = const <String, AuthSigningKey>{};

  /// Creates a key set from pre-derived keys (tests and embedding).
  AuthKeySet.fromKeys(Iterable<AuthSigningKey> keys)
    : _mnemonic = null,
      _passphrase = '',
      _provided = <String, AuthSigningKey>{
        for (final key in keys) key.alg: key,
      };

  final String? _mnemonic;
  final String _passphrase;
  final Map<String, AuthSigningKey> _provided;
  final Map<String, AuthSigningKey> _cache = <String, AuthSigningKey>{};

  /// Whether this set can produce [alg].
  bool supports(String alg) =>
      _provided.containsKey(alg) ||
      (_mnemonic != null && authAlgorithmOrder.contains(alg));

  /// Every algorithm this set can produce, in wire order.
  List<String> get algorithms => <String>[
    for (final alg in authAlgorithmOrder)
      if (supports(alg)) alg,
    for (final alg in _provided.keys)
      if (!authAlgorithmOrder.contains(alg)) alg,
  ];

  /// Returns the key for [alg], deriving it on first use.
  ///
  /// Throws [ArgumentError] when [alg] is not supported by this set.
  AuthSigningKey key(String alg) {
    final cached = _cache[alg];
    if (cached != null) return cached;
    final provided = _provided[alg];
    if (provided != null) return _cache[alg] = provided;
    final mnemonic = _mnemonic;
    if (mnemonic == null) {
      throw ArgumentError.value(alg, 'alg', 'this key set cannot produce it');
    }
    final derived = switch (alg) {
      authAlgEcdsaP384 => AuthSigningKey.p384(
        deriveP384SigningKey(mnemonic, passphrase: _passphrase),
      ),
      authAlgMlDsa65 => AuthSigningKey.mlDsa65(
        deriveMlDsa65SigningKey(mnemonic, passphrase: _passphrase),
      ),
      _ => throw ArgumentError.value(
        alg,
        'alg',
        'unsupported authentication algorithm',
      ),
    };
    return _cache[alg] = derived;
  }

  @override
  String toString() =>
      'AuthKeySet(${_mnemonic == null ? algorithms.join(',') : 'mnemonic'})';
}

/// A completed authentication attempt: the outcome and the key that signed it.
final class AuthAttempt {
  /// Creates an attempt.
  const AuthAttempt({
    required this.outcome,
    required this.algorithm,
    required this.identifier,
  });

  /// The server outcome.
  final AuthOutcome outcome;

  /// The algorithm actually used (`ecdsa-p384` or `ml-dsa-65`).
  final String algorithm;

  /// The identifier that signed.
  final String identifier;
}

/// The typed result of a `TOKEN` outcome.
final class AuthTokenOutcome extends AuthOutcome {
  /// Creates a token outcome.
  const AuthTokenOutcome({
    required this.token,
    this.tokenType = 'Bearer',
    this.expiresAt,
  });

  /// The issued API token. Never log this.
  final String token;

  /// The token scheme (`Bearer` by default).
  final String tokenType;

  /// Token expiry, when the server published it.
  final String? expiresAt;

  @override
  AuthOutcomeCode get code => AuthOutcomeCode.token;

  @override
  String toString() => 'AuthTokenOutcome(expiresAt: $expiresAt)';
}

/// The typed result of an `EMAIL_SENT` outcome.
final class AuthEmailSentOutcome extends AuthOutcome {
  /// Creates an e-mail-sent outcome.
  const AuthEmailSentOutcome();

  @override
  AuthOutcomeCode get code => AuthOutcomeCode.emailSent;

  @override
  String toString() => 'AuthEmailSentOutcome()';
}

/// The typed result of a `REGISTRATION_REQUIRED` outcome.
final class AuthRegistrationRequiredOutcome extends AuthOutcome {
  /// Creates a registration-required outcome.
  const AuthRegistrationRequiredOutcome();

  @override
  AuthOutcomeCode get code => AuthOutcomeCode.registrationRequired;

  @override
  String toString() => 'AuthRegistrationRequiredOutcome()';
}

/// The typed result of a `CONFIRM_REGISTRATION` outcome.
final class AuthConfirmRegistrationOutcome extends AuthOutcome {
  /// Creates a confirm-registration outcome.
  const AuthConfirmRegistrationOutcome({this.waitSeconds});

  /// Seconds the client should wait before retrying.
  final int? waitSeconds;

  @override
  AuthOutcomeCode get code => AuthOutcomeCode.confirmRegistration;

  @override
  String toString() => 'AuthConfirmRegistrationOutcome($waitSeconds)';
}

/// The typed result of a `WAIT_TO_CHANGE_EMAIL` outcome.
final class AuthWaitToChangeEmailOutcome extends AuthOutcome {
  /// Creates a wait-to-change-email outcome.
  const AuthWaitToChangeEmailOutcome({this.waitSeconds});

  /// Seconds the client should wait before retrying.
  final int? waitSeconds;

  @override
  AuthOutcomeCode get code => AuthOutcomeCode.waitToChangeEmail;

  @override
  String toString() => 'AuthWaitToChangeEmailOutcome($waitSeconds)';
}

/// The typed result of an `INVALID_SIGNATURE` outcome.
final class AuthInvalidSignatureOutcome extends AuthOutcome {
  /// Creates an invalid-signature outcome.
  const AuthInvalidSignatureOutcome();

  @override
  AuthOutcomeCode get code => AuthOutcomeCode.invalidSignature;

  @override
  String toString() => 'AuthInvalidSignatureOutcome()';
}

/// Base type of every `ok:true` proof outcome.
sealed class AuthOutcome {
  const AuthOutcome();

  /// Machine-readable outcome code.
  AuthOutcomeCode get code;
}

/// Selects the signing algorithm from [supported], preferring [preferred].
///
/// `supported == []` is treated as "not advertised" and returns [preferred];
/// otherwise the preferred algorithm wins when offered, then the other known
/// algorithm. Returns `null` when the server offers none that the client knows.
String? selectAuthAlgorithm(List<String> supported, String preferred) {
  if (supported.isEmpty) return preferred;
  if (supported.contains(preferred)) return preferred;
  for (final alg in authAlgorithmOrder) {
    if (alg != preferred && supported.contains(alg)) return alg;
  }
  return null;
}

/// Encodes [bytes] as unpadded base64url.
String base64UrlNoPadding(List<int> bytes) =>
    base64UrlEncode(bytes).replaceAll('=', '');

/// Typed client for the aiui services key-authentication endpoints.
final class AuthClient {
  /// Creates a client for [origin].
  ///
  /// Throws [ArgumentError] for a relative origin, a non-positive timeout or an
  /// unknown [preferredAlgorithm].
  AuthClient({
    required this.origin,
    required this.httpClient,
    this.timeout = aiuiAuthRequestTimeout,
    this.preferredAlgorithm = authAlgEcdsaP384,
  }) {
    if (!origin.hasScheme || origin.host.isEmpty) {
      throw ArgumentError.value(
        origin,
        'origin',
        'an absolute origin is required',
      );
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'the timeout must be positive',
      );
    }
    if (!authAlgorithmOrder.contains(preferredAlgorithm)) {
      throw ArgumentError.value(
        preferredAlgorithm,
        'preferredAlgorithm',
        'unknown authentication algorithm',
      );
    }
  }

  /// Server origin (`https://host[:port]`, optional base path).
  ///
  /// Replaced at runtime through [setOrigin] when the configured server address
  /// changes, so an already built session re-points without being recreated.
  Uri origin;

  /// Replaces the server [origin] used by subsequent exchanges.
  ///
  /// `null` leaves the current origin unchanged: the client always needs an
  /// absolute target, and the shell applies the same fallback chain the
  /// bootstrap used. A relative or host-less origin is rejected exactly like
  /// the constructor.
  void setOrigin(Uri? origin) {
    if (origin == null || origin == this.origin) return;
    if (!origin.hasScheme || origin.host.isEmpty) {
      throw ArgumentError.value(
        origin,
        'origin',
        'an absolute origin is required',
      );
    }
    this.origin = origin;
  }

  /// The injected transport (native `dart:io`, Web `fetch`).
  final HttpClientPort httpClient;

  /// Deadline for one exchange.
  final Duration timeout;

  /// The algorithm tried first (`ecdsa-p384` by default).
  final String preferredAlgorithm;

  /// Requests a `CHALLENGE` for [key] and [intent].
  Future<AuthChallenge> requestChallenge({
    required AuthSigningKey key,
    required AuthIntent intent,
  }) async {
    final body = await _post('/api/v1/auth/challenge', <String, Object?>{
      'pubkey': key.publicKeyBase64Url,
      'alg': key.alg,
      'intent': intent.wire,
    });
    final code = _nonEmptyString(body['code']);
    if (code != 'CHALLENGE') {
      throw _protocol('expected a CHALLENGE reply, got "$code"');
    }
    return AuthChallenge(
      nonce: _requiredString(body, 'nonce'),
      identifier: _requiredString(body, 'identifier'),
      timestamp: _requiredInt(body, 'timestamp'),
      supportedAlgorithms: _stringList(body['supported_algorithms']),
      expiresAt: _nonEmptyString(body['expires_at']),
    );
  }

  /// Signs [challenge] with [key] and submits the `AUTH_PROOF`.
  ///
  /// [email] is only sent for [AuthIntent.register]. [forceRecreate] asks the
  /// server to revoke prior live tokens before issuing a new one; `false`
  /// keeps them so other devices are not signed out.
  Future<AuthOutcome> submitProof({
    required AuthSigningKey key,
    required AuthChallenge challenge,
    required AuthIntent intent,
    String? email,
    bool forceRecreate = false,
  }) async {
    final message = buildAuthMessage(
      alg: key.alg,
      identifier: challenge.identifier,
      nonce: challenge.nonce,
      timestamp: challenge.timestamp,
    );
    final signature = key.sign(message);
    final payload = <String, Object?>{
      'alg': key.alg,
      'public_key': key.publicKeyBase64Url,
      'nonce': challenge.nonce,
      'signature': base64UrlNoPadding(signature),
      'timestamp': challenge.timestamp,
      'intent': intent.wire,
      'force_recreate': forceRecreate,
    };
    final address = email?.trim();
    if (intent == AuthIntent.register &&
        address != null &&
        address.isNotEmpty) {
      payload['email'] = address;
    }
    final body = await _post('/api/v1/auth/proof', payload);
    return _outcome(body);
  }

  /// Runs the full handshake and proof, resolving the algorithm offer.
  ///
  /// Starts with [preferredAlgorithm]; when the server does not offer it but
  /// offers [authAlgMlDsa65], the ML-DSA-65 key is derived and a fresh
  /// challenge is requested for its (different) identifier. Throws
  /// [AuthClientException] with [AuthErrorCodes.unsupportedAlgorithm] when the
  /// server offers none of the client's algorithms.
  Future<AuthAttempt> authenticate({
    required AuthKeySet keys,
    required AuthIntent intent,
    String? email,
    bool forceRecreate = false,
  }) async {
    final preferred = _preferredFor(keys);
    final preferredKey = keys.key(preferred);
    var challenge = await requestChallenge(key: preferredKey, intent: intent);
    final selected = selectAuthAlgorithm(
      challenge.supportedAlgorithms,
      preferred,
    );
    if (selected == null) {
      throw const AuthClientException(
        AuthErrorCodes.unsupportedAlgorithm,
        'The server supports no authentication algorithm this client can use.',
        kind: AuthErrorKind.unsupportedAlgorithm,
      );
    }
    var key = preferredKey;
    if (selected != preferredKey.alg) {
      key = keys.key(selected);
      challenge = await requestChallenge(key: key, intent: intent);
    }
    if (challenge.identifier != key.identifier) {
      throw _protocol(
        'the challenge identifier does not match the signing key',
      );
    }
    final outcome = await submitProof(
      key: key,
      challenge: challenge,
      intent: intent,
      email: email,
      forceRecreate: forceRecreate,
    );
    return AuthAttempt(
      outcome: outcome,
      algorithm: key.alg,
      identifier: key.identifier,
    );
  }

  /// Requests a token for [keys] (`intent: token`).
  Future<AuthAttempt> login(AuthKeySet keys, {bool forceRecreate = false}) =>
      authenticate(
        keys: keys,
        intent: AuthIntent.token,
        forceRecreate: forceRecreate,
      );

  /// Registers [keys] with [email] (`intent: register`).
  Future<AuthAttempt> register(
    AuthKeySet keys,
    String email, {
    bool forceRecreate = false,
  }) => authenticate(
    keys: keys,
    intent: AuthIntent.register,
    email: email,
    forceRecreate: forceRecreate,
  );

  String _preferredFor(AuthKeySet keys) {
    if (keys.supports(preferredAlgorithm)) return preferredAlgorithm;
    for (final alg in authAlgorithmOrder) {
      if (keys.supports(alg)) return alg;
    }
    throw const AuthClientException(
      AuthErrorCodes.noRecoveryKey,
      'No signing key is available for authentication.',
      kind: AuthErrorKind.configuration,
    );
  }

  Uri _endpoint(String path) {
    final base = origin.path;
    final prefix = base.isEmpty || base == '/'
        ? ''
        : (base.endsWith('/') ? base.substring(0, base.length - 1) : base);
    return origin.replace(path: '$prefix$path');
  }

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> payload,
  ) async {
    final HttpTransportResponse response;
    try {
      response = await httpClient.send(
        HttpTransportRequest(
          method: 'POST',
          url: _endpoint(path),
          headers: const <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(payload),
        ),
        timeout: timeout,
      );
    } on HttpTransportException {
      throw const AuthClientException(
        AuthErrorCodes.networkError,
        'The authentication server could not be reached.',
        kind: AuthErrorKind.network,
      );
    } on Object {
      throw const AuthClientException(
        AuthErrorCodes.networkError,
        'The authentication server could not be reached.',
        kind: AuthErrorKind.network,
      );
    }
    return _decodeEnvelope(response);
  }

  Map<String, Object?> _decodeEnvelope(HttpTransportResponse response) {
    final status = response.statusCode;
    final body = _tryDecodeObject(response.body);
    if (body == null) {
      throw AuthClientException(
        AuthErrorCodes.invalidResponse,
        'The server returned a non-JSON response (HTTP $status).',
        kind: AuthErrorKind.protocol,
        statusCode: status,
      );
    }
    if (body['ok'] == true) {
      if (status < 200 || status >= 300) {
        throw AuthClientException(
          AuthErrorCodes.invalidResponse,
          'The server reported success with HTTP $status.',
          kind: AuthErrorKind.protocol,
          statusCode: status,
        );
      }
      return body;
    }
    if (body['ok'] == false) {
      final error = _object(body['error']);
      final code =
          _nonEmptyString(error?['code']) ??
          _nonEmptyString(body['code']) ??
          'server_error';
      final message =
          _nonEmptyString(error?['message']) ?? 'The server reported an error.';
      throw AuthClientException(
        code,
        message,
        kind: _kindFor(status, code),
        statusCode: status,
        retryAfterSeconds:
            _intValue(error?['retry_after']) ?? _intValue(body['retry_after']),
      );
    }
    throw AuthClientException(
      AuthErrorCodes.invalidResponse,
      'The server response has no ok flag.',
      kind: AuthErrorKind.protocol,
      statusCode: status,
    );
  }

  AuthOutcome _outcome(Map<String, Object?> body) {
    final code = _requiredString(body, 'code');
    return switch (code) {
      'TOKEN' => AuthTokenOutcome(
        token: _requiredString(body, 'token'),
        tokenType: _nonEmptyString(body['token_type']) ?? 'Bearer',
        expiresAt: _nonEmptyString(body['expires_at']),
      ),
      'EMAIL_SENT' => const AuthEmailSentOutcome(),
      'REGISTRATION_REQUIRED' => const AuthRegistrationRequiredOutcome(),
      'CONFIRM_REGISTRATION' => AuthConfirmRegistrationOutcome(
        waitSeconds: _intValue(body['wait_seconds']),
      ),
      'WAIT_TO_CHANGE_EMAIL' => AuthWaitToChangeEmailOutcome(
        waitSeconds: _intValue(body['wait_seconds']),
      ),
      'INVALID_SIGNATURE' => const AuthInvalidSignatureOutcome(),
      _ => throw _protocol('unexpected authentication outcome "$code"'),
    };
  }

  static AuthErrorKind _kindFor(int status, String code) {
    if (status == 401 ||
        code == AuthErrorCodes.unauthorized ||
        code == AuthErrorCodes.invalidSignature ||
        code == AuthErrorCodes.signatureInvalid) {
      return AuthErrorKind.unauthorized;
    }
    return AuthErrorKind.server;
  }

  static AuthClientException _protocol(String message) => AuthClientException(
    AuthErrorCodes.invalidResponse,
    message,
    kind: AuthErrorKind.protocol,
  );

  static Map<String, Object?>? _tryDecodeObject(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return _object(decoded);
    } on FormatException {
      return null;
    }
    return null;
  }

  static Map<String, Object?>? _object(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries) '${entry.key}': entry.value,
      };
    }
    return null;
  }

  static String _requiredString(Map<String, Object?> body, String field) {
    final value = _nonEmptyString(body[field]);
    if (value == null) throw _protocol('missing server field "$field"');
    return value;
  }

  static int _requiredInt(Map<String, Object?> body, String field) {
    final value = _intValue(body[field]);
    if (value == null) throw _protocol('missing server field "$field"');
    return value;
  }

  static int? _intValue(Object? value) => switch (value) {
    int number => number,
    num number => number.toInt(),
    String text => int.tryParse(text.trim()),
    _ => null,
  };

  static String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static List<String> _stringList(Object? value) {
    if (value is! List) return const <String>[];
    return List<String>.unmodifiable(<String>[
      for (final item in value) ?_nonEmptyString(item),
    ]);
  }
}
