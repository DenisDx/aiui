// The `GET`/`PUT /api/v1/config` client contract and error mapping.

import 'dart:convert';

import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/server/server_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

AiuiServerClient _client(FakeHttpClient http) => AiuiServerClient(
  origin: Uri.parse('https://server.test'),
  apiToken: _token,
  httpClient: http,
);

void main() {
  group('server config client', () {
    test('fetchServerConfig reads the user layer and its revision', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'shared',
          'config': <String, Object?>{
            'nodes': <String, Object?>{'sound_device': <String, Object?>{}},
            'codices': <String, Object?>{'default_id': 'default'},
          },
          'revision': 'rev-1',
          'etag': 'rev-1',
          'updated_at': 1700000000123,
        }),
      );

      final document = await _client(http).fetchServerConfig();

      expect(document.revision, 'rev-1');
      expect(document.updatedAt, 1700000000123);
      expect(document.config['nodes'], isA<Map>());
      expect(http.requests.single.method, 'GET');
      expect(http.requests.single.url.path, '/api/v1/config');
      expect(http.requests.single.headers['Authorization'], 'Bearer $_token');
    });

    test('an absent updated_at is null on both reads and writes', () async {
      final http = FakeHttpClient(
        (request) => jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'shared',
          if (request.method == 'GET') 'config': const <String, Object?>{},
          'revision': 'rev-1',
          'etag': 'rev-1',
        }),
      );

      final document = await _client(http).fetchServerConfig();
      final write = await _client(http).writeServerConfig(
        config: const <String, Object?>{},
        expectedRevision: 'rev-1',
      );

      expect(document.updatedAt, isNull);
      expect(write.updatedAt, isNull);
    });

    test('writeServerConfig sends config and the expected revision', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'shared',
          'revision': 'rev-2',
          'etag': 'rev-2',
          'updated_at': 1700000000456,
        }),
      );

      final write = await _client(http).writeServerConfig(
        config: <String, Object?>{
          'nodes': <String, Object?>{'screen_chat': <String, Object?>{}},
        },
        expectedRevision: 'rev-1',
      );

      expect(write.revision, 'rev-2');
      expect(write.updatedAt, 1700000000456);
      final request = http.requests.single;
      expect(request.method, 'PUT');
      expect(request.url.path, '/api/v1/config');
      expect(request.headers['Authorization'], 'Bearer $_token');
      expect(request.headers['Content-Type'], 'application/json');
      expect(jsonDecode(request.body!), <String, Object?>{
        'config': <String, Object?>{
          'nodes': <String, Object?>{'screen_chat': <String, Object?>{}},
        },
        'expected_revision': 'rev-1',
      });
    });

    test('deleteServerConfig resets through DELETE and returns the revision', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'shared',
          'revision': 'rev-3',
          'etag': 'rev-3',
          'updated_at': 1700000000789,
        }),
      );

      final write = await _client(http).deleteServerConfig();

      expect(write.revision, 'rev-3');
      expect(write.updatedAt, 1700000000789);
      final request = http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/v1/config');
      expect(request.headers['Authorization'], 'Bearer $_token');
    });

    test('a non-ok DELETE answer is a typed failure', () async {
      final http = FakeHttpClient(
        (_) => errorResponse('STORAGE_ERROR', 'reset failed', status: 500),
      );

      await expectLater(
        _client(http).deleteServerConfig(),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'STORAGE_ERROR')
              .having((error) => error.statusCode, 'status', 500),
        ),
      );
    });

    test('a 409 REVISION_CONFLICT maps to a typed server error', () async {
      final http = FakeHttpClient(
        (_) => errorResponse(
          'REVISION_CONFLICT',
          'The user config changed; re-read before saving',
          status: 409,
        ),
      );

      await expectLater(
        _client(http).writeServerConfig(
          config: const <String, Object?>{},
          expectedRevision: 'rev-1',
        ),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'REVISION_CONFLICT')
              .having((error) => error.statusCode, 'status', 409)
              .having(
                (error) => error.kind,
                'kind',
                AiuiServerErrorKind.server,
              ),
        ),
      );
    });

    test('428 and 422 keep their server codes', () async {
      for (final failure in <(int, String)>[
        (428, 'REVISION_REQUIRED'),
        (422, 'VALIDATION_ERROR'),
      ]) {
        final http = FakeHttpClient(
          (_) => errorResponse(failure.$2, 'rejected', status: failure.$1),
        );

        await expectLater(
          _client(http).writeServerConfig(config: const <String, Object?>{}),
          throwsA(
            isA<AiuiServerException>()
                .having((error) => error.code, 'code', failure.$2)
                .having((error) => error.statusCode, 'status', failure.$1),
          ),
        );
      }
    });

    test('401 on the config path is unauthorized', () async {
      final http = FakeHttpClient(
        (_) => errorResponse(
          'UNAUTHORIZED',
          'Invalid or expired token',
          status: 401,
        ),
      );

      await expectLater(
        _client(http).fetchServerConfig(),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.kind,
            'kind',
            AiuiServerErrorKind.unauthorized,
          ),
        ),
      );
    });

    test('a malformed config response is a protocol error', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'shared',
          'revision': 'rev-1',
        }),
      );

      await expectLater(
        _client(http).fetchServerConfig(),
        throwsA(
          isA<AiuiServerException>()
              .having(
                (error) => error.kind,
                'kind',
                AiuiServerErrorKind.protocol,
              )
              .having((error) => error.code, 'code', 'invalid_response'),
        ),
      );
    });
  });
}
