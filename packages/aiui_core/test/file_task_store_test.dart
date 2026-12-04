import 'dart:convert';
import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';
import 'package:test/test.dart';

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

TaskRecord _record(
  String id, {
  TaskState state = TaskState.complete,
  String? parent,
  String sid = 's1',
  Object? result,
  bool notificationPending = false,
  int epoch = 4,
  int createdAt = 10,
}) => TaskRecord(
  taskId: id,
  tool: 'job',
  state: state,
  epoch: epoch,
  createdAt: createdAt,
  updatedAt: createdAt,
  parent: parent,
  sid: sid,
  result: result,
  notificationPending: notificationPending,
);

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('aiui_tasks_');
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test(
    'records, results and pending notifications survive reopening',
    () async {
      final store = FileTaskStore(directory);
      await store.init();
      await store.save(
        _record(
          't1',
          result: <String, Object?>{'value': 1},
          notificationPending: true,
        ),
      );
      await store.save(_record('t2', state: TaskState.error));
      await store.flush();

      final reopened = FileTaskStore(directory);
      await reopened.init();

      final record = (await reopened.find('t1'))!;
      expect(record.state, TaskState.complete);
      expect(record.epoch, 4);
      expect(record.result, <String, Object?>{'value': 1});
      expect((await reopened.records()).map((item) => item.taskId), <String>[
        't1',
        't2',
      ]);
      final pending = await reopened.pendingNotifications(sid: 's1');
      expect(pending.map((item) => item.taskId), <String>['t1']);

      expect(await reopened.markNotificationDelivered('t1'), isTrue);
      await reopened.flush();
      final third = FileTaskStore(directory);
      await third.init();
      expect(await third.pendingNotifications(), isEmpty);
    },
  );

  test(
    'unfinished records are marked interrupted and notify on next start',
    () async {
      final store = FileTaskStore(directory, clock: () => 5000);
      await store.init();
      await store.save(_record('running', state: TaskState.running, epoch: 9));
      await store.save(
        _record('child', state: TaskState.running, parent: 'running', epoch: 9),
      );
      await store.flush();

      final reopened = FileTaskStore(directory, clock: () => 5000);
      await reopened.init();

      final running = (await reopened.find('running'))!;
      expect(running.state, TaskState.error);
      expect(running.epoch, 9);
      expect(running.error, contains('interrupted'));
      expect(running.notificationPending, isTrue);
      expect(running.updatedAt, 5000);

      final child = (await reopened.find('child'))!;
      expect(child.state, TaskState.error);
      expect(child.notificationPending, isFalse);
      expect(
        (await reopened.pendingNotifications()).map((item) => item.taskId),
        <String>['running'],
      );

      // The interruption is durable, not only in memory.
      final third = FileTaskStore(directory, clock: () => 6000);
      await third.init();
      expect((await third.find('running'))!.state, TaskState.error);
    },
  );

  test('a corrupt primary falls back to the last-known-good backup', () async {
    final store = FileTaskStore(directory);
    await store.init();
    await store.save(_record('t1', result: 'one'));
    await store.flush();
    await store.save(_record('t2', result: 'two'));
    await store.flush();

    await store.file.writeAsString('{not json');

    final reopened = FileTaskStore(directory);
    await reopened.init();
    expect((await reopened.find('t1'))!.result, 'one');
  });

  test('a corrupt snapshot without a backup fails explicitly', () async {
    final file = File('${directory.path}/tasks.json');
    await file.writeAsString('{"schema":"aiui.tasks","version":1,"records":');

    final store = FileTaskStore(directory);
    await expectLater(store.init(), throwsA(isA<TaskStoreFormatException>()));
  });

  test('a backup copy failure leaves the previous primary readable', () async {
    final file = File('${directory.path}/tasks.json');
    final first = DurableTaskStore(FileSnapshotBackend(file));
    await first.init();
    await first.save(_record('t1', result: 'one'));
    await first.save(_record('t2', result: 'two'));
    await first.flush();

    final failing = DurableTaskStore(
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
      failing.save(_record('t3', result: 'three')),
      throwsA(isA<FileSystemException>()),
    );

    final reopened = FileTaskStore(directory);
    await reopened.init();
    expect((await reopened.records()).map((item) => item.taskId), <String>[
      't1',
      't2',
    ]);
  });

  test('a temp write failure leaves the previous primary readable', () async {
    final file = File('${directory.path}/tasks.json');
    final first = DurableTaskStore(FileSnapshotBackend(file));
    await first.init();
    await first.save(_record('t1', result: 'one'));
    await first.save(_record('t2', result: 'two'));
    await first.flush();

    final failing = DurableTaskStore(
      FileSnapshotBackend(
        file,
        fileSystem: _FailingFileSystem(
          failWrite: (file) => file.path.endsWith('.tmp'),
        ),
      ),
    );
    await failing.init();
    await expectLater(
      failing.save(_record('t3', result: 'three')),
      throwsA(isA<FileSystemException>()),
    );

    final reopened = FileTaskStore(directory);
    await reopened.init();
    expect((await reopened.records()).map((item) => item.taskId), <String>[
      't1',
      't2',
    ]);
  });

  test('a primary rename failure never deletes the old primary', () async {
    final file = File('${directory.path}/tasks.json');
    final first = DurableTaskStore(FileSnapshotBackend(file));
    await first.init();
    await first.save(_record('t1', result: 'one'));
    await first.save(_record('t2', result: 'two'));
    await first.flush();

    final failing = DurableTaskStore(
      FileSnapshotBackend(
        file,
        fileSystem: _FailingFileSystem(
          failRename: (source, destination) =>
              destination.path.endsWith('tasks.json'),
        ),
      ),
    );
    await failing.init();
    await expectLater(
      failing.save(_record('t3', result: 'three')),
      throwsA(isA<FileSystemException>()),
    );

    final reopened = FileTaskStore(directory);
    await reopened.init();
    expect((await reopened.records()).map((item) => item.taskId), <String>[
      't1',
      't2',
    ]);
  });

  test(
    'a backup rename failure propagates and keeps both copies readable',
    () async {
      final file = File('${directory.path}/tasks.json');
      final first = DurableTaskStore(FileSnapshotBackend(file));
      await first.init();
      await first.save(_record('t1', result: 'one'));
      await first.save(_record('t2', result: 'two'));
      await first.flush();

      final failing = DurableTaskStore(
        FileSnapshotBackend(
          file,
          fileSystem: _FailingFileSystem(
            failRename: (source, destination) =>
                destination.path == '${file.path}.bak',
          ),
        ),
      );
      await failing.init();
      await expectLater(
        failing.save(_record('t3', result: 'three')),
        throwsA(isA<FileSystemException>()),
      );

      final reopened = FileTaskStore(directory);
      await reopened.init();
      expect((await reopened.records()).map((item) => item.taskId), <String>[
        't1',
        't2',
      ]);
    },
  );

  test(
    'recovery restores the verified backup before the next write rotates it',
    () async {
      final store = FileTaskStore(directory);
      await store.init();
      await store.save(_record('a', result: 'a'));
      await store.save(_record('b', result: 'b'));
      await store.flush();

      await store.file.writeAsString('{corrupt primary');

      final recovered = FileTaskStore(directory);
      await recovered.init();
      // The primary was repaired from the backup before any new write.
      final restoredPrimary = Map<String, Object?>.from(
        jsonDecode(await recovered.file.readAsString()) as Map,
      );
      expect(restoredPrimary['schema'], 'aiui.tasks');

      await recovered.save(_record('c', result: 'c'));
      await recovered.flush();

      // The good backup is still the pre-corruption snapshot, not the corrupt
      // primary bytes.
      final backup = Map<String, Object?>.from(
        jsonDecode(await recovered.backupFile.readAsString()) as Map,
      );
      final records = (backup['records'] as List).cast<Map<dynamic, dynamic>>();
      expect(
        records.map((entry) => (entry['record'] as Map)['task_id']),
        <String>['a'],
      );
    },
  );

  test(
    'a failed recovery restore is propagated and keeps the backup',
    () async {
      final file = File('${directory.path}/tasks.json');
      final store = FileTaskStore(directory);
      await store.init();
      await store.save(_record('a', result: 'a'));
      await store.save(_record('b', result: 'b'));
      await store.flush();
      await store.file.writeAsString('{corrupt primary');

      final failing = DurableTaskStore(
        FileSnapshotBackend(
          file,
          fileSystem: _FailingFileSystem(
            failRename: (source, destination) =>
                destination.path.endsWith('tasks.json'),
          ),
        ),
      );
      await expectLater(failing.init(), throwsA(isA<FileSystemException>()));

      // The good backup is untouched.
      final backup = jsonDecode(await store.backupFile.readAsString()) as Map;
      expect(backup['schema'], 'aiui.tasks');
    },
  );

  test(
    'a leftover temp file is ignored; the previous primary is used',
    () async {
      final store = FileTaskStore(directory);
      await store.init();
      await store.save(_record('a', result: 'a'));
      await store.save(_record('b', result: 'b'));
      await store.flush();

      // Simulate a crash after writing the temp file but before the rename.
      await File('${store.file.path}.tmp')
          .writeAsString('{"schema":"aiui.tasks","version":1,"records":[]}');

      final reopened = FileTaskStore(directory);
      await reopened.init();
      expect((await reopened.records()).map((item) => item.taskId), <String>[
        'a',
        'b',
      ]);
    },
  );

  test('concurrent saves are ordered and all survive reopening', () async {
    final store = FileTaskStore(directory);
    await store.init();
    final writes = <Future<void>>[
      for (var index = 0; index < 12; index++)
        store.save(_record('task-$index', result: index, createdAt: index)),
    ];
    await Future.wait(writes);
    await store.flush();

    final reopened = FileTaskStore(directory);
    await reopened.init();
    expect((await reopened.records()).map((item) => item.taskId), <String>[
      for (var index = 0; index < 12; index++) 'task-$index',
    ]);
  });

  test('archiving is persisted', () async {
    final store = FileTaskStore(directory);
    await store.init();
    await store.save(_record('t1', notificationPending: true));
    await store.flush();

    expect(await store.markArchived('t1'), isTrue);
    await store.flush();

    final reopened = FileTaskStore(directory);
    await reopened.init();
    final record = (await reopened.find('t1'))!;
    expect(record.archived, isTrue);
    expect(record.notificationPending, isFalse);
  });

  test('newTaskId stays unique without a persisted counter', () {
    final ids = <String>{
      for (var index = 0; index < 2000; index++) newTaskId(),
    };
    expect(ids, hasLength(2000));
    expect(ids.every((id) => id.startsWith('task_')), isTrue);
  });
}
