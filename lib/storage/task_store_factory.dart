/// Platform selection for the default persistent task store (SPEC 10.2).
///
/// Web builds use IndexedDB; native builds use a file. The choice is made at
/// compile time through conditional imports, so `dart:io` and `dart:js_interop`
/// never enter the wrong build. An injected store always wins in bootstrap.
library;

import 'package:aiui_core/aiui_core.dart';

import 'task_store_factory_stub.dart'
    if (dart.library.io) 'task_store_factory_io.dart'
    if (dart.library.js_interop) 'task_store_factory_web.dart'
    as platform;

/// Creates the platform default persistent [TaskStore].
///
/// The returned store still requires `init()`; bootstrap calls it under the
/// storage timeout policy.
TaskStore createPlatformTaskStore() => platform.createPlatformTaskStore();
