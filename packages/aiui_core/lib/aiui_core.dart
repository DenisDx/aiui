/// Pure-Dart core for aiui.
///
/// The router, session, context builder, tool registry and task store
/// (SPEC 17.3) arrive in the implementation order of SPEC 15. This package
/// currently provides the graph model and its JSON5 loader (SPEC 6.2),
/// built on the packet and node contracts of `aiui_sdk`.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

export 'src/graph/graph.dart';
export 'src/graph/graph_loader.dart';

/// Version of the aiui core package.
const String aiuiCoreVersion = '0.1.0';

/// The SDK version this core is built against.
const String aiuiCoreSdkVersion = aiuiSdkVersion;
