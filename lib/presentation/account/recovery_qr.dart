/// Recovery-key QR payload helpers (proposal T19).
///
/// The QR payload is exactly the canonical phrase produced by
/// [mnemonicToString], so showing and scanning a key stay consistent. These
/// helpers never log the phrase.
library;

import '../../auth/mnemonic.dart';

/// Returns the QR payload for [words]: the canonical space-joined phrase.
String recoveryQrData(List<String> words) => mnemonicToString(words);

/// Parses [text] as a recovery-key phrase.
///
/// Leading/trailing whitespace is ignored and runs of whitespace separate the
/// words. Returns the normalized words when [text] is a complete, checksum-valid
/// 12-word BIP-39 phrase, otherwise `null`.
List<String>? recoveryQrWords(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  if (!validateMnemonicPhrase(trimmed).isValid) return null;
  return trimmed.split(RegExp(r'\s+'));
}
