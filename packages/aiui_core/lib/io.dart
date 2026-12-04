/// Native implementations of the aiui task store (`dart:io`).
///
/// This library is imported only on native platforms. Web builds use the app
/// layer's IndexedDB adapter instead (SPEC 10.2).
library;

export 'src/io/file_snapshot_backend.dart';
export 'src/memory/file_memory_store.dart';
export 'src/tools/file_task_store.dart';
