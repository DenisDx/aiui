/// REST client for the account's server skills (`spec_skills.md` §6).
///
/// Talks only through the SDK [ServerAccess] service; the plugin never holds
/// an HTTP client or the bearer token itself.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Allowed shape of a `skill_id` (`^[a-z0-9_]{1,100}$`).
final RegExp skillIdPattern = RegExp(r'^[a-z0-9_]{1,100}$');

/// Whether [id] is a valid `skill_id`.
bool isValidSkillId(String id) => skillIdPattern.hasMatch(id);

/// Validates [id] against [skillIdPattern].
///
/// Throws a [ServerAccessException] with code `VALIDATION_ERROR` before any
/// request is sent when the shape is invalid.
void validateSkillId(String id) {
  if (!isValidSkillId(id)) {
    throw const ServerAccessException(
      'VALIDATION_ERROR',
      r'Skill id must match ^[a-z0-9_]{1,100}$',
      statusCode: 422,
    );
  }
}

/// One skill row returned by `GET /api/v1/skills`.
final class SkillSummary {
  /// Creates a skill summary.
  const SkillSummary({
    required this.id,
    required this.description,
    this.size = 0,
    this.updated = '',
  });

  /// Parses one `skills[]` entry, tolerating missing optional fields.
  factory SkillSummary.fromJson(Map<String, Object?> json) => SkillSummary(
    id: _string(json['id']),
    description: _string(json['description']),
    size: _int(json['size']) ?? 0,
    updated: _string(json['updated']),
  );

  /// Skill id (file name without `.md`).
  final String id;

  /// One-line description shown in the model index.
  final String description;

  /// Stored file size in bytes, when reported.
  final int size;

  /// Server `updated` timestamp, when reported.
  final String updated;
}

/// One skill with its full instruction text (`GET /api/v1/skills/{id}`).
final class SkillDetail {
  /// Creates a skill with its body.
  const SkillDetail({
    required this.id,
    required this.description,
    required this.text,
  });

  /// Skill id.
  final String id;

  /// One-line description.
  final String description;

  /// Markdown/instruction body.
  final String text;
}

/// Typed operations over `/api/v1/skills`.
final class SkillsClient {
  /// Creates a client over the host's [ServerAccess].
  const SkillsClient(this.access);

  /// Host-provided authenticated server access.
  final ServerAccess access;

  /// Lists the account's skills (newest first as returned by the server).
  Future<List<SkillSummary>> list() async {
    final response = await access.sendJson('GET', '/api/v1/skills');
    final raw = response.body['skills'];
    if (raw is! List) {
      throw const ServerAccessException(
        'invalid_response',
        'The server response did not contain a skills list.',
      );
    }
    final result = <SkillSummary>[];
    for (final item in raw) {
      if (item is Map) result.add(SkillSummary.fromJson(_map(item)));
    }
    return result;
  }

  /// Fetches one skill with its full body.
  Future<SkillDetail> get(String id) async {
    validateSkillId(id);
    final response = await access.sendJson(
      'GET',
      '/api/v1/skills/${Uri.encodeComponent(id)}',
    );
    final raw = response.body['skill'];
    if (raw is! Map) {
      throw const ServerAccessException(
        'invalid_response',
        'The server response did not contain a skill.',
      );
    }
    final json = _map(raw);
    return SkillDetail(
      id: _string(json['id'], fallback: id),
      description: _string(json['description']),
      text: _string(json['text']),
    );
  }

  /// Adds or replaces skill [id] with [description] and [text].
  Future<void> put(
    String id, {
    required String description,
    required String text,
  }) async {
    validateSkillId(id);
    await access.sendJson(
      'PUT',
      '/api/v1/skills/${Uri.encodeComponent(id)}',
      body: <String, Object?>{'description': description, 'text': text},
    );
  }

  /// Deletes skill [id].
  Future<void> delete(String id) async {
    validateSkillId(id);
    await access.sendJson(
      'DELETE',
      '/api/v1/skills/${Uri.encodeComponent(id)}',
    );
  }
}

Map<String, Object?> _map(Map<Object?, Object?> raw) => <String, Object?>{
  for (final entry in raw.entries) '${entry.key}': entry.value,
};

String _string(Object? value, {String fallback = ''}) =>
    value is String ? value : fallback;

int? _int(Object? value) => value is int ? value : null;
