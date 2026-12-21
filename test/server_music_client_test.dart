// The `/api/v1/music` client: list, upload and delete uploaded recordings.

import 'dart:typed_data';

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
  test('fetchMusic parses entries with and without sha256', () async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{
        'ok': true,
        'files': <Object?>[
          <String, Object?>{
            'name': 'song_one.mp3',
            'size': 128,
            'updated': '2026-12-19T10:00:00+00:00',
            'sha256': 'deadbeef',
          },
          <String, Object?>{
            'name': 'song_two.mp3',
            'size': 0,
            'updated': 'not-a-timestamp',
          },
        ],
      }),
    );

    final files = await _client(http).fetchMusic();

    expect(files, hasLength(2));
    expect(files[0], isA<MusicFile>());
    expect(files[0].name, 'song_one.mp3');
    expect(files[0].size, 128);
    expect(files[0].updatedAt, DateTime.utc(2026, 12, 19, 10));
    expect(files[0].sha256, 'deadbeef');
    expect(files[1].name, 'song_two.mp3');
    expect(files[1].size, 0);
    expect(files[1].updatedAt, isNull);
    expect(files[1].sha256, isNull);
    final request = http.requests.single;
    expect(request.method, 'GET');
    expect(request.url.path, '/api/v1/music');
    expect(request.headers['Authorization'], 'Bearer $_token');
  });

  test('a missing music list is a protocol error', () async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{'ok': true}),
    );

    await expectLater(
      _client(http).fetchMusic(),
      throwsA(
        isA<AiuiServerException>().having(
          (error) => error.code,
          'code',
          'invalid_response',
        ),
      ),
    );
  });

  test('putMusic sends raw bytes as octet-stream under the encoded name', () async {
    final payload = Uint8List.fromList(<int>[0, 1, 255, 10]);
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{
        'ok': true,
        'file': <String, Object?>{
          'name': 'song_one.mp3',
          'size': 4,
          'updated': '2026-12-19T10:00:00+00:00',
        },
      }),
    );

    await _client(http).putMusic('song_one.mp3', payload);

    final request = http.requests.single;
    expect(request.method, 'PUT');
    expect(request.url.path, '/api/v1/music/song_one.mp3');
    expect(request.headers['Authorization'], 'Bearer $_token');
    expect(request.headers['Content-Type'], 'application/octet-stream');
    expect(request.bodyBytes, payload);
    expect(request.body, isNull);
  });

  test('putMusic surfaces quota errors', () async {
    final http = FakeHttpClient(
      (_) => errorResponse(
        'QUOTA_EXCEEDED',
        'music quota exceeded',
        status: 413,
      ),
    );

    await expectLater(
      _client(http).putMusic('song_one.mp3', Uint8List(1)),
      throwsA(
        isA<AiuiServerException>()
            .having((error) => error.code, 'code', 'QUOTA_EXCEEDED')
            .having((error) => error.statusCode, 'status', 413),
      ),
    );
  });

  test('deleteMusic sends DELETE and keeps MUSIC_NOT_FOUND', () async {
    final deleted = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{'ok': true}),
    );

    await _client(deleted).deleteMusic('song_one.mp3');

    final request = deleted.requests.single;
    expect(request.method, 'DELETE');
    expect(request.url.path, '/api/v1/music/song_one.mp3');
    expect(request.headers['Authorization'], 'Bearer $_token');

    final missing = FakeHttpClient(
      (_) => errorResponse('MUSIC_NOT_FOUND', 'not found', status: 404),
    );
    await expectLater(
      _client(missing).deleteMusic('song_one.mp3'),
      throwsA(
        isA<AiuiServerException>()
            .having((error) => error.code, 'code', 'MUSIC_NOT_FOUND')
            .having((error) => error.statusCode, 'status', 404),
      ),
    );
  });
}
