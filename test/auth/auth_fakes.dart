// Shared fakes for the auth client, session and recovery-key tests.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/ecdsa_p384.dart';
import 'package:aiui/auth/identifier.dart';
import 'package:aiui/auth/ml_dsa65.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/tools/http_client.dart';

/// Reply handler used by [FakeAuthHttpClient].
typedef AuthFakeHandler = FutureOr<HttpTransportResponse> Function(
  HttpTransportRequest request,
);

/// In-memory [HttpClientPort] that records requests and delegates to a handler.
final class FakeAuthHttpClient implements HttpClientPort {
  FakeAuthHttpClient(this.handler);

  final AuthFakeHandler handler;
  final List<HttpTransportRequest> requests = <HttpTransportRequest>[];

  @override
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  @override
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) async {
    requests.add(request);
    return handler(request);
  }
}

/// Builds a JSON response from [body].
HttpTransportResponse authJson(Object? body, {int status = 200}) =>
    HttpTransportResponse(
      statusCode: status,
      headers: const <String, String>{'content-type': 'application/json'},
      body: jsonEncode(body),
    );

/// Builds an `ok:false` auth error envelope.
HttpTransportResponse authError(
  String code,
  String message, {
  int status = 400,
  Map<String, Object?> extra = const <String, Object?>{},
}) => authJson(<String, Object?>{
  'ok': false,
  'error': <String, Object?>{'code': code, 'message': message, ...extra},
}, status: status);

/// Decodes an unpadded base64url string.
Uint8List decodeBase64Url(String value) =>
    base64Url.decode(base64Url.normalize(value));

/// A decoded request body as a string-keyed map.
Map<String, Object?> decodeBody(HttpTransportRequest request) {
  final raw = request.body;
  if (raw == null) return <String, Object?>{};
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return <String, Object?>{};
  return <String, Object?>{
    for (final entry in decoded.entries) '${entry.key}': entry.value,
  };
}

/// A tiny challenge/proof server that verifies real signatures.
///
/// It mirrors the reworked server contract: the challenge request names the key
/// by raw `pubkey` (unpadded base64url) and forbids other key fields, so the
/// fake derives the base58check `identifier` itself and returns it in the
/// `CHALLENGE` body. It stores each advertised nonce with that identifier and
/// timestamp, then on `POST /auth/proof` reconstructs the signed message and
/// verifies the signature with the corresponding `lib/auth` verifier. It reads
/// either `signature` or `sig` from the proof body, matching the documented
/// server tolerance.
final class FakeAuthServer {
  FakeAuthServer({
    required this.supportedAlgorithms,
    this.proofOutcome = const <String, Object?>{
      'ok': true,
      'code': 'TOKEN',
      'token': 'issued-api-token',
      'token_type': 'Bearer',
      'expires_at': '2026-12-07T01:00:00Z',
    },
  });

  /// Fields the challenge request accepts; the server model forbids extras.
  static const Set<String> _challengeFields = <String>{
    'pubkey',
    'key_id',
    'alg',
    'purpose',
    'intent',
  };

  /// Algorithms returned in every challenge.
  final List<String> supportedAlgorithms;

  /// The `ok:true` body returned for a valid proof.
  ///
  /// Mutable so a test can change the outcome between exchanges (for example
  /// from `REGISTRATION_REQUIRED` to `EMAIL_SENT`).
  Map<String, Object?> proofOutcome;

  /// Challenge request bodies, in order.
  final List<Map<String, Object?>> challengeBodies = <Map<String, Object?>>[];

  /// Proof request bodies, in order.
  final List<Map<String, Object?>> proofBodies = <Map<String, Object?>>[];

  /// Whether the last submitted signature verified.
  bool lastSignatureValid = false;

  /// Number of challenge requests served.
  int get challengeCount => challengeBodies.length;

  final Map<String, ({String identifier, int timestamp})> _challenges =
      <String, ({String identifier, int timestamp})>{};
  int _counter = 0;

  /// Mirrors the server's 422 for a forbidden or missing challenge key field.
  HttpTransportResponse _invalidPublicKey() =>
      authError('VALIDATION_ERROR', 'Invalid public key', status: 422);

  /// Handles one HTTP request.
  Future<HttpTransportResponse> handle(HttpTransportRequest request) async {
    final path = request.url.path;
    final body = decodeBody(request);
    if (path.endsWith('/auth/challenge')) {
      challengeBodies.add(body);
      if (body.keys.any((field) => !_challengeFields.contains(field))) {
        return _invalidPublicKey();
      }
      final pubkey = '${body['pubkey'] ?? ''}';
      if (pubkey.isEmpty) return _invalidPublicKey();
      final Uint8List publicKey;
      try {
        publicKey = decodeBase64Url(pubkey);
      } on FormatException {
        return _invalidPublicKey();
      }
      final identifier = identifierFromPublicKey(publicKey);
      final nonce = 'nonce-${++_counter}';
      final timestamp = 1764921600 + _counter;
      _challenges[nonce] = (identifier: identifier, timestamp: timestamp);
      return authJson(<String, Object?>{
        'ok': true,
        'code': 'CHALLENGE',
        'nonce': nonce,
        'identifier': identifier,
        'timestamp': timestamp,
        'supported_algorithms': supportedAlgorithms,
        'expires_at': '2026-12-07T00:01:00Z',
      });
    }
    if (path.endsWith('/auth/proof')) {
      proofBodies.add(body);
      final nonce = '${body['nonce'] ?? ''}';
      final challenge = _challenges[nonce];
      if (challenge == null) {
        return authError('NONCE_INVALID', 'Unknown or expired nonce.');
      }
      final alg = '${body['alg'] ?? ''}';
      final publicKey = decodeBase64Url('${body['public_key'] ?? ''}');
      final signatureRaw = body['signature'] ?? body['sig'];
      final signature = decodeBase64Url('${signatureRaw ?? ''}');
      final message = buildAuthMessage(
        alg: alg,
        identifier: challenge.identifier,
        nonce: nonce,
        timestamp: challenge.timestamp,
      );
      lastSignatureValid = switch (alg) {
        authAlgEcdsaP384 => verifyP384(publicKey, message, signature),
        authAlgMlDsa65 => verifyMlDsa65(publicKey, message, signature),
        _ => false,
      };
      if (!lastSignatureValid) {
        return authJson(<String, Object?>{
          'ok': true,
          'code': 'INVALID_SIGNATURE',
        });
      }
      return authJson(proofOutcome);
    }
    return authError('NOT_FOUND', 'Unknown path.', status: 404);
  }
}

/// In-memory [RecoveryKeyBackend] for tests (the "fake platform store").
final class FakeRecoveryKeyBackend implements RecoveryKeyBackend {
  /// Current document text, or `null` when absent.
  String? text;

  /// Number of reads performed.
  int reads = 0;

  /// Number of writes performed.
  int writes = 0;

  /// Number of clears performed.
  int clears = 0;

  @override
  Future<String?> read() async {
    reads++;
    return text;
  }

  @override
  Future<void> write(String value) async {
    text = value;
    writes++;
  }

  @override
  Future<void> clear() async {
    text = null;
    clears++;
  }
}
