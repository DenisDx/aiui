// The four `server_config` sync outcomes and the conflict resolutions.

import 'dart:convert';

import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/server/server_models.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

/// An in-memory [ServerConfigStore].
final class _FakeStore implements ServerConfigStore {
  _FakeStore(this.state);

  ServerConfigLocalState state;
  bool failWrites = false;
  int writeCount = 0;

  @override
  ServerConfigLocalState read() => state;

  @override
  Future<bool> write(ServerConfigLocalState value) async {
    if (failWrites) return false;
    state = value;
    writeCount++;
    return true;
  }
}

/// A fake `/api/v1/config` endpoint with revision CAS.
final class _Remote {
  _Remote({
    this.config = const <String, Object?>{},
    this.revision = 'rev-1',
    this.nextRevision = 'rev-2',
    this.updatedAt = 900001,
    this.normalizedConfig,
  });

  Map<String, Object?> config;
  String revision;
  String nextRevision;

  /// Server-authoritative `updated_at` (deliberately different from the
  /// injected client clock, `777000`, so a test proves which source wins).
  int updatedAt;

  /// Config returned by the GET after a successful PUT when set, so a test can
  /// prove the save path adopts the server's normalized/masked response rather
  /// than the uploaded body.
  Map<String, Object?>? normalizedConfig;
  final List<Map<String, Object?>> puts = <Map<String, Object?>>[];
  int deletes = 0;

  late final FakeHttpClient http = FakeHttpClient(_handle);

  HttpTransportResponse _handle(HttpTransportRequest request) {
    if (request.method == 'GET') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'config': config,
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
    if (request.method == 'PUT') {
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      puts.add(<String, Object?>{...body});
      if (body['expected_revision'] != revision) {
        return errorResponse(
          'REVISION_CONFLICT',
          'The user config changed; re-read before saving',
          status: 409,
        );
      }
      config = normalizedConfig ?? (body['config'] as Map).cast<String, Object?>();
      revision = nextRevision;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
    if (request.method == 'DELETE') {
      deletes++;
      config = const <String, Object?>{};
      revision = nextRevision;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
    return errorResponse('NOT_FOUND', 'no route', status: 404);
  }
}

ServerConfigSync _sync(
  _FakeStore store,
  _Remote remote, {
  bool hasOrigin = true,
  String? token = _token,
}) => ServerConfigSync(
  store: store,
  resolveOrigin: () => hasOrigin ? Uri.parse('https://server.test') : null,
  resolveApiToken: () => token,
  httpClient: remote.http,
  clock: () => DateTime.fromMillisecondsSinceEpoch(777000),
);

void main() {
  group('ServerConfigSync', () {
    test('adopts the server config when the local branch is clean', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(
          content: <String, Object?>{
            'nodes': <String, Object?>{'old': <String, Object?>{}},
          },
          revision: 'old-rev',
          savedAt: 1,
        ),
      );
      final remote = _Remote(
        config: <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
          'codices': <String, Object?>{'default_id': 'server'},
        },
        revision: 'srv-1',
        updatedAt: 900123,
      );

      final result = await _sync(store, remote).sync();

      expect(result, isA<ServerConfigSyncAdopted>());
      expect(remote.puts, isEmpty);
      expect(store.state.content, remote.config);
      expect(store.state.revision, 'srv-1');
      expect(store.state.savedAt, remote.updatedAt);
      expect(store.state.savedAt, isNot(777000));
      expect(store.state.dirty, isFalse);
    });

    test(
      'fast-forwards a dirty local branch when the revision is unchanged',
      () async {
        final localContent = <String, Object?>{
          'nodes': <String, Object?>{'local': <String, Object?>{}},
        };
        final store = _FakeStore(
          ServerConfigLocalState(
            content: localContent,
            revision: 'rev-1',
            savedAt: 1,
            dirty: true,
          ),
        );
        final remote = _Remote(revision: 'rev-1', nextRevision: 'rev-2');

        final result = await _sync(store, remote).sync();

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts, hasLength(1));
        expect(remote.puts.single['config'], localContent);
        expect(remote.puts.single['expected_revision'], 'rev-1');
        expect(store.state.revision, 'rev-2');
        expect(store.state.savedAt, remote.updatedAt);
        expect(store.state.savedAt, isNot(777000));
        expect(store.state.dirty, isFalse);
      },
    );

    test('a 409 returns a conflict and preserves the local branch', () async {
      final localContent = <String, Object?>{
        'nodes': <String, Object?>{'local': <String, Object?>{}},
      };
      final store = _FakeStore(
        ServerConfigLocalState(
          content: localContent,
          revision: 'rev-1',
          savedAt: 1,
          dirty: true,
        ),
      );
      final remote = _Remote(
        config: <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
        },
        revision: 'rev-2',
      );

      final sync = _sync(store, remote);
      final result = await sync.sync();

      expect(result, isA<ServerConfigSyncConflict>());
      final conflict = result as ServerConfigSyncConflict;
      expect(sync.pendingConflict, same(conflict));
      expect(conflict.local.content, localContent);
      expect(conflict.local.revision, 'rev-1');
      expect(conflict.server.revision, 'rev-2');
      expect(conflict.server.config, remote.config);
      expect(store.state.content, localContent);
      expect(store.state.revision, 'rev-1');
      expect(store.state.dirty, isTrue);
      expect(remote.puts.single['expected_revision'], 'rev-1');

      // Resolving the conflict clears the notification.
      final resolved = await sync.useServer(conflict);
      expect(resolved, isA<ServerConfigSyncAdopted>());
      expect(sync.pendingConflict, isNull);
    });

    test('useServer adopts the server side and discards local edits', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(
          content: <String, Object?>{
            'nodes': <String, Object?>{'local': <String, Object?>{}},
          },
          revision: 'rev-1',
          dirty: true,
        ),
      );
      final conflict = ServerConfigSyncConflict(
        server: const ServerConfigDocument(
          config: <String, Object?>{
            'nodes': <String, Object?>{'server': <String, Object?>{}},
          },
          revision: 'rev-2',
          updatedAt: 900002,
        ),
        local: store.state,
      );

      final result = await _sync(store, _Remote()).useServer(conflict);

      expect(result, isA<ServerConfigSyncAdopted>());
      expect(store.state.content, conflict.server.config);
      expect(store.state.revision, 'rev-2');
      expect(store.state.savedAt, 900002);
      expect(store.state.dirty, isFalse);
    });

    test(
      'useDevice re-uploads with the server revision as the new base',
      () async {
        final localContent = <String, Object?>{
          'nodes': <String, Object?>{'local': <String, Object?>{}},
        };
        final store = _FakeStore(
          ServerConfigLocalState(
            content: localContent,
            revision: 'rev-1',
            dirty: true,
          ),
        );
        final remote = _Remote(revision: 'rev-2', nextRevision: 'rev-3');
        final conflict = ServerConfigSyncConflict(
          server: const ServerConfigDocument(
            config: <String, Object?>{
              'nodes': <String, Object?>{'server': <String, Object?>{}},
            },
            revision: 'rev-2',
          ),
          local: store.state,
        );

        final result = await _sync(store, remote).useDevice(conflict);

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts.single['expected_revision'], 'rev-2');
        expect(remote.puts.single['config'], localContent);
        expect(store.state.content, localContent);
        expect(store.state.revision, 'rev-3');
        expect(store.state.savedAt, remote.updatedAt);
        expect(store.state.dirty, isFalse);
      },
    );

    test('skips without an origin or token', () async {
      final store = _FakeStore(const ServerConfigLocalState());
      final remote = _Remote();

      expect(
        await _sync(store, remote, hasOrigin: false).sync(),
        isA<ServerConfigSyncSkipped>(),
      );
      expect(
        await _sync(store, remote, token: null).sync(),
        isA<ServerConfigSyncSkipped>(),
      );
      expect(remote.http.requests, isEmpty);
    });

    test(
      'a dirty branch without a revision claims an empty server layer',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: <String, Object?>{
              'nodes': <String, Object?>{'local': <String, Object?>{}},
            },
            dirty: true,
          ),
        );
        final remote = _Remote(
          config: const <String, Object?>{},
          revision: 'rev-1',
        );

        final result = await _sync(store, remote).upload();

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts.single['expected_revision'], 'rev-1');
        expect(store.state.revision, 'rev-2');
      },
    );

    test(
      'a dirty branch without a revision conflicts with server content',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: <String, Object?>{
              'nodes': <String, Object?>{'local': <String, Object?>{}},
            },
            dirty: true,
          ),
        );
        final remote = _Remote(
          config: <String, Object?>{
            'nodes': <String, Object?>{'server': <String, Object?>{}},
          },
          revision: 'rev-1',
        );

        final result = await _sync(store, remote).sync();

        expect(result, isA<ServerConfigSyncConflict>());
        expect(remote.puts, isEmpty);
      },
    );

    test(
      'save marks the branch dirty and uploads through the same helper',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: <String, Object?>{
              'nodes': <String, Object?>{'old': <String, Object?>{}},
            },
            revision: 'rev-1',
          ),
        );
        final remote = _Remote(revision: 'rev-1', nextRevision: 'rev-2');
        final edited = <String, Object?>{
          'nodes': <String, Object?>{'edited': <String, Object?>{}},
        };

        final result = await _sync(store, remote).save(edited);

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts.single['config'], edited);
        expect(remote.puts.single['expected_revision'], 'rev-1');
        expect(store.state.content, edited);
        expect(store.state.revision, 'rev-2');
        expect(store.state.savedAt, remote.updatedAt);
        expect(store.state.savedAt, isNot(777000));
        expect(store.state.dirty, isFalse);
      },
    );

    test(
      'a refused local write reports the local failure without a request',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(revision: 'rev-1'),
        )..failWrites = true;
        final remote = _Remote();

        final result = await _sync(
          store,
          remote,
        ).save(const <String, Object?>{'nodes': <String, Object?>{}});

        expect(result, isA<ServerConfigSyncFailed>());
        expect((result as ServerConfigSyncFailed).localWriteFailed, isTrue);
        expect(remote.http.requests, isEmpty);
      },
    );

    test(
      'saveAndRefresh uploads, re-reads and adopts the server response',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(revision: 'rev-1', savedAt: 1),
        );
        final normalized = <String, Object?>{
          'mcp': <String, Object?>{
            'servers': <Object?>[
              <String, Object?>{
                'name': 'search',
                'address': 'https://search.example.com:8443/mcp',
                'key': '...',
                'enabled': true,
                'functions': <String>[],
              },
            ],
          },
        };
        final remote = _Remote(
          revision: 'rev-1',
          nextRevision: 'rev-2',
          normalizedConfig: normalized,
        );
        final content = <String, Object?>{
          'mcp': <String, Object?>{
            'servers': <Object?>[
              <String, Object?>{
                'name': 'search',
                'address': 'https://search.example.com:8443/mcp',
                'key': 'literal-secret',
              },
            ],
          },
        };

        final result = await _sync(store, remote).saveAndRefresh(content);

        expect(result, isA<ServerConfigSyncAdopted>());
        expect((result as ServerConfigSyncAdopted).config, normalized);
        expect(result.revision, 'rev-2');
        expect(remote.puts.single['config'], content);
        expect(remote.puts.single['expected_revision'], 'rev-1');
        expect(store.state.content, normalized);
        expect(store.state.revision, 'rev-2');
        expect(store.state.savedAt, remote.updatedAt);
        expect(store.state.dirty, isFalse);
      },
    );

    test('saveAndRefresh returns a conflict on 409', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(revision: 'rev-1', savedAt: 1),
      );
      final remote = _Remote(
        config: <String, Object?>{
          'mcp': <String, Object?>{'servers': <Object?>[]},
        },
        revision: 'rev-2',
      );
      final edited = <String, Object?>{
        'mcp': <String, Object?>{
          'servers': <Object?>[
            <String, Object?>{
              'name': 'x',
              'address': 'https://x.example/mcp',
            },
          ],
        },
      };

      final result = await _sync(store, remote).saveAndRefresh(edited);

      expect(result, isA<ServerConfigSyncConflict>());
      final conflict = result as ServerConfigSyncConflict;
      expect(conflict.server.revision, 'rev-2');
      expect(conflict.local.revision, 'rev-1');
      expect(conflict.local.content, edited);
      expect(conflict.local.dirty, isTrue);
      expect(remote.puts.single['expected_revision'], 'rev-1');
      expect(store.state.revision, 'rev-1');
    });

    test('saveAndRefresh skips without an origin', () async {
      final store = _FakeStore(const ServerConfigLocalState());
      final remote = _Remote();

      final result = await _sync(
        store,
        remote,
        hasOrigin: false,
      ).saveAndRefresh(const <String, Object?>{'mcp': <String, Object?>{}});

      expect(result, isA<ServerConfigSyncSkipped>());
      expect(remote.http.requests, isEmpty);
    });

    test('reset deletes the user layer and adopts the default', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(
          content: <String, Object?>{
            'mcp': <String, Object?>{'servers': <Object?>[]},
          },
          revision: 'rev-1',
          savedAt: 1,
        ),
      );
      final remote = _Remote(revision: 'rev-1', nextRevision: 'rev-9');

      final result = await _sync(store, remote).reset();

      expect(result, isA<ServerConfigSyncAdopted>());
      expect((result as ServerConfigSyncAdopted).config, isEmpty);
      expect(result.revision, 'rev-9');
      expect(remote.deletes, 1);
      expect(remote.puts, isEmpty);
      expect(store.state.content, isEmpty);
      expect(store.state.revision, 'rev-9');
      expect(store.state.savedAt, remote.updatedAt);
      expect(store.state.dirty, isFalse);
    });

    test('reset skips without an origin', () async {
      final store = _FakeStore(const ServerConfigLocalState());
      final remote = _Remote();

      expect(
        await _sync(store, remote, hasOrigin: false).reset(),
        isA<ServerConfigSyncSkipped>(),
      );
      expect(remote.http.requests, isEmpty);
    });
  });
}
