// The "Uploaded recordings" screen: list, path-preserving upload and delete.

import 'dart:typed_data';

import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/server/music_files_screen.dart';
import 'package:aiui/settings/settings_file_picker.dart';
import 'package:aiui/tools/http_client.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

final Uri _origin = Uri.parse('https://server.test');
const String _token = 'server-secret-token';

/// In-memory path-based music endpoint with the server's contract.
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
                'path': entry.key,
                'size': entry.value.length,
                'updated': '2026-12-19T10:00:00+00:00',
              },
          ],
        });
      }
    }
    if (segments.length >= 4 &&
        segments[0] == 'api' &&
        segments[1] == 'v1' &&
        segments[2] == 'music') {
      final path = segments.sublist(3).join('/');
      if (request.method == 'PUT') {
        final bytes = Uint8List.fromList(
          request.bodyBytes ?? Uint8List(0),
        );
        files[path] = bytes;
        return jsonResponse(<String, Object?>{
          'ok': true,
          'file': <String, Object?>{
            'path': path,
            'size': bytes.length,
            'updated': '2026-12-19T10:00:00+00:00',
          },
        });
      }
      if (request.method == 'DELETE') {
        if (files.remove(path) == null) {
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
  MultiFilePicker? filePicker,
}) => MusicFilesScreen(
  origin: _origin,
  tokenProvider: () => _token,
  httpClient: remote.http,
  tokenRefresher: null,
  filePicker: filePicker,
);

void main() {
  testWidgets('list shows folder paths with sizes', (tester) async {
    final remote = _Remote(
      files: <String, Uint8List>{
        'album/Моя песня.mp3': Uint8List(2048),
        'song_two.mp3': Uint8List(0),
      },
    );

    await _pump(tester, _screen(remote));

    expect(find.text('album/Моя песня.mp3'), findsOneWidget);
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

  testWidgets('single-file upload PUTs the basename path', (tester) async {
    final remote = _Remote();
    final payload = Uint8List.fromList(<int>[0, 1, 2, 255]);
    var picks = 0;
    await _pump(
      tester,
      _screen(
        remote,
        filePicker: ({bool directory = false}) async {
          picks++;
          return <PickedFile>[
            PickedFile(
              name: 'Моя песня.mp3',
              bytes: payload,
              mime: 'audio/mpeg',
            ),
          ];
        },
      ),
    );

    expect(find.text('Upload recordings'), findsOneWidget);
    expect(find.text('No recordings uploaded yet.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-server-music-upload')));
    await tester.pumpAndSettle();
    expect(find.text('Select files'), findsOneWidget);
    expect(find.text('Select folder'), findsOneWidget);
    await tester.tap(find.text('Select files'));
    await tester.pumpAndSettle();

    expect(picks, 1);
    const expectedPath = 'Моя песня.mp3';
    final put = remote.requests.singleWhere((r) => r.method == 'PUT');
    expect(put.url.pathSegments, <String>[
      'api',
      'v1',
      'music',
      expectedPath,
    ]);
    expect(put.url.path, contains('%20'));
    expect(put.headers['Authorization'], 'Bearer $_token');
    expect(put.headers['Content-Type'], 'application/octet-stream');
    expect(put.bodyBytes, payload);
    expect(remote.files[expectedPath], payload);
    // The post-upload refresh shows the stored entry.
    expect(find.text(expectedPath), findsOneWidget);
  });

  testWidgets('multi-file upload PUTs every basename', (tester) async {
    final remote = _Remote();
    final payloads = <Uint8List>[
      Uint8List.fromList(<int>[1, 2]),
      Uint8List.fromList(<int>[3, 4]),
      Uint8List.fromList(<int>[5, 6]),
    ];
    bool? sawDirectory;
    await _pump(
      tester,
      _screen(
        remote,
        filePicker: ({bool directory = false}) async {
          sawDirectory = directory;
          return <PickedFile>[
            PickedFile(name: 'A Song.mp3', bytes: payloads[0]),
            PickedFile(name: 'B.Track.WAV', bytes: payloads[1]),
            PickedFile(name: 'C.mp3', bytes: payloads[2]),
          ];
        },
      ),
    );

    await tester.tap(find.byKey(const Key('settings-server-music-upload')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select files'));
    await tester.pumpAndSettle();

    expect(sawDirectory, isFalse);
    final puts = remote.requests
        .where((r) => r.method == 'PUT')
        .toList(growable: false);
    expect(puts, hasLength(3));
    expect(
      puts.map((r) => r.url.pathSegments.last).toList(),
      <String>['A Song.mp3', 'B.Track.WAV', 'C.mp3'],
    );
    expect(remote.files['A Song.mp3'], payloads[0]);
    expect(remote.files['B.Track.WAV'], payloads[1]);
    expect(remote.files['C.mp3'], payloads[2]);
    expect(find.text('Uploaded 3 recordings'), findsOneWidget);
    expect(find.text('Upload recordings'), findsOneWidget);
  });

  testWidgets('folder selection preserves relative paths on upload', (
    tester,
  ) async {
    final remote = _Remote();
    final first = Uint8List.fromList(<int>[7]);
    final second = Uint8List.fromList(<int>[8]);
    bool? sawDirectory;
    await _pump(
      tester,
      _screen(
        remote,
        filePicker: ({bool directory = false}) async {
          sawDirectory = directory;
          return <PickedFile>[
            PickedFile(
              name: 'one.mp3',
              relativePath: 'Folder/one.mp3',
              bytes: first,
            ),
            PickedFile(
              name: 'two.mp3',
              relativePath: 'Folder/Sub/Моя песня.mp3',
              bytes: second,
            ),
          ];
        },
      ),
    );

    await tester.tap(find.byKey(const Key('settings-server-music-upload')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select folder'));
    await tester.pumpAndSettle();

    expect(sawDirectory, isTrue);
    final puts = remote.requests
        .where((r) => r.method == 'PUT')
        .toList(growable: false);
    expect(
      puts.map((r) => r.url.pathSegments.sublist(3).join('/')).toList(),
      <String>['Folder/one.mp3', 'Folder/Sub/Моя песня.mp3'],
    );
    expect(remote.files['Folder/one.mp3'], first);
    expect(remote.files['Folder/Sub/Моя песня.mp3'], second);
    expect(find.text('Uploaded 2 recordings'), findsOneWidget);
  });

  testWidgets('delete confirms and removes the folder path', (tester) async {
    final remote = _Remote(
      files: <String, Uint8List>{
        'album/Моя песня.mp3': Uint8List.fromList(<int>[1]),
        'song_two.mp3': Uint8List.fromList(<int>[2]),
      },
    );
    await _pump(tester, _screen(remote));

    await tester.tap(
      find.byKey(
        const Key('settings-server-music-delete-album/Моя песня.mp3'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete recording?'), findsOneWidget);
    expect(find.text('album/Моя песня.mp3'), findsWidgets);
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
      'album',
      'Моя песня.mp3',
    ]);
    expect(remote.files.containsKey('album/Моя песня.mp3'), isFalse);
    expect(find.text('album/Моя песня.mp3'), findsNothing);
    expect(find.text('song_two.mp3'), findsOneWidget);
  });
}
