// The "Uploaded recordings" screen: list, upload with name sanitization, delete.

import 'dart:typed_data';

import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/server/music_files_screen.dart';
import 'package:aiui/tools/http_client.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

final Uri _origin = Uri.parse('https://server.test');
const String _token = 'server-secret-token';
final RegExp _serverName = RegExp(r'^[a-z0-9_][a-z0-9_.-]{0,99}$');

/// In-memory music endpoint with the server's listing/upload/delete contract.
final class _Remote {
  _Remote({Map<String, Uint8List>? files})
    : files = files ?? <String, Uint8List>{};

  final Map<String, Uint8List> files;
  final List<HttpTransportRequest> requests = <HttpTransportRequest>[];

  late final FakeHttpClient http = FakeHttpClient(_handle);

  HttpTransportResponse _handle(HttpTransportRequest request) {
    requests.add(request);
    final segments = request.url.pathSegments;
    if (segments.length == 3 &&
        segments[0] == 'api' &&
        segments[1] == 'v1' &&
        segments[2] == 'music') {
      if (request.method == 'GET') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'files': <Object?>[
            for (final entry in files.entries)
              <String, Object?>{
                'name': entry.key,
                'size': entry.value.length,
                'updated': '2026-12-19T10:00:00+00:00',
                'sha256': 'deadbeef',
              },
          ],
        });
      }
    }
    if (segments.length == 4 &&
        segments[0] == 'api' &&
        segments[1] == 'v1' &&
        segments[2] == 'music') {
      final name = segments[3];
      if (request.method == 'PUT') {
        final bytes = Uint8List.fromList(
          request.bodyBytes ?? Uint8List(0),
        );
        files[name] = bytes;
        return jsonResponse(<String, Object?>{
          'ok': true,
          'file': <String, Object?>{
            'name': name,
            'size': bytes.length,
            'updated': '2026-12-19T10:00:00+00:00',
          },
        });
      }
      if (request.method == 'DELETE') {
        if (files.remove(name) == null) {
          return errorResponse(
            'MUSIC_NOT_FOUND',
            'music not found',
            status: 404,
          );
        }
        return jsonResponse(<String, Object?>{'ok': true});
      }
    }
    return errorResponse('NOT_FOUND', 'no route', status: 404);
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget child,
) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: aiuiLocalizationsDelegates,
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

MusicFilesScreen _screen(
  _Remote remote, {
  ChatFilePicker? filePicker,
}) => MusicFilesScreen(
  origin: _origin,
  tokenProvider: () => _token,
  httpClient: remote.http,
  tokenRefresher: null,
  filePicker: filePicker,
);

void main() {
  testWidgets('list shows uploaded recordings with sizes', (tester) async {
    final remote = _Remote(
      files: <String, Uint8List>{
        'song_one.mp3': Uint8List(2048),
        'song_two.mp3': Uint8List(0),
      },
    );

    await _pump(tester, _screen(remote));

    expect(find.text('song_one.mp3'), findsOneWidget);
    expect(find.text('song_two.mp3'), findsOneWidget);
    expect(find.textContaining('2.0 KB'), findsOneWidget);
    expect(find.textContaining('0.0 KB'), findsOneWidget);
    expect(
      remote.requests.where((r) => r.method == 'GET'),
      hasLength(1),
    );
    expect(remote.requests.first.url.path, '/api/v1/music');
    expect(remote.requests.first.headers['Authorization'], 'Bearer $_token');
  });

  testWidgets('upload picks a file and PUTs sanitized bytes', (tester) async {
    final remote = _Remote();
    final payload = Uint8List.fromList(<int>[0, 1, 2, 255]);
    var picks = 0;
    await _pump(
      tester,
      _screen(
        remote,
        filePicker: () async {
          picks++;
          return PickedFile(
            name: '../.My Song.MP3',
            bytes: payload,
            mime: 'audio/mpeg',
          );
        },
      ),
    );

    expect(find.text('No recordings uploaded yet.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-server-music-upload')));
    await tester.pumpAndSettle();

    expect(picks, 1);
    const expectedName = '_.my_song.mp3';
    expect(expectedName, matches(_serverName));
    final put = remote.requests.singleWhere((r) => r.method == 'PUT');
    expect(put.url.pathSegments, <String>[
      'api',
      'v1',
      'music',
      expectedName,
    ]);
    expect(put.headers['Authorization'], 'Bearer $_token');
    expect(put.headers['Content-Type'], 'application/octet-stream');
    expect(put.bodyBytes, payload);
    expect(remote.files[expectedName], payload);
    // The post-upload refresh shows the stored entry.
    expect(find.text(expectedName), findsOneWidget);
  });

  testWidgets('delete confirms and removes the recording', (tester) async {
    final remote = _Remote(
      files: <String, Uint8List>{
        'song_one.mp3': Uint8List.fromList(<int>[1]),
        'song_two.mp3': Uint8List.fromList(<int>[2]),
      },
    );
    await _pump(tester, _screen(remote));

    await tester.tap(
      find.byKey(const Key('settings-server-music-delete-song_one.mp3')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete recording?'), findsOneWidget);
    expect(
      remote.requests.where((r) => r.method == 'DELETE'),
      isEmpty,
    );

    await tester.tap(
      find.byKey(const Key('settings-server-music-delete-confirm')),
    );
    await tester.pumpAndSettle();

    final delete = remote.requests.singleWhere((r) => r.method == 'DELETE');
    expect(delete.url.pathSegments, <String>[
      'api',
      'v1',
      'music',
      'song_one.mp3',
    ]);
    expect(remote.files.containsKey('song_one.mp3'), isFalse);
    expect(find.text('song_one.mp3'), findsNothing);
    expect(find.text('song_two.mp3'), findsOneWidget);
  });
}
