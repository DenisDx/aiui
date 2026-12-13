// The `/api/v1/files` client: list, read and write the encrypted file store.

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
}
