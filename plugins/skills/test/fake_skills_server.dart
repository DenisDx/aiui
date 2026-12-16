// In-memory ServerAccess fake for the skills plugin tests.

import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:skills_package/skills.dart';

final class FakeSkillsServer implements ServerAccess {
  FakeSkillsServer({
    Object? initialOrigin = _unset,
    Object? initialToken = _unset,
  }) : _origin = identical(initialOrigin, _unset)
           ? Uri.parse('https://server.test')
           : initialOrigin as Uri?,
       _token = identical(initialToken, _unset)
           ? 'token'
           : initialToken as String?;

  static const Object _unset = Object();

  Uri? _origin;
  String? _token;

  /// Changes the server origin (null = no server configured).
  set origin(Uri? value) => _origin = value;

  /// Changes the account token (null = signed out).
  set token(String? value) => _token = value;

  @override
  Uri? get origin => _origin;

  @override
  String? Function() get tokenProvider => () => _token;

  final Map<String, SkillDetail> stored = <String, SkillDetail>{};
  final List<(String, String, Map<String, Object?>?)> requests =
      <(String, String, Map<String, Object?>?)>[];

  Object? listError;
  Object? getError;
  Object? putError;
  Object? deleteError;

  @override
  Future<ServerJsonResponse> sendJson(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    requests.add((method, path, body));
    if (method == 'GET' && path == '/api/v1/skills') {
      final error = listError;
      if (error != null) throw error;
      return ServerJsonResponse(
        statusCode: 200,
        body: <String, Object?>{
          'ok': true,
          'skills': <Object?>[
            for (final skill in stored.values)
              <String, Object?>{
                'id': skill.id,
                'description': skill.description,
                'size': skill.text.length,
                'updated': '2026-12-16T10:00:00+00:00',
              },
          ],
        },
      );
    }
    const prefix = '/api/v1/skills/';
    if (path.startsWith(prefix)) {
      final id = Uri.decodeComponent(path.substring(prefix.length));
      if (method == 'GET') {
        final error = getError;
        if (error != null) throw error;
        final skill = stored[id];
        if (skill == null) {
          throw const ServerAccessException(
            'SKILL_NOT_FOUND',
            'missing',
            statusCode: 404,
          );
        }
        return ServerJsonResponse(
          statusCode: 200,
          body: <String, Object?>{
            'ok': true,
            'skill': <String, Object?>{
              'id': skill.id,
              'description': skill.description,
              'text': skill.text,
            },
          },
        );
      }
      if (method == 'PUT') {
        final error = putError;
        if (error != null) throw error;
        final description = body?['description'] as String? ?? '';
        final text = body?['text'] as String? ?? '';
        if (description.trim().isEmpty) {
          throw const ServerAccessException(
            'VALIDATION_ERROR',
            'description required',
            statusCode: 422,
          );
        }
        stored[id] = SkillDetail(
          id: id,
          description: description,
          text: text,
        );
        return ServerJsonResponse(
          statusCode: 200,
          body: <String, Object?>{
            'ok': true,
            'skill': <String, Object?>{
              'id': id,
              'description': description,
              'size': text.length,
              'updated': '2026-12-16T10:00:00+00:00',
            },
          },
        );
      }
      if (method == 'DELETE') {
        final error = deleteError;
        if (error != null) throw error;
        if (stored.remove(id) == null) {
          throw const ServerAccessException(
            'SKILL_NOT_FOUND',
            'missing',
            statusCode: 404,
          );
        }
        return const ServerJsonResponse(
          statusCode: 200,
          body: <String, Object?>{'ok': true},
        );
      }
    }
    throw const ServerAccessException(
      'VALIDATION_ERROR',
      'unexpected request',
      statusCode: 422,
    );
  }
}
