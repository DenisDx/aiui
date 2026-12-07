/// aiui client-side authentication crypto primitives (proposal T2).
///
/// Public surface:
/// - [identifierFromPublicKey] — base58check identifier from key bytes;
/// - [generateMnemonic] / [validateMnemonic] — BIP-39 English 12-word phrase;
/// - [recoverySeed] / [deriveP384Scalar] / [deriveMlDsa65Seed] — pinned
///   derivation (`spec_auth_key_derivation.md`);
/// - [deriveP384SigningKey] / [deriveMlDsa65SigningKey] and the signing keys;
/// - [buildAuthMessage] — the domain-separated message to sign.
library;

export 'auth_message.dart';
export 'base58.dart';
export 'bip39_wordlist.dart' show bip39EnglishWords;
export 'ecdsa_p384.dart';
export 'identifier.dart';
export 'key_derivation.dart';
export 'ml_dsa65.dart';
export 'mnemonic.dart';
export 'signing_keys.dart';
