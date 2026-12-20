/// Resolves speaker-voice embeddings from config entries and server assets.
///
/// `diarization.voices[].embeddings` entries are either inline base64 vectors
/// or `storage:<filename>` references. Resolution is total: malformed entries,
/// missing clients and unreachable assets are skipped instead of throwing.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../server/aiui_server_client.dart';
import '../settings/app_config_schema.dart';

/// Returns the `voice_recognition.speakers` map of [content] keyed by speaker
/// id, or an empty map when the branch is absent or malformed.
///
/// Only object entries with a non-empty speaker id are included; each value is
/// copied to a `Map<String, Object?>` so callers can safely update the map
/// before writing it back through `ServerConfigSync.save`.
Map<String, Object?> serverConfigSpeakers(Map<String, Object?> content) {
  final branch = content['voice_recognition'];
  if (branch is! Map) return <String, Object?>{};
  final raw = branch['speakers'];
  if (raw is! Map) return <String, Object?>{};
  final speakers = <String, Object?>{};
  for (final entry in raw.entries) {
    final id = '${entry.key}'.trim();
    final value = entry.value;
    if (id.isEmpty || value is! Map) continue;
    speakers[id] = <String, Object?>{
      for (final field in value.entries) '${field.key}': field.value,
    };
  }
  return speakers;
}

/// Resolves [voice]'s raw embedding entries into decoded vectors.
///
/// Base64 entries are decoded locally. Each unique `storage:<filename>`
/// reference is downloaded through [assetsClient] (`GET /api/v1/assets/...`)
/// and parsed from `{name, embeddings: [[...], ...]}`. Without a client,
/// storage references yield no local embeddings; failures and malformed
/// payloads are skipped, so the result may be empty or partial.
Future<List<Float32List>> resolveSpeakerVoiceEmbeddings(
  SpeakerVoice voice,
  AiuiServerClient? assetsClient,
) async {
  final result = <Float32List>[];
  final seenAssets = <String>{};
  for (final entry in voice.embeddings) {
    switch (SpeakerVoice.classifyEmbedding(entry)) {
      case SpeakerEmbeddingKind.base64:
        final decoded = SpeakerVoice.decodeEmbedding(entry);
        if (decoded != null) result.add(decoded);
      case SpeakerEmbeddingKind.storageReference:
        final filename = SpeakerVoice.storageReferenceFilename(entry);
        if (filename == null || !seenAssets.add(filename)) continue;
        if (assetsClient == null) continue;
        result.addAll(
          await fetchSpeakerAssetEmbeddings(assetsClient, filename),
        );
    }
  }
  return List<Float32List>.unmodifiable(result);
}

/// Downloads and parses the embeddings stored in the asset [filename].
///
/// Returns an empty list when the asset is missing, unreachable, or malformed;
/// decoding failures are skipped instead of throwing.
Future<List<Float32List>> fetchSpeakerAssetEmbeddings(
  AiuiServerClient client,
  String filename,
) async {
  try {
    final bytes = await client.fetchAsset(filename);
    final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    if (decoded is! Map) return const <Float32List>[];
    final raw = decoded['embeddings'];
    if (raw is! List) return const <Float32List>[];
    final result = <Float32List>[];
    for (final item in raw) {
      if (item is List) {
        final values = <double>[];
        var valid = true;
        for (final value in item) {
          if (value is num && value.isFinite) {
            values.add(value.toDouble());
          } else {
            valid = false;
            break;
          }
        }
        if (valid && values.isNotEmpty) {
          result.add(Float32List.fromList(values));
        }
      } else if (item is String) {
        final decoded = SpeakerVoice.decodeEmbedding(item);
        if (decoded != null) result.add(decoded);
      }
    }
    return result;
  } on Object {
    return const <Float32List>[];
  }
}
