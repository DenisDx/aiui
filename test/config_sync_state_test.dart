// Whole-config sync decision table (P2) over a fake HTTP client + fake config.

import 'dart:convert';

import 'package:aiui/settings/config_sync_state.dart';
import 'package:aiui/settings/config_sync_store.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

/// An in-memory `/api/v1/files/app_settings` endpoint with revision CAS.
final class _Remote {
  _Remote({String? text, this.updatedAt = 1000}) {
    if (text != null) setText(text);
  }

  String? _source;
  String? revision;
  int updatedAt;
  int? nextUpdatedAt;
  final List<Map<String, Object?>> puts = <Map<String, Object?>>[];
  late final FakeHttpClient http = FakeHttpClient(_handle);

  String? get text =>
      _source == null ? null : utf8.decode(base64Decode(_source!));

  String? get source => _source;

  void setText(String text, {int? updatedAt}) {
    _source = base64Encode(utf8.encode(text));
    revision = configSyncHash(text);
    if (updatedAt != null) this.updatedAt = updatedAt;
  }

  HttpTransportResponse _handle(HttpTransportRequest request) {
    final path = request.url.path;
    if (path == '/api/v1/files' && request.method == 'GET') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'files': <Object?>[
          if (_source != null)
            <String, Object?>{
              'key': 'app_settings',
              'revision': revision,
              'size': base64Decode(_source!).length,
              'updated_at': updatedAt,
            },
        ],
      });
    }
    if (path == '/api/v1/files/app_settings') {
      if (request.method == 'GET') {
        if (_source == null) {
          return errorResponse('FILE_EMPTY', 'no file', status: 404);
        }
        return jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'file',
          'key': 'app_settings',
          'source': _source,
          'revision': revision,
          'updated_at': updatedAt,
        });
      }
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body!) as Map<String, Object?>;
        puts.add(<String, Object?>{...body});
        final expected = body['expected_revision'] as String?;
        if (_source == null && expected != null) {
          return errorResponse('REVISION_CONFLICT', 'exists', status: 409);
        }
        if (_source != null && expected != revision) {
          return errorResponse('REVISION_CONFLICT', 'stale', status: 409);
        }
        _source = body['source']! as String;
        final plain = utf8.decode(base64Decode(_source!));
        revision = configSyncHash(plain);
        updatedAt = nextUpdatedAt ?? (updatedAt + 10);
        return jsonResponse(<String, Object?>{
          'ok': true,
          'revision': revision,
        });
      }
    }
    return errorResponse('NOT_FOUND', 'unknown path', status: 404);
  }
}

final class _FakeConfig {
  _FakeConfig(String initial) : text = initial;

  String text;
  int exports = 0;
  int loads = 0;

  Future<String?> exportText() async {
    exports++;
    return text;
  }

  Future<ConfigSyncLoadOutcome> loadText(String next) async {
    loads++;
    text = next;
    return const ConfigSyncLoadOutcome(stored: true);
  }
}

ConfigSyncState _state({
  required _FakeConfig config,
  required _Remote remote,
  required ConfigSyncStore store,
  String? token = _token,
}) => ConfigSyncState(
  exportText: config.exportText,
  loadText: config.loadText,
  store: store,
  resolveOrigin: () => Uri.parse('https://server.test'),
  resolveApiToken: () => token,
  httpClient: remote.http,
);

Future<ConfigSyncStore> _storeWith(ConfigSyncMetadata metadata) async {
  final store = ConfigSyncStore(InMemoryConfigSyncBackend());
  await store.save(metadata);
  return store;
}

void main() {
  group('ConfigSyncState decision table', () {
    test('no token does nothing', () async {
      final remote = _Remote(text: 'server');
      final config = _FakeConfig('local');
      final state = _state(
        config: config,
        remote: remote,
        store: ConfigSyncStore(InMemoryConfigSyncBackend()),
        token: null,
      );

      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.skipped);
      expect(remote.http.requests, isEmpty);
      expect(state.configStored, isFalse);
    });

    test('missing app_settings sets configStored false and does nothing', () async {
      final remote = _Remote();
      final config = _FakeConfig('local');
      final state = _state(
        config: config,
        remote: remote,
        store: ConfigSyncStore(InMemoryConfigSyncBackend()),
      );

      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.noFile);
      expect(state.configStored, isFalse);
      expect(remote.puts, isEmpty);
    });

    test('server unchanged and local clean is a no-op', () async {
      final remote = _Remote(text: 'same');
      final config = _FakeConfig('same');
      final store = await _storeWith(
        ConfigSyncMetadata(
          savedRevision: remote.revision,
          savedUpdatedAt: remote.updatedAt,
          savedLocalHash: configSyncHash('same'),
        ),
      );
      final state = _state(config: config, remote: remote, store: store);

      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.unchanged);
      expect(remote.puts, isEmpty);
      expect(config.loads, 0);
      expect(state.pendingConflict, isNull);
      expect(state.configStored, isFalse);
    });

    test('server changed and local clean silently adopts the server config', () async {
      final remote = _Remote(text: 'server-new', updatedAt: 2222);
      final config = _FakeConfig('local-old');
      final store = await _storeWith(
        ConfigSyncMetadata(
          savedRevision: 'old-revision',
          savedUpdatedAt: 1000,
          savedLocalHash: configSyncHash('local-old'),
        ),
      );
      final state = _state(config: config, remote: remote, store: store);

      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.adopted);
      expect(config.text, 'server-new');
      expect(remote.puts, isEmpty);
      expect(state.pendingConflict, isNull);
      expect(state.configStored, isTrue);
      final metadata = await store.load();
      expect(metadata.savedRevision, remote.revision);
      expect(metadata.savedUpdatedAt, 2222);
      expect(metadata.savedLocalHash, configSyncHash('server-new'));
    });

    test('local dirty + server unchanged stays local without configStored', () async {
      final remote = _Remote(text: 'base');
      final config = _FakeConfig('edited');
      final store = await _storeWith(
        ConfigSyncMetadata(
          savedRevision: remote.revision,
          savedUpdatedAt: remote.updatedAt,
          savedLocalHash: configSyncHash('base'),
        ),
      );
      final state = _state(config: config, remote: remote, store: store);

      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.deferred);
      expect(remote.puts, isEmpty);
      expect(config.text, 'edited');
      expect(state.pendingConflict, isNull);
      final metadata = await store.load();
      expect(metadata.savedLocalHash, configSyncHash('base'));
    });

    test('local dirty + server unchanged uploads when configStored', () async {
      final remote = _Remote(text: 'old');
      final config = _FakeConfig('old');
      final store = ConfigSyncStore(InMemoryConfigSyncBackend());
      final state = _state(config: config, remote: remote, store: store);
      // First explicit save sets configStored and records the base metadata.
      expect(await state.saveNow(), isTrue);
      expect(state.configStored, isTrue);
      remote.nextUpdatedAt = 5555;
      final baseRevision = remote.revision;

      config.text = 'local-edit';
      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.uploaded);
      expect(remote.puts, hasLength(2));
      expect(remote.puts.last['expected_revision'], baseRevision);
      expect(remote.text, 'local-edit');
      final metadata = await store.load();
      expect(metadata.savedRevision, remote.revision);
      expect(metadata.savedUpdatedAt, 5555);
      expect(metadata.savedLocalHash, configSyncHash('local-edit'));
    });

    test('local dirty + server changed raises one pending conflict', () async {
      final remote = _Remote(text: 'server-new');
      final config = _FakeConfig('local-edit');
      final store = await _storeWith(
        ConfigSyncMetadata(
          savedRevision: 'old-revision',
          savedUpdatedAt: 1000,
          savedLocalHash: configSyncHash('base'),
        ),
      );
      final state = _state(config: config, remote: remote, store: store);

      final result = await state.sync();

      expect(result.status, ConfigSyncStatus.conflict);
      expect(state.pendingConflict, isNotNull);
      expect(state.pendingConflict!.serverRevision, remote.revision);
      expect(remote.puts, isEmpty);
      expect(config.text, 'local-edit');
      expect(state.configStored, isFalse);
    });

    test('replaceServer uploads the local config with the server revision', () async {
      final remote = _Remote(text: 'server-new');
      final config = _FakeConfig('local-edit');
      final store = await _storeWith(
        ConfigSyncMetadata(
          savedRevision: 'old-revision',
          savedUpdatedAt: 1000,
          savedLocalHash: configSyncHash('base'),
        ),
      );
      final state = _state(config: config, remote: remote, store: store);
      await state.sync();
      final conflictRevision = remote.revision;

      final replaced = await state.replaceServer();

      expect(replaced, isTrue);
      expect(state.pendingConflict, isNull);
      expect(state.configStored, isTrue);
      expect(remote.puts.single['expected_revision'], conflictRevision);
      expect(remote.text, 'local-edit');
      final metadata = await store.load();
      expect(metadata.savedRevision, remote.revision);
      expect(metadata.savedLocalHash, configSyncHash('local-edit'));
    });

    test('takeServer and dismiss load the server copy and clear the conflict', () async {
      for (final useDismiss in <bool>[false, true]) {
        final remote = _Remote(text: 'server-new', updatedAt: 3333);
        final config = _FakeConfig('local-edit');
        final store = await _storeWith(
          ConfigSyncMetadata(
            savedRevision: 'old-revision',
            savedUpdatedAt: 1000,
            savedLocalHash: configSyncHash('base'),
          ),
        );
        final state = _state(config: config, remote: remote, store: store);
        await state.sync();
        expect(state.pendingConflict, isNotNull);

        final resolved = useDismiss
            ? await state.dismiss()
            : await state.takeServer();

        expect(resolved, isTrue);
        expect(state.pendingConflict, isNull);
        expect(config.text, 'server-new');
        expect(state.configStored, isTrue);
        final metadata = await store.load();
        expect(metadata.savedRevision, remote.revision);
        expect(metadata.savedUpdatedAt, 3333);
        expect(metadata.savedLocalHash, configSyncHash('server-new'));
      }
    });
  });

  group('ConfigSyncState explicit actions', () {
    test('saveNow creates the file and stores server metadata', () async {
      final remote = _Remote(updatedAt: 4321)..nextUpdatedAt = 4321;
      final config = _FakeConfig('fresh-local');
      final store = ConfigSyncStore(InMemoryConfigSyncBackend());
      final state = _state(config: config, remote: remote, store: store);

      final saved = await state.saveNow();

      expect(saved, isTrue);
      expect(state.configStored, isTrue);
      expect(remote.puts.single['expected_revision'], isNull);
      expect(remote.text, 'fresh-local');
      final metadata = await store.load();
      expect(metadata.savedRevision, remote.revision);
      expect(metadata.savedUpdatedAt, 4321);
      expect(metadata.savedLocalHash, configSyncHash('fresh-local'));
    });

    test('loadNow replaces the config and updates metadata', () async {
      final remote = _Remote(text: 'server-copy', updatedAt: 8765);
      final config = _FakeConfig('local-copy');
      final store = ConfigSyncStore(InMemoryConfigSyncBackend());
      final state = _state(config: config, remote: remote, store: store);

      final loaded = await state.loadNow();

      expect(loaded, isTrue);
      expect(config.text, 'server-copy');
      expect(state.configStored, isTrue);
      final metadata = await store.load();
      expect(metadata.savedRevision, remote.revision);
      expect(metadata.savedUpdatedAt, 8765);
      expect(metadata.savedLocalHash, configSyncHash('server-copy'));
    });

    test('loadNow reports a missing server file without changing config', () async {
      final remote = _Remote();
      final config = _FakeConfig('local-copy');
      final state = _state(
        config: config,
        remote: remote,
        store: ConfigSyncStore(InMemoryConfigSyncBackend()),
      );

      final loaded = await state.loadNow();

      expect(loaded, isFalse);
      expect(config.text, 'local-copy');
      expect(state.configStored, isFalse);
      expect(state.lastResult?.status, ConfigSyncStatus.noFile);
    });

    test('saveNow on a CAS conflict leaves a pending conflict', () async {
      final remote = _Remote(text: 'server-new');
      final config = _FakeConfig('local-copy');
      // Make the first GET return an old revision so the PUT fails CAS.
      final handler = remote.http.handler;
      var gets = 0;
      final racing = FakeHttpClient((request) {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/files/app_settings' &&
            gets++ == 0) {
          return jsonResponse(<String, Object?>{
            'ok': true,
            'document': 'file',
            'key': 'app_settings',
            'source': base64Encode(utf8.encode('server-new')),
            'revision': 'stale-revision',
            'updated_at': 1000,
          });
        }
        return handler(request);
      });
      final sync = ConfigSyncState(
        exportText: config.exportText,
        loadText: config.loadText,
        store: ConfigSyncStore(InMemoryConfigSyncBackend()),
        resolveOrigin: () => Uri.parse('https://server.test'),
        resolveApiToken: () => _token,
        httpClient: racing,
      );

      final saved = await sync.saveNow();

      expect(saved, isFalse);
      expect(sync.pendingConflict, isNotNull);
      expect(sync.pendingConflict!.serverRevision, remote.revision);
    });
  });
}
