/// Web same-origin MCP preset (SPEC_.md amendment, user decision 2026-12-03).
///
/// The Web default configuration presets one MCP server at the origin the app
/// was loaded from. It is enabled and approved (a shipped default, not an
/// imported permission), expects to provide `web-search` and `web-fetch`, and
/// uses the standard `/mcp` endpoint path. An unreachable preset follows
/// MCP-04: startup continues and the failure is reported as a non-fatal
/// `session.error`/diagnostic.
///
/// Native builds have no preset. The origin is injectable through bootstrap for
/// tests and embedding; the platform default is `Uri.base` on Web.
library;

import 'mcp_config.dart';

/// Id of the preset server.
const String webPresetServerId = 'origin';

/// Endpoint path of the preset server.
const String webPresetPath = '/mcp';

/// Builds the Web preset from [origin], or returns `null` when there is none.
///
/// The port is the origin's effective port (80/443 when the page URL omits it)
/// so [McpServerConfig.endpointUri] reproduces the exact origin. The server is
/// approved and enabled by default.
McpServerConfig? mcpPresetFromOrigin(Uri? origin) {
  if (origin == null) return null;
  if (origin.scheme != 'http' && origin.scheme != 'https') return null;
  if (origin.host.isEmpty) return null;
  final tls = origin.scheme == 'https';
  return McpServerConfig(
    id: webPresetServerId,
    host: origin.host,
    port: origin.hasPort ? origin.port : (tls ? 443 : 80),
    path: webPresetPath,
    tls: tls,
    enabled: true,
    approval: McpApprovalState.approved,
  );
}
