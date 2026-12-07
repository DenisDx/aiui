/// BIP-39 English 12-word mnemonic handling (proposal T2).
///
/// Only the 12-word form (128-bit entropy + 4-bit checksum) is supported: it is
/// the aiui recovery-key format. The derivation consumes the phrase itself as
/// PBKDF2 password text (`spec_auth_key_derivation.md` §2).
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';

import 'bip39_wordlist.dart';

/// Number of words in an aiui recovery key.
const int mnemonicWordCount = 12;

/// Number of entropy bytes behind a 12-word mnemonic.
const int mnemonicEntropyBytes = 16;

/// Status of one word for word-by-word validation / dictionary highlighting.
enum MnemonicWordStatus {
  /// The slot is empty.
  empty,

  /// The word is in the BIP-39 English dictionary.
  valid,

  /// The word is not in the BIP-39 English dictionary.
  unknown,
}

/// Result of validating a (possibly partial) mnemonic.
final class MnemonicValidation {
  /// Creates a validation result.
  const MnemonicValidation({
    required this.words,
    required this.checksumValid,
    required this.isComplete,
  });

  /// Per-word status, in input order.
  final List<MnemonicWordStatus> words;

  /// Whether the checksum matches; meaningful only when [isComplete] is true.
  final bool checksumValid;

  /// Whether all [mnemonicWordCount] slots hold dictionary words.
  final bool isComplete;

  /// Whether the phrase is a complete, checksum-valid 12-word mnemonic.
  bool get isValid => isComplete && checksumValid;
}

/// Returns `true` when [word] is one of the 2048 BIP-39 English words.
bool isMnemonicWord(String word) => _wordIndex.containsKey(word);

/// Joins [words] with single spaces, the canonical BIP-39 representation.
String mnemonicToString(List<String> words) => words.join(' ');

/// Generates a fresh 12-word mnemonic using [random] (secure by default).
///
/// The caller must store the returned phrase; it is the user's only secret.
List<String> generateMnemonic([Random? random]) {
  final rng = random ?? Random.secure();
  final entropy = Uint8List(mnemonicEntropyBytes);
  for (var i = 0; i < entropy.length; i++) {
    entropy[i] = rng.nextInt(256);
  }
  return entropyToMnemonic(entropy);
}

/// Converts 16 entropy bytes into the corresponding 12-word mnemonic.
///
/// Throws [ArgumentError] when [entropy] is not exactly 16 bytes.
List<String> entropyToMnemonic(Uint8List entropy) {
  if (entropy.length != mnemonicEntropyBytes) {
    throw ArgumentError.value(
      entropy.length,
      'entropy',
      'A 12-word mnemonic needs exactly $mnemonicEntropyBytes bytes',
    );
  }

  final checksumBits = SHA256Digest().process(entropy)[0] >> 4;
  final combined = (_bytesToBigInt(entropy) << 4) | BigInt.from(checksumBits);

  final words = <String>[];
  for (var i = 0; i < mnemonicWordCount; i++) {
    final shift = (mnemonicWordCount - 1 - i) * 11;
    final index = ((combined >> shift) & BigInt.from(0x7ff)).toInt();
    words.add(bip39EnglishWords[index]);
  }
  return words;
}

/// Recovers the 16 entropy bytes from a complete 12-word mnemonic.
///
/// Throws [FormatException] when the phrase is incomplete, has an unknown
/// word, or fails its checksum.
Uint8List mnemonicToEntropy(List<String> words) {
  final validation = validateMnemonic(words);
  if (!validation.isComplete) {
    throw const FormatException('Mnemonic must contain 12 dictionary words');
  }
  if (!validation.checksumValid) {
    throw const FormatException('Mnemonic checksum mismatch');
  }

  var combined = BigInt.zero;
  for (final word in words) {
    combined = (combined << 11) | BigInt.from(_wordIndex[word]!);
  }
  final entropy = combined >> 4;

  final out = Uint8List(mnemonicEntropyBytes);
  var value = entropy;
  for (var i = out.length - 1; i >= 0; i--) {
    out[i] = (value & BigInt.from(0xff)).toInt();
    value >>= 8;
  }
  return out;
}

/// Validates [words] word by word and checks the BIP-39 checksum.
///
/// Partial input is supported: [MnemonicValidation.words] reports each slot,
/// [MnemonicValidation.isComplete] is true only for 12 dictionary words, and
/// [MnemonicValidation.checksumValid] is false unless the phrase is complete
/// and valid.
MnemonicValidation validateMnemonic(List<String> words) {
  final statuses = <MnemonicWordStatus>[];
  var complete = words.length == mnemonicWordCount;
  for (final word in words) {
    if (word.trim().isEmpty) {
      statuses.add(MnemonicWordStatus.empty);
      complete = false;
    } else if (isMnemonicWord(word)) {
      statuses.add(MnemonicWordStatus.valid);
    } else {
      statuses.add(MnemonicWordStatus.unknown);
      complete = false;
    }
  }

  if (!complete) {
    return MnemonicValidation(
      words: statuses,
      checksumValid: false,
      isComplete: false,
    );
  }

  var combined = BigInt.zero;
  for (final word in words) {
    combined = (combined << 11) | BigInt.from(_wordIndex[word]!);
  }
  final entropy = combined >> 4;
  final expectedChecksum = combined & BigInt.from(0xf);

  final entropyBytes = Uint8List(mnemonicEntropyBytes);
  var value = entropy;
  for (var i = entropyBytes.length - 1; i >= 0; i--) {
    entropyBytes[i] = (value & BigInt.from(0xff)).toInt();
    value >>= 8;
  }
  final actualChecksum = SHA256Digest().process(entropyBytes)[0] >> 4;

  return MnemonicValidation(
    words: statuses,
    checksumValid: actualChecksum == expectedChecksum.toInt(),
    isComplete: true,
  );
}

/// Splits a whitespace-separated phrase and validates it.
MnemonicValidation validateMnemonicPhrase(String phrase) {
  final trimmed = phrase.trim();
  if (trimmed.isEmpty) return validateMnemonic(const <String>[]);
  return validateMnemonic(trimmed.split(RegExp(r'\s+')));
}

BigInt _bytesToBigInt(Uint8List bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}

final Map<String, int> _wordIndex = <String, int>{
  for (var i = 0; i < bip39EnglishWords.length; i++) bip39EnglishWords[i]: i,
};
