/// Web default memory store: IndexedDB (SPEC 10.2, decision 5).
library;

import 'package:aiui_core/aiui_core.dart';

import 'indexeddb_memory_store.dart';

/// Creates the IndexedDB-backed store.
MemoryStore createPlatformMemoryStore() => IndexedDbMemoryStore();
