/// Pure-Dart core for aiui.
///
/// The router, session, context builder, tool registry and task store
/// (SPEC 17.3) arrive in the implementation order of SPEC 15. This package
/// currently provides the graph model and its JSON5 loader (SPEC 6.2), the
/// router runtime (SPEC 6.3, step 2), the session ContextBuilder (SPEC 8,
/// step 5) and the tool subsystem behind the router (SPEC 7.1–7.3, 7.7–7.10,
/// step 4a), built on the packet and node contracts of `aiui_sdk`.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

export 'src/context/context_builder.dart';
export 'src/graph/graph.dart';
export 'src/graph/graph_loader.dart';
export 'src/memory/memory_store.dart';
export 'src/router/diagnostics.dart';
export 'src/router/identifiers.dart';
export 'src/router/registry_error_bridge.dart';
export 'src/router/router.dart';
export 'src/router/session.dart';
export 'src/snapshot_backend.dart';
export 'src/tools/json_schema_validator.dart';
export 'src/tools/json_value.dart';
export 'src/tools/task_store.dart';
export 'src/tools/tool_budget.dart';
export 'src/tools/tool_registry.dart';
export 'src/tools/tool_runtime.dart';

/// Version of the aiui core package.
const String aiuiCoreVersion = '0.1.0';

/// The SDK version this core is built against.
const String aiuiCoreSdkVersion = aiuiSdkVersion;
