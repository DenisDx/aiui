import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

final class _FakeServerAccess implements ServerAccess {
  final List<(String, String, Map<String, Object?>?)> requests =
      <(String, String, Map<String, Object?>?)>[];

  @override
  Uri? origin = Uri.parse('https://server.test');

  @override
  String? Function() get tokenProvider => () => 'token';

  @override
  Future<ServerJsonResponse> sendJson(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    requests.add((method, path, body));
    return ServerJsonResponse(
      statusCode: 200,
      body: <String, Object?>{'ok': true, 'path': path, 'method': method},
    );
  }
}

void main() {
  group('ServerAccess contracts', () {
    test('a plugin implementation can expose origin/token and respond', () async {
      final access = _FakeServerAccess();

      expect(access.origin, Uri.parse('https://server.test'));
      expect(access.tokenProvider(), 'token');

      final response = await access.sendJson(
        'PUT',
        '/api/v1/skills/demo',
        body: <String, Object?>{'description': 'd', 'text': 't'},
      );
      expect(response.statusCode, 200);
      expect(response.body['ok'], isTrue);
      expect(response.body['method'], 'PUT');
      expect(access.requests.single.$2, '/api/v1/skills/demo');
    });

    test('ServerAccessException carries code, message and optional status', () {
      const failure = ServerAccessException(
        'SKILL_NOT_FOUND',
        'missing',
        statusCode: 404,
      );
      expect(failure.code, 'SKILL_NOT_FOUND');
      expect(failure.message, 'missing');
      expect(failure.statusCode, 404);
      expect(failure.toString(), contains('SKILL_NOT_FOUND'));

      const noStatus = ServerAccessException('network_error', 'offline');
      expect(noStatus.statusCode, isNull);
    });
  });
}
