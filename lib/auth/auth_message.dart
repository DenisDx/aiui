/// The domain-separated message signed for aiui key authentication (T2).
///
/// Pinned by `docs/aiui_client_api.md` §3.3 and `spec_aiui_user_auth.md` §6:
///
/// ```
/// aiui-auth|<alg>|<identifier>|<nonce>|<timestamp>
/// ```
///
/// `alg`, `identifier`, `nonce` and `timestamp` are the values echoed back from
/// the server challenge, encoded verbatim. Both signing algorithms sign the
/// UTF-8 bytes of this string.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Algorithm id for ECDSA P-384 (the client default).
const String authAlgEcdsaP384 = 'ecdsa-p384';

/// Algorithm id for ML-DSA-65.
const String authAlgMlDsa65 = 'ml-dsa-65';

/// Prefix of the signed authentication message.
const String authMessagePrefix = 'aiui-auth';

/// Field separator of the signed authentication message.
const String authMessageSeparator = '|';

/// Builds the UTF-8 bytes signed during authentication.
///
/// [timestamp] is integer Unix seconds; [nonce] and [identifier] are the
/// challenge values. The result is deterministic for the same inputs.
Uint8List buildAuthMessage({
  required String alg,
  required String identifier,
  required String nonce,
  required int timestamp,
}) {
  final message = <String>[
    authMessagePrefix,
    alg,
    identifier,
    nonce,
    '$timestamp',
  ].join(authMessageSeparator);
  return Uint8List.fromList(utf8.encode(message));
}
