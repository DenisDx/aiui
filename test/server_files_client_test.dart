// The `/api/v1/files` client: list, read and write the encrypted file store.

import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/server/server_models.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

AiuiServerClient _client(FakeHttpClient http) => AiuiServerClient(
  origin: Uri.parse('https://server.test'),
  apiToken: _token,
  httpClient: http,
);

void main() {
  test('fetchFiles parses metadata', () async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{
        'ok': true,
        'files': <Object?>[
          <String, Object?>{
            'key': 'app_settings',
            'revision': 'rev-1',
            'size': 42,
            'updated_at': 1700000000000,
          },
          <String, Object?>{'key': 'other', 'revision': 'rev-2', 'size': 0},
        ],
      }),
    );

    final files = await _client(http).fetchFiles();

    expect(files, hasLength(2));
    expect(files[0].key, 'app_settings');
    expect(files[0].revision, 'rev-1');
    expect(files[0].size, 42);
    expect(files[0].updatedAt, 1700000000000);
    expect(files[1].updatedAt, isNull);
    expect(http.requests.single.url.path, '/api/v1/files');
  });

  test('fetchFile returns the base64 source', () async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'file',
        'key': 'app_settings',
        'source': base64Encode(utf8.encode('{ schema_version: 1 }')),
        'revision': 'rev-1',
      }),
    );

    final file = await _client(http).fetchFile('app_settings');

    expect(file.key, 'app_settings');
    expect(file.revision, 'rev-1');
    expect(utf8.decode(base64Decode(file.source)), '{ schema_version: 1 }');
    expect(http.requests.single.url.path, '/api/v1/files/app_settings');
  });

  test('file timestamps parse ISO-8601 into epoch milliseconds', () async {
    final http = FakeHttpClient((request) {
      if (request.url.path == '/api/v1/files') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[
            <String, Object?>{
              'key': 'app_settings',
              'revision': 'rev-1',
              'size': 1,
              'updated_at': '2026-12-19T10:00:00+00:00',
            },
          ],
        });
      }
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'file',
        'key': 'app_settings',
        'source': 'e30=',
        'revision': 'rev-1',
        'updated_at': '2026-12-19T10:00:00+00:00',
      });
    });

    final files = await _client(http).fetchFiles();
    final file = await _client(http).fetchFile('app_settings');

    final expected = DateTime.utc(2026, 12, 19, 10).millisecondsSinceEpoch;
    expect(files.single.updatedAt, expected);
    expect(file.updatedAt, expected);
  });

  test('a missing file keeps FILE_EMPTY', () async {
    final http = FakeHttpClient(
      (_) => errorResponse('FILE_EMPTY', 'no file', status: 404),
    );

    await expectLater(
      _client(http).fetchFile('app_settings'),
      throwsA(
        isA<AiuiServerException>()
            .having((error) => error.code, 'code', 'FILE_EMPTY')
            .having((error) => error.statusCode, 'status', 404),
      ),
    );
  });

  test('putFile sends the base64 source and expected revision', () async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{'ok': true, 'revision': 'rev-2'}),
    );

    final revision = await _client(http).putFile('app_settings', 'c291cmNl');

    expect(revision, 'rev-2');
    final request = http.requests.single;
    expect(request.method, 'PUT');
    expect(request.url.path, '/api/v1/files/app_settings');
    expect(jsonDecode(request.body!), <String, Object?>{
      'source': 'c291cmNl',
      'expected_revision': null,
    });
  });

  test('a missing files list is a protocol error', () async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{'ok': true}),
    );

    await expectLater(
      _client(http).fetchFiles(),
      throwsA(
        isA<AiuiServerException>().having(
          (error) => error.code,
          'code',
          'invalid_response',
        ),
      ),
    );
  });

  group('assets', () {
    test('fetchAssets parses metadata', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[
            <String, Object?>{
              'name': 'speakers.one',
              'size': 128,
              'updated': '2026-12-19T10:00:00+00:00',
            },
            <String, Object?>{'name': 'speakers.two', 'size': 0},
          ],
        }),
      );

      final assets = await _client(http).fetchAssets();

      expect(assets, hasLength(2));
      expect(assets[0].name, 'speakers.one');
      expect(assets[0].size, 128);
      expect(assets[0].updated, '2026-12-19T10:00:00+00:00');
      expect(assets[0].updatedAt, DateTime.utc(2026, 12, 19, 10));
      expect(assets[1].name, 'speakers.two');
      expect(assets[1].updated, isNull);
      expect(assets[1].updatedAt, isNull);
      final request = http.requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/assets');
      expect(request.headers['Authorization'], 'Bearer $_token');
    });

    test('fetchAsset returns the exact raw bytes', () async {
      final payload = Uint8List.fromList(<int>[0, 1, 255, 10, 128]);
      final http = FakeHttpClient(
        (_) => HttpTransportResponse(
          statusCode: 200,
          headers: const <String, String>{
            'content-type': 'application/octet-stream',
          },
          bodyBytes: payload,
        ),
      );

      final bytes = await _client(http).fetchAsset('speakers.one');

      expect(bytes, payload);
      final request = http.requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/assets/speakers.one');
      expect(request.headers['Authorization'], 'Bearer $_token');
    });

    test('fetchAsset falls back to UTF-8 when only text is provided', () async {
      final http = FakeHttpClient(
        (_) => const HttpTransportResponse(
          statusCode: 200,
          body: '{"name":"speakers.one"}',
        ),
      );

      final bytes = await _client(http).fetchAsset('speakers.one');

      expect(utf8.decode(bytes), '{"name":"speakers.one"}');
    });

    test('a missing asset keeps ASSET_NOT_FOUND', () async {
      final http = FakeHttpClient(
        (_) => errorResponse('ASSET_NOT_FOUND', 'asset not found', status: 404),
      );

      await expectLater(
        _client(http).fetchAsset('speakers.one'),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'ASSET_NOT_FOUND')
              .having((error) => error.statusCode, 'status', 404),
        ),
      );
    });

    test('putAsset sends raw bytes as octet-stream', () async {
      final payload = Uint8List.fromList(<int>[0, 1, 255, 10]);
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'file': <String, Object?>{
            'name': 'speakers.one',
            'size': 4,
            'updated': '2026-12-19T10:00:00+00:00',
          },
        }),
      );

      await _client(http).putAsset('speakers.one', payload);

      final request = http.requests.single;
      expect(request.method, 'PUT');
      expect(request.url.path, '/api/v1/assets/speakers.one');
      expect(request.headers['Authorization'], 'Bearer $_token');
      expect(request.headers['Content-Type'], 'application/octet-stream');
      expect(request.bodyBytes, payload);
      expect(request.body, isNull);
    });

    test('putAsset surfaces quota errors', () async {
      final http = FakeHttpClient(
        (_) => errorResponse(
          'QUOTA_EXCEEDED',
          'assets quota exceeded',
          status: 413,
        ),
      );

      await expectLater(
        _client(http).putAsset('speakers.one', Uint8List(1)),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'QUOTA_EXCEEDED')
              .having((error) => error.statusCode, 'status', 413),
        ),
      );
    });

    test('deleteAsset sends DELETE and keeps ASSET_NOT_FOUND', () async {
      final deleted = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await _client(deleted).deleteAsset('speakers.one');

      final request = deleted.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/v1/assets/speakers.one');
      expect(request.headers['Authorization'], 'Bearer $_token');

      final missing = FakeHttpClient(
        (_) => errorResponse('ASSET_NOT_FOUND', 'not found', status: 404),
      );
      await expectLater(
        _client(missing).deleteAsset('speakers.one'),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'ASSET_NOT_FOUND')
              .having((error) => error.statusCode, 'status', 404),
        ),
      );
    });

    test('a missing assets list is a protocol error', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await expectLater(
        _client(http).fetchAssets(),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.code,
            'code',
            'invalid_response',
          ),
        ),
      );
    });
  });
}
