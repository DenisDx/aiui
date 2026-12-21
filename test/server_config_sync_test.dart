// The four `server_config` sync outcomes and the conflict resolutions.

import 'dart:async';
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
  int writeCalls = 0;

  /// Optional gate awaited before applying a write, to hold an operation busy.
  Future<void>? writeGate;

  @override
  ServerConfigLocalState read() => state;

  @override
  Future<bool> write(ServerConfigLocalState value) async {
    writeCalls++;
    final gate = writeGate;
    if (gate != null) await gate;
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
    this.templates = const <Map<String, Object?>>[],
    this.appliedConfig,
    this.applyRevision = 'rev-applied',
    this.applyErrorCode,
    this.getGate,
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

  /// Templates returned by `GET /api/v1/graph/templates`.
  final List<Map<String, Object?>> templates;

  /// Config reported after a template apply; the current config when absent.
  Map<String, Object?>? appliedConfig;

  /// Revision reported after a template apply.
  String applyRevision;

  /// Error code the template apply endpoint answers with, when set.
  String? applyErrorCode;

  /// Optional gate awaited before a GET, to hold a sync in flight.
  Future<void>? getGate;

  /// Template ids received by the apply endpoint, in call order.
  final List<String> appliedIds = <String>[];

  late final FakeHttpClient http = FakeHttpClient(_handle);

  Future<HttpTransportResponse> _handle(HttpTransportRequest request) async {
    final path = request.url.path;
    if (request.method == 'GET') {
      final gate = getGate;
      if (gate != null) await gate;
    }
    if (request.method == 'GET' && path == '/api/v1/graph/templates') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'templates': templates,
      });
    }
    if (request.method == 'POST' &&
        path.startsWith('/api/v1/graph/templates/')) {
      final code = applyErrorCode;
      if (code != null) {
        return errorResponse(code, 'no such template', status: 404);
      }
      final segments = request.url.pathSegments;
      appliedIds.add(segments[segments.length - 2]);
      config = appliedConfig ?? config;
      revision = applyRevision;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'config': config,
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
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
  Map<String, Object?> Function()? resolveIdentityFields,
}) => ServerConfigSync(
  store: store,
  resolveOrigin: () => hasOrigin ? Uri.parse('https://server.test') : null,
  resolveApiToken: () => token,
  resolveIdentityFields: resolveIdentityFields,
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
      'pushes the identity overlay on a clean branch when the identity differs',
      () async {
        final localContent = <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
        };
        final store = _FakeStore(
          ServerConfigLocalState(
            content: localContent,
            revision: 'rev-1',
            savedAt: 1,
            dirty: false,
          ),
        );
        final remote = _Remote(
          config: <String, Object?>{
            'nodes': <String, Object?>{'server': <String, Object?>{}},
          },
          revision: 'rev-1',
          nextRevision: 'rev-2',
        );

        final result = await _sync(
          store,
          remote,
          resolveIdentityFields: () => const <String, Object?>{
            'timezone': 'UTC',
            'location': 'Moscow',
          },
        ).sync();

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts.single['config'], <String, Object?>{
          ...localContent,
          'timezone': 'UTC',
          'location': 'Moscow',
        });
        expect(store.state.content, localContent);
        expect(store.state.content.containsKey('timezone'), isFalse);
        expect(store.state.content.containsKey('location'), isFalse);
      },
    );

    test(
      'adopts a clean branch when the identity already matches the server',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: <String, Object?>{
              'nodes': <String, Object?>{'server': <String, Object?>{}},
            },
            revision: 'rev-1',
            savedAt: 1,
          ),
        );
        final remote = _Remote(
          config: <String, Object?>{
            'nodes': <String, Object?>{'server': <String, Object?>{}},
            'timezone': 'UTC',
            'location': 'Moscow',
          },
          revision: 'srv-1',
          updatedAt: 900123,
        );

        final result = await _sync(
          store,
          remote,
          resolveIdentityFields: () => const <String, Object?>{
            'timezone': 'UTC',
            'location': 'Moscow',
          },
        ).sync();

        expect(result, isA<ServerConfigSyncAdopted>());
        expect(remote.puts, isEmpty);
        expect(store.state.content, <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
        });
      },
    );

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
      'save trims and omits empty server node voices',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(revision: 'rev-1'),
        );
        final remote = _Remote(revision: 'rev-1', nextRevision: 'rev-2');
        final edited = <String, Object?>{
          'nodes': <String, Object?>{
            'qwen_live_sound_llm': <String, Object?>{
              'model': 'qwen3.8-omni-flash-realtime',
              'voice': '  Chelsie  ',
            },
            'other_node': <String, Object?>{'voice': '   ', 'kept': true},
          },
        };
        final expected = <String, Object?>{
          'nodes': <String, Object?>{
            'qwen_live_sound_llm': <String, Object?>{
              'model': 'qwen3.8-omni-flash-realtime',
              'voice': 'Chelsie',
            },
            'other_node': <String, Object?>{'kept': true},
          },
        };

        final result = await _sync(store, remote).save(edited);

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts.single['config'], expected);
        expect(store.state.content, expected);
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
      'save while sync is in flight skips without writing and keeps the '
      'branch clean',
      () async {
        const original = <String, Object?>{
          'selection': <String, Object?>{'voice': 'Tina'},
        };
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: original,
            revision: 'rev-1',
            savedAt: 1,
          ),
        );
        final remote = _Remote(
          config: original,
          revision: 'rev-1',
          nextRevision: 'rev-2',
        );
        final writes = Completer<void>();
        store.writeGate = writes.future;
        final sync = _sync(store, remote);
        final pendingSync = sync.sync();
        while (store.writeCalls == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(sync.busy, isTrue);

        final skipped = await sync.save(<String, Object?>{
          'selection': <String, Object?>{'voice': 'Mei'},
        });

        expect(skipped, isA<ServerConfigSyncSkipped>());
        expect(store.state.dirty, isFalse);
        expect(store.state.content, original);
        expect(store.writeCount, 0);

        writes.complete();
        final adopted = await pendingSync;
        expect(adopted, isA<ServerConfigSyncAdopted>());
        expect(store.state.dirty, isFalse);
        expect(store.state.content, original);
        expect(remote.puts, isEmpty);

        store.writeGate = null;
        final newer = <String, Object?>{
          'selection': <String, Object?>{'voice': 'Mei'},
        };
        final saved = await sync.save(newer);

        expect(saved, isA<ServerConfigSyncUploaded>());
        expect(remote.puts, hasLength(1));
        expect(remote.puts.single['config'], newer);
        expect(store.state.content, newer);
        expect(store.state.dirty, isFalse);
      },
    );

    test(
      'save while a sync GET is in flight skips without leaving a dirty edit',
      () async {
        const original = <String, Object?>{
          'selection': <String, Object?>{'voice': 'Tina'},
        };
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: original,
            revision: 'rev-1',
            savedAt: 1,
          ),
        );
        final gate = Completer<void>();
        final remote = _Remote(
          config: original,
          revision: 'rev-1',
          nextRevision: 'rev-2',
          getGate: gate.future,
        );
        final sync = _sync(store, remote);
        final pendingSync = sync.sync();
        while (remote.http.requests.isEmpty) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(sync.busy, isTrue);

        final skipped = await sync.save(<String, Object?>{
          'selection': <String, Object?>{'voice': 'Mei'},
        });

        expect(skipped, isA<ServerConfigSyncSkipped>());
        expect(store.state.dirty, isFalse);
        expect(store.state.content, original);
        expect(store.writeCount, 0);

        gate.complete();
        expect(await pendingSync, isA<ServerConfigSyncAdopted>());
        expect(store.state.dirty, isFalse);
        expect(store.state.content, original);
        expect(remote.puts, isEmpty);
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

    test('fetchGraphTemplates parses the operator list', () async {
      final remote = _Remote(
        templates: const <Map<String, Object?>>[
          <String, Object?>{
            'id': 'assistant_omni',
            'description': 'Default assistant',
          },
          <String, Object?>{'id': 'fast_voice', 'description': 'Voice first'},
        ],
      );

      final templates = await _sync(
        _FakeStore(const ServerConfigLocalState()),
        remote,
      ).fetchGraphTemplates();

      expect(templates.map((template) => template.id), <String>[
        'assistant_omni',
        'fast_voice',
      ]);
      expect(templates.first.description, 'Default assistant');
    });

    test('fetchGraphTemplates returns empty without an origin', () async {
      final remote = _Remote();

      final templates = await _sync(
        _FakeStore(const ServerConfigLocalState()),
        remote,
        hasOrigin: false,
      ).fetchGraphTemplates();

      expect(templates, isEmpty);
      expect(remote.http.requests, isEmpty);
    });

    test('applyTemplate adopts the applied config and revision', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(revision: 'rev-1', savedAt: 1),
      );
      final applied = <String, Object?>{
        'nodes': <String, Object?>{'voice': <String, Object?>{}},
        'codices': <String, Object?>{'default_id': 'voice'},
      };
      final remote = _Remote(appliedConfig: applied, applyRevision: 'rev-7');

      final result = await _sync(store, remote).applyTemplate('fast_voice');

      expect(result, isA<ServerConfigSyncAdopted>());
      expect((result as ServerConfigSyncAdopted).config, applied);
      expect(result.revision, 'rev-7');
      expect(remote.appliedIds, <String>['fast_voice']);
      final post = remote.http.requests.singleWhere(
        (request) => request.method == 'POST',
      );
      expect(jsonDecode(post.body!), isEmpty);
      expect(store.state.content, applied);
      expect(store.state.revision, 'rev-7');
      expect(store.state.savedAt, remote.updatedAt);
      expect(store.state.dirty, isFalse);
    });

    test('applyTemplate reports TEMPLATE_NOT_FOUND as a failure', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(revision: 'rev-1', savedAt: 1),
      );
      final remote = _Remote(applyErrorCode: 'TEMPLATE_NOT_FOUND');

      final result = await _sync(store, remote).applyTemplate('missing');

      expect(result, isA<ServerConfigSyncFailed>());
      final failed = result as ServerConfigSyncFailed;
      expect(failed.error?.code, 'TEMPLATE_NOT_FOUND');
      expect(store.state.revision, 'rev-1');
    });

    test('applyTemplate maps a transport failure to a failed result', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(revision: 'rev-1', savedAt: 1),
      );
      final sync = ServerConfigSync(
        store: store,
        resolveOrigin: () => Uri.parse('https://server.test'),
        resolveApiToken: () => _token,
        httpClient: FakeHttpClient(
          (_) => throw const HttpTransportException('offline'),
        ),
      );

      final result = await sync.applyTemplate('fast_voice');

      expect(result, isA<ServerConfigSyncFailed>());
      expect(
        (result as ServerConfigSyncFailed).error?.kind,
        AiuiServerErrorKind.network,
      );
      expect(store.state.revision, 'rev-1');
    });

    test('applyTemplate skips without an origin or token', () async {
      final store = _FakeStore(const ServerConfigLocalState());
      final remote = _Remote();

      expect(
        await _sync(
          store,
          remote,
          hasOrigin: false,
        ).applyTemplate('fast_voice'),
        isA<ServerConfigSyncSkipped>(),
      );
      expect(
        await _sync(store, remote, token: null).applyTemplate('fast_voice'),
        isA<ServerConfigSyncSkipped>(),
      );
      expect(remote.http.requests, isEmpty);
    });

    test(
      'identity overlay merges non-empty values into uploads and keeps the '
      'local branch clean',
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

        final result = await _sync(
          store,
          remote,
          resolveIdentityFields: () => const <String, Object?>{
            'timezone': 'UTC',
            'location': 'Moscow',
          },
        ).sync();

        expect(result, isA<ServerConfigSyncUploaded>());
        expect(remote.puts.single['config'], <String, Object?>{
          ...localContent,
          'timezone': 'UTC',
          'location': 'Moscow',
        });
        expect(store.state.content, localContent);
        expect(store.state.content.containsKey('timezone'), isFalse);
        expect(store.state.content.containsKey('location'), isFalse);
      },
    );

    test('empty identity overlay values are not uploaded', () async {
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

      final result = await _sync(
        store,
        remote,
        resolveIdentityFields: () => const <String, Object?>{
          'timezone': '',
          'location': '',
        },
      ).sync();

      expect(result, isA<ServerConfigSyncUploaded>());
      expect(remote.puts.single['config'], localContent);
      expect(store.state.content, localContent);
    });

    test('an off-list identity timezone is omitted from uploads', () async {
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

      final result = await _sync(
        store,
        remote,
        resolveIdentityFields: () => const <String, Object?>{
          'timezone': 'Mars/Olympus',
          'location': 'Moscow',
        },
      ).sync();

      expect(result, isA<ServerConfigSyncUploaded>());
      expect(remote.puts.single['config'], <String, Object?>{
        ...localContent,
        'location': 'Moscow',
      });
      expect(
        (remote.puts.single['config'] as Map).containsKey('timezone'),
        isFalse,
      );
      expect(store.state.content.containsKey('timezone'), isFalse);
    });

    test(
      'an off-list identity timezone does not trigger an identity push',
      () async {
        const serverContent = <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
        };
        final store = _FakeStore(
          const ServerConfigLocalState(
            content: serverContent,
            revision: 'rev-1',
            savedAt: 1,
          ),
        );
        final remote = _Remote(
          config: serverContent,
          revision: 'srv-1',
          updatedAt: 900123,
        );

        final result = await _sync(
          store,
          remote,
          resolveIdentityFields: () => const <String, Object?>{
            'timezone': 'Mars/Olympus',
          },
        ).sync();

        expect(result, isA<ServerConfigSyncAdopted>());
        expect(remote.puts, isEmpty);
      },
    );

    test(
      'saveAndRefresh overlays identity values and adopts a clean branch',
      () async {
        final store = _FakeStore(
          const ServerConfigLocalState(revision: 'rev-1', savedAt: 1),
        );
        final normalized = <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
          'timezone': 'UTC',
          'location': 'Moscow',
        };
        final remote = _Remote(
          revision: 'rev-1',
          nextRevision: 'rev-2',
          normalizedConfig: normalized,
        );
        final content = <String, Object?>{
          'nodes': <String, Object?>{'server': <String, Object?>{}},
        };

        final result = await _sync(
          store,
          remote,
          resolveIdentityFields: () => const <String, Object?>{
            'timezone': 'UTC',
            'location': 'Moscow',
          },
        ).saveAndRefresh(content);

        expect(result, isA<ServerConfigSyncAdopted>());
        expect(remote.puts.single['config'], <String, Object?>{
          ...content,
          'timezone': 'UTC',
          'location': 'Moscow',
        });
        expect(store.state.content, content);
        expect((result as ServerConfigSyncAdopted).config, content);
      },
    );

    test('useCodex posts the ephemeral switch and keeps the branch', () async {
      final store = _FakeStore(
        const ServerConfigLocalState(
          content: <String, Object?>{
            'selection': <String, Object?>{'codex_id': 'old'},
          },
          revision: 'rev-1',
          savedAt: 5,
          dirty: true,
        ),
      );
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'codex_id': 'assistant_2',
          'description': 'Second codex',
          'switched': true,
          'pass_context': true,
          'sessions_switched': 1,
        }),
      );
      final sync = ServerConfigSync(
        store: store,
        resolveOrigin: () => Uri.parse('https://server.test'),
        resolveApiToken: () => _token,
        httpClient: http,
      );

      final result = await sync.useCodex('assistant_2');

      expect(result, isNotNull);
      expect(result!.codexId, 'assistant_2');
      expect(result.description, 'Second codex');
      expect(result.sessionsSwitched, 1);
      expect(http.requests.single.method, 'POST');
      expect(http.requests.single.url.path, '/api/v1/graph/use_codex');
      expect(jsonDecode(http.requests.single.body!), <String, Object?>{
        'codex_id': 'assistant_2',
        'pass_context': true,
      });
      // The switch is ephemeral: the branch, dirty flag and revision stay.
      expect(store.writeCount, 0);
      expect(store.state.revision, 'rev-1');
      expect(store.state.dirty, isTrue);
    });

    test(
      'useCodex returns null without a client and throws on error',
      () async {
        final store = _FakeStore(const ServerConfigLocalState());
        expect(
          await _sync(store, _Remote(), token: null).useCodex('assistant_2'),
          isNull,
        );

        final http = FakeHttpClient(
          (_) => errorResponse('UNKNOWN_CODEX', 'No such codex', status: 404),
        );
        final sync = ServerConfigSync(
          store: store,
          resolveOrigin: () => Uri.parse('https://server.test'),
          resolveApiToken: () => _token,
          httpClient: http,
        );
        await expectLater(
          sync.useCodex('missing'),
          throwsA(
            isA<AiuiServerException>().having(
              (error) => error.code,
              'code',
              'UNKNOWN_CODEX',
            ),
          ),
        );
      },
    );
  });
}
