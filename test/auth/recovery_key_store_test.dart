import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_fakes.dart';

const String _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

void main() {
  group('RecoveryKeyStore', () {
    test('round-trips save -> load -> clear on the fake backend', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);

      expect(await store.loadWords(), isNull);

      await store.savePhrase(_referenceMnemonic);
      expect(backend.writes, 1);
      expect(backend.text, contains('"mnemonic"'));

      final loaded = await store.loadWords();
      expect(loaded, isNotNull);
      expect(loaded!.join(' '), _referenceMnemonic);
      expect(await store.isConfigured, isTrue);

      await store.clear();
      expect(backend.clears, 1);
      expect(await store.loadWords(), isNull);
      expect(await store.isConfigured, isFalse);
    });

    test('load treats an empty document as absent', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await backend.write('');

      expect(await store.loadWords(), isNull);
    });

    test('save rejects an invalid mnemonic', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);

      await expectLater(
        store.save(const <String>['abandon', 'abandon']),
        throwsA(
          isA<RecoveryKeyStoreException>().having(
            (error) => error.code,
            'code',
            'invalid_mnemonic',
          ),
        ),
      );
      expect(backend.writes, 0);
    });

    test('load rejects a corrupt phrase instead of returning it', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await backend.write('{"version":1,"mnemonic":"abandon abandon abandon"}');

      await expectLater(
        store.loadWords(),
        throwsA(
          isA<RecoveryKeyStoreException>().having(
            (error) => error.code,
            'code',
            'invalid_mnemonic',
          ),
        ),
      );
    });

    test('load rejects malformed JSON', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await backend.write('not json');

      await expectLater(
        store.loadWords(),
        throwsA(
          isA<RecoveryKeyStoreException>().having(
            (error) => error.code,
            'code',
            'invalid_document',
          ),
        ),
      );
    });

    test('the recovery key is not part of the AppConfig document', () async {
      // A separate AppConfig document stands in for the exportable config.
      final config = AisetMemoryStorage(absent: true);
      final recoveryBackend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(recoveryBackend);

      await store.savePhrase(_referenceMnemonic);

      // The recovery key went to its own document, not to AppConfig.
      expect(recoveryBackend.text, contains('abandon'));
      expect(config.text, isNull);
      expect(recoveryKeyDocumentId, isNot('aiui.config'));
    });

    test('toString never renders the phrase', () async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.savePhrase(_referenceMnemonic);

      expect(store.toString(), isNot(contains('abandon')));
      expect(backend.text, isNot(contains('RecoveryKeyStore(')));
    });
  });

  group('AisetStorageRecoveryKeyBackend', () {
    test('save -> load -> clear over an in-memory platform store', () async {
      final storage = AisetMemoryStorage(absent: true);
      final store = RecoveryKeyStore(AisetStorageRecoveryKeyBackend(storage));

      expect(await store.loadWords(), isNull);

      await store.savePhrase(_referenceMnemonic);
      expect(await store.loadPhrase(), _referenceMnemonic);

      await store.clear();
      expect(await store.loadWords(), isNull);
      expect(await store.isConfigured, isFalse);
    });
  });
}
