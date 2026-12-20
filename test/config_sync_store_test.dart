// The external config sync metadata document store.

import 'dart:convert';

import 'package:aiui/settings/config_sync_store.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConfigSyncStore', () {
    test('absent document loads empty metadata', () async {
      final store = ConfigSyncStore(InMemoryConfigSyncBackend());

      expect(await store.load(), ConfigSyncMetadata.empty);
    });

    test('save and load round-trip the sync metadata JSON', () async {
      final backend = InMemoryConfigSyncBackend();
      final store = ConfigSyncStore(backend);
      const metadata = ConfigSyncMetadata(
        savedRevision: 'sha256:abc',
        savedUpdatedAt: 1700000000000,
        savedLocalHash: 'sha256:def',
      );

      await store.save(metadata);

      expect(await store.load(), metadata);
      final document = jsonDecode(backend.text!) as Map<String, Object?>;
      expect(document['revision'], 'sha256:abc');
      expect(document['updated_at'], 1700000000000);
      expect(document['local_hash'], 'sha256:def');
      await store.clear();
      expect(await store.load(), ConfigSyncMetadata.empty);
    });

    test('a corrupt document reports a typed failure', () async {
      final store = ConfigSyncStore(
        InMemoryConfigSyncBackend(initialText: 'not json'),
      );

      await expectLater(
        store.load(),
        throwsA(
          isA<ConfigSyncStoreException>().having(
            (error) => error.code,
            'code',
            'invalid_document',
          ),
        ),
      );
    });

    test('the aiset storage adapter uses its own document lifecycle', () async {
      final storage = AisetMemoryStorage(absent: true);
      final store = ConfigSyncStore(AisetStorageConfigSyncBackend(storage));

      expect(await store.load(), ConfigSyncMetadata.empty);
      const first = ConfigSyncMetadata(
        savedRevision: 'rev-1',
        savedUpdatedAt: 10,
        savedLocalHash: 'hash-1',
      );
      await store.save(first);
      expect(await store.load(), first);

      const second = ConfigSyncMetadata(
        savedRevision: 'rev-2',
        savedUpdatedAt: 20,
        savedLocalHash: 'hash-2',
      );
      await store.save(second);
      expect(await store.load(), second);
      await store.clear();
      expect(await store.load(), ConfigSyncMetadata.empty);
    });
  });
}
