/// Compile-time platform capability selection for the built-in tools.
///
/// The approved platform policy (SPEC_.md; user decision 2026-12-03) registers
/// the Brave `web_search`/`web_fetch` built-ins on native platforms only. The
/// conditional import keeps `dart:io`/`dart:js_interop` out of the wrong build,
/// mirroring the HTTP client factory pattern.
library;

import 'platform_capabilities_stub.dart'
    if (dart.library.io) 'platform_capabilities_io.dart'
    if (dart.library.js_interop) 'platform_capabilities_web.dart'
    as platform;

/// Whether the Brave built-in web tools are registered on this platform.
///
/// `true` on native (the Brave API is reachable directly), `false` on Web.
bool get braveBuiltinsEnabled => platform.braveBuiltinsEnabled;
