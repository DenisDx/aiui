/// Compile-time Web origin for the same-origin MCP preset (SPEC_.md).
///
/// On Web the app presets an MCP server at the origin it was loaded from. The
/// value is derived from `Uri.base` (the document base URI, which is the page
/// URL in Flutter Web); native builds return `null` and never preset a server.
/// Tests and embedding may inject an explicit origin through bootstrap.
library;

import 'platform_origin_stub.dart'
    if (dart.library.io) 'platform_origin_io.dart'
    if (dart.library.js_interop) 'platform_origin_web.dart'
    as platform;

/// The Web load origin, or `null` on non-Web platforms.
Uri? get defaultWebOrigin => platform.defaultWebOrigin;
