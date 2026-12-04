/// Web default task store: IndexedDB (SPEC 10.2, decision 5).
library;

import 'package:aiui_core/aiui_core.dart';

import 'indexeddb_task_store.dart';

/// Creates the IndexedDB-backed store.
TaskStore createPlatformTaskStore() => IndexedDbTaskStore();
