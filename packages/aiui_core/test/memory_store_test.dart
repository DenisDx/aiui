import 'dart:convert';
import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';
import 'package:test/test.dart';

MemoryRecord _record(String id, {String text = 'note', int time = 1}) =>
    MemoryRecord(id: id, text: text, time: time);

/// Real filesystem wrapper that can inject a failure at one protocol step.
final class _FailingFileSystem implements SnapshotFileSystem {
  _FailingFileSystem({this.failWrite, this.failCopy, this.failRename});

  final bool Function(File file)? failWrite;
  final bool Function(File source, File destination)? failCopy;
  final bool Function(File source, File destination)? failRename;

  static const RealSnapshotFileSystem _real = RealSnapshotFileSystem();

  @override
  Future<bool> exists(File file) => _real.exists(file);

  @override
  Future<String> readAsString(File file) => _real.readAsString(file);

  @override
  Future<void> ensureParent(File file) => _real.ensureParent(file);

  @override
  Future<void> writeAndFlush(File file, String contents) {
    final fail = failWrite;
    if (fail != null && fail(file)) {
      throw const FileSystemException('injected write failure');
    }
    return _real.writeAndFlush(file, contents);
  }

  @override
  Future<void> copyAndFlush(File source, File destination) {
    final fail = failCopy;
    if (fail != null && fail(source, destination)) {
      throw const FileSystemException('injected copy failure');
    }
    return _real.copyAndFlush(source, destination);
  }

  @override
  Future<void> rename(File source, File destination) {
    final fail = failRename;
    if (fail != null && fail(source, destination)) {
      throw const FileSystemException('injected rename failure');
    }
    return _real.rename(source, destination);
  }
}

void main() {
  group('MemoryStore', () {
    test(
      'in-memory store saves and reads records in insertion order',
      () async {
        final store = InMemoryMemoryStore();
        await store.init();
        await store.save(_record('a', text: 'first', time: 10));
        await store.save(_record('b', text: 'second', time: 20));

        expect((await store.find('a'))?.text, 'first');
        expect((await store.records()).map((record) => record.id), <String>[
          'a',
          'b',
        ]);
        await store.flush();
      },
    );

    test('file store persists records across a reopen', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_memory_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      final first = FileMemoryStore(directory);
      await first.init();
      await first.save(_record('a', text: 'persisted', time: 123));
      await first.flush();

      final reopened = FileMemoryStore(directory);
      await reopened.init();
      final records = await reopened.records();
      expect(records, hasLength(1));
      expect(records.single.id, 'a');
      expect(records.single.text, 'persisted');
      expect(records.single.time, 123);
    });

    test('in-memory clear removes every record', () async {
      final store = InMemoryMemoryStore();
      await store.init();
      await store.save(_record('a', text: 'first', time: 10));
      await store.save(_record('b', text: 'second', time: 20));

      await store.clear();

      expect(await store.records(), isEmpty);
      expect(await store.find('a'), isNull);
      await store.flush();
    });

    test('clear round-trip: a durable store and its backup start empty', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_memory_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      final store = FileMemoryStore(directory);
      await store.init();
      await store.save(_record('a', text: 'first'));
      await store.save(_record('b', text: 'second'));
      await store.flush();

      await store.clear();
      expect(await store.records(), isEmpty);
      expect(await store.find('a'), isNull);

      final reopened = FileMemoryStore(directory);
      await reopened.init();
      expect(await reopened.records(), isEmpty);

      // Neither the primary nor the last-known-good backup keeps the notes, so
      // a later corruption fallback cannot resurrect them.
      for (final file in <File>[store.file, store.backupFile]) {
        final document = jsonDecode(await file.readAsString()) as Map;
        expect(document['schema'], 'aiui.memory');
        expect(document['records'], isEmpty);
      }
    });

    test('a corrupt primary falls back to the backup and repairs it', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_memory_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      final store = FileMemoryStore(directory);
      await store.init();
      await store.save(_record('a', text: 'first'));
      await store.save(_record('b', text: 'second'));
      await store.flush();

      await store.file.writeAsString('{not json');
      final reopened = FileMemoryStore(directory);
      await reopened.init();
      // The backup is the previous snapshot: only the first save is present.
      expect((await reopened.records()).map((record) => record.id), <String>[
        'a',
      ]);
      // The primary was restored from the verified backup before any write.
      final restored = Map<String, Object?>.from(
        jsonDecode(await reopened.file.readAsString()) as Map,
      );
      expect(restored['schema'], 'aiui.memory');
    });

    test('the next write after recovery does not copy the corrupt primary over '
        'the good backup', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_memory_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      final store = FileMemoryStore(directory);
      await store.init();
      await store.save(_record('a', text: 'first'));
      await store.save(_record('b', text: 'second'));
      await store.flush();
      await store.file.writeAsString('{not json');

      final recovered = FileMemoryStore(directory);
      await recovered.init();
      await recovered.save(_record('c', text: 'third'));
      await recovered.flush();

      final backup = Map<String, Object?>.from(
        jsonDecode(await recovered.backupFile.readAsString()) as Map,
      );
      final records = (backup['records'] as List).cast<Map<dynamic, dynamic>>();
      expect(records.map((entry) => entry['id']), <String>['a']);
    });

    test(
      'a primary rename failure leaves the previous snapshot readable',
      () async {
        final directory = await Directory.systemTemp.createTemp('aiui_memory_');
        addTearDown(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
        final file = File('${directory.path}/memory.json');
        final first = DurableMemoryStore(FileSnapshotBackend(file));
        await first.init();
        await first.save(_record('a', text: 'first'));
        await first.save(_record('b', text: 'second'));
        await first.flush();

        final failing = DurableMemoryStore(
          FileSnapshotBackend(
            file,
            fileSystem: _FailingFileSystem(
              failRename: (source, destination) =>
                  destination.path.endsWith('memory.json'),
            ),
          ),
        );
        await failing.init();
        await expectLater(
          failing.save(_record('c', text: 'third')),
          throwsA(isA<FileSystemException>()),
        );

        final reopened = FileMemoryStore(directory);
        await reopened.init();
        expect((await reopened.records()).map((record) => record.id), <String>[
          'a',
          'b',
        ]);
      },
    );

    test(
      'a temp write failure leaves the previous snapshot readable',
      () async {
        final directory = await Directory.systemTemp.createTemp('aiui_memory_');
        addTearDown(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
        final file = File('${directory.path}/memory.json');
        final first = DurableMemoryStore(FileSnapshotBackend(file));
        await first.init();
        await first.save(_record('a', text: 'first'));
        await first.save(_record('b', text: 'second'));
        await first.flush();

        final failing = DurableMemoryStore(
          FileSnapshotBackend(
            file,
            fileSystem: _FailingFileSystem(
              failWrite: (file) => file.path.endsWith('.tmp'),
            ),
          ),
        );
        await failing.init();
        await expectLater(
          failing.save(_record('c', text: 'third')),
          throwsA(isA<FileSystemException>()),
        );

        final reopened = FileMemoryStore(directory);
        await reopened.init();
        expect((await reopened.records()).map((record) => record.id), <String>[
          'a',
          'b',
        ]);
      },
    );

    test(
      'a backup copy failure leaves the previous snapshot readable',
      () async {
        final directory = await Directory.systemTemp.createTemp('aiui_memory_');
        addTearDown(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        });
        final file = File('${directory.path}/memory.json');
        final first = DurableMemoryStore(FileSnapshotBackend(file));
        await first.init();
        await first.save(_record('a', text: 'first'));
        await first.save(_record('b', text: 'second'));
        await first.flush();

        final failing = DurableMemoryStore(
          FileSnapshotBackend(
            file,
            fileSystem: _FailingFileSystem(
              failCopy: (source, destination) =>
                  destination.path.endsWith('.bak.tmp'),
            ),
          ),
        );
        await failing.init();
        await expectLater(
          failing.save(_record('c', text: 'third')),
          throwsA(isA<FileSystemException>()),
        );

        final reopened = FileMemoryStore(directory);
        await reopened.init();
        expect((await reopened.records()).map((record) => record.id), <String>[
          'a',
          'b',
        ]);
      },
    );

    test('corrupt primary and backup fail explicitly', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_memory_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      final store = FileMemoryStore(directory);
      await store.init();
      await store.save(_record('a'));
      await store.file.writeAsString('{not json');
      await store.backupFile.writeAsString('{also not json');

      await expectLater(
        FileMemoryStore(directory).init(),
        throwsA(isA<MemoryStoreFormatException>()),
      );
    });
  });

  group('MemoryJson5Codec', () {
    test('export and import round-trip', () {
      final records = <MemoryRecord>[
        _record('a', text: 'first', time: 10),
        _record('b', text: 'second', time: 20),
      ];
      final exported = MemoryJson5Codec.export(records);

      expect(exported, contains('aiui.memory'));
      final imported = MemoryJson5Codec.import(exported);
      expect(
        imported.map((record) => record.toJson()).toList(),
        records.map((record) => record.toJson()).toList(),
      );
    });

    test('imports a JSON5 document with comments and unquoted keys', () {
      final imported = MemoryJson5Codec.import('''
{
  // exported user data
  schema: 'aiui.memory',
  version: 1,
  records: [
    { id: 'a', text: 'hello', time: 5 },
  ],
}
''');
      expect(imported.single.text, 'hello');
    });

    test('malformed documents are rejected explicitly', () {
      expect(
        () => MemoryJson5Codec.import('{not json5'),
        throwsA(isA<MemoryStoreFormatException>()),
      );
      expect(
        () => MemoryJson5Codec.import('[]'),
        throwsA(isA<MemoryStoreFormatException>()),
      );
      expect(
        () => MemoryJson5Codec.import(
          '{"schema":"other","version":1,"records":[]}',
        ),
        throwsA(isA<MemoryStoreFormatException>()),
      );
      expect(
        () => MemoryJson5Codec.import(
          '{"schema":"aiui.memory","version":2,"records":[]}',
        ),
        throwsA(isA<MemoryStoreFormatException>()),
      );
      expect(
        () => MemoryJson5Codec.import(
          '{"schema":"aiui.memory","version":1,"records":[{"id":"a"}]}',
        ),
        throwsA(isA<MemoryStoreFormatException>()),
      );
      expect(
        () => MemoryJson5Codec.import(
          '{"schema":"aiui.memory","version":1,"records":['
          '{"id":"a","text":"x","time":1},'
          '{"id":"a","text":"y","time":2}]}',
        ),
        throwsA(isA<MemoryStoreFormatException>()),
      );
    });
  });
}
