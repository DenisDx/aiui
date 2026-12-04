/// MCP server configuration (SPEC 7.6).
///
/// The settings layer (SPEC 15 step 8) supplies the real `mcp.servers[]` list
/// through [McpConfigProvider]; until then bootstrap accepts a static list and
/// the Web same-origin preset. Server objects follow SPEC 7.6: unique `id`,
/// `enabled` (default `true`), `host`, `port`, `path`, `tls`, `timeout`, a token
/// through a credential reference, an allow-list (`allowedTools`; empty = all)
/// and an optional per-server mode override.
///
/// **Import safety (SPEC 7.6, SAFE-01).** [approval] defaults to
/// [McpApprovalState.unapproved], so a server constructed from imported or
/// loaded configuration is never connected until the user confirms it. Shipped
/// defaults (the Web preset) pass [McpApprovalState.approved] explicitly.
///
/// **No secrets in configuration.** A token is never stored inline: the
/// optional [tokenSecretName] names an entry in the injected
/// [SecretsProvider], and the value is read only when a request is built.
library;

import 'package:aiui_sdk/aiui_sdk.dart' show ToolMode;

import '../http_client.dart' show defaultMaxResponseBytes;

/// Whether a configured server may be connected (SPEC 7.6, SAFE-01).
enum McpApprovalState {
  /// The user (or a shipped default) approved this server.
  approved,

  /// Introduced by an import/load and not yet confirmed; never connected.
  unapproved,
}

/// Configuration of one MCP Streamable HTTP server (SPEC 7.6).
final class McpServerConfig {
  /// Creates a server configuration.
  ///
  /// Throws [ArgumentError] for an empty id/host, an out-of-range port, a path
  /// that does not start with `/`, a non-positive timeout, empty allow-list
  /// entries or an empty credential reference.
  McpServerConfig({
    required this.id,
    required this.host,
    this.port = 0,
    this.path = '/mcp',
    this.tls = false,
    this.enabled = true,
    this.timeout = const Duration(seconds: 20),
    this.maxResponseBytes = defaultMaxResponseBytes,
    this.tokenSecretName,
    this.allowedTools = const <String>[],
    this.defaultMode,
    this.approval = McpApprovalState.unapproved,
  }) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'the server id must not be empty');
    }
    if (host.trim().isEmpty) {
      throw ArgumentError.value(host, 'host', 'the host must not be empty');
    }
    if (port < 0 || port > 65535) {
      throw ArgumentError.value(port, 'port', 'the port must be 0-65535');
    }
    if (!path.startsWith('/')) {
      throw ArgumentError.value(path, 'path', 'the path must start with "/"');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'the request timeout must be positive',
      );
    }
    if (maxResponseBytes <= 0) {
      throw ArgumentError.value(
        maxResponseBytes,
        'maxResponseBytes',
        'the response byte cap must be positive',
      );
    }
    if (allowedTools.any((name) => name.trim().isEmpty)) {
      throw ArgumentError.value(
        allowedTools,
        'allowedTools',
        'allow-list entries must not be empty',
      );
    }
    if (tokenSecretName != null && tokenSecretName!.trim().isEmpty) {
      throw ArgumentError.value(
        tokenSecretName,
        'tokenSecretName',
        'the credential reference must not be empty',
      );
    }
  }

  /// Server id; also the namespace prefix of its tools.
  final String id;

  /// Host name or address (without scheme).
  final String host;

  /// Port; `0` means the scheme default (80/443).
  final int port;

  /// MCP endpoint path, starting with `/`.
  final String path;

  /// Whether `https` is used.
  final bool tls;

  /// Whether the server is used at all (SPEC 7.6 "use this server", default
  /// `true`). A disabled server is never connected.
  final bool enabled;

  /// Timeout of one HTTP request to this server.
  final Duration timeout;

  /// Raw response byte cap enforced while reading (R4C-03).
  ///
  /// The default [defaultMaxResponseBytes] (4 MiB) bounds one MCP response,
  /// including an SSE stream that keeps sending after the match. An oversized
  /// response aborts with an explicit tool error instead of exhausting memory.
  final int maxResponseBytes;

  /// Credential reference resolved through the injected [SecretsProvider].
  ///
  /// The value is sent as `Authorization: Bearer <token>`; a configured but
  /// missing secret is an explicit server-connection failure, never a silent
  /// unauthenticated request.
  final String? tokenSecretName;

  /// Allowed remote tool names; an empty list loads all tools (SPEC 7.6).
  final List<String> allowedTools;

  /// Per-server default mode override (SPEC 7.6, SPEC 20.3 decision).
  ///
  /// `null` maps each tool by its `readOnlyHint` annotation: read-only tools
  /// are `request`, everything else `execute`. A per-TOOL override is not
  /// implemented in v1.
  final ToolMode? defaultMode;

  /// Approval state (SPEC 7.6 import safety, SAFE-01).
  final McpApprovalState approval;

  /// Whether the server is approved for connection.
  bool get approved => approval == McpApprovalState.approved;

  /// Whether discovery may connect to this server.
  bool get connectable => enabled && approved;

  /// Endpoint URI derived from the configuration.
  ///
  /// The default port for the scheme is omitted so the URI is stable across
  /// `host`/`host:443` spellings.
  Uri get endpointUri {
    final scheme = tls ? 'https' : 'http';
    final defaultPort = tls ? 443 : 80;
    final effectivePort = port == 0 ? defaultPort : port;
    return Uri(
      scheme: scheme,
      host: host,
      port: effectivePort == defaultPort ? null : effectivePort,
      path: path,
    );
  }

  @override
  String toString() => 'McpServerConfig($id, $endpointUri)';
}

/// Source of the configured MCP servers (SPEC 7.6).
///
/// The real aiset-backed configuration implements this at SPEC 15 step 8.
abstract interface class McpConfigProvider {
  /// Loads the configured servers.
  Future<List<McpServerConfig>> loadServers();
}

/// A fixed server list for embedding and tests.
final class StaticMcpConfigProvider implements McpConfigProvider {
  /// Creates a provider over [servers].
  StaticMcpConfigProvider(List<McpServerConfig> servers)
    : _servers = List<McpServerConfig>.unmodifiable(servers);

  final List<McpServerConfig> _servers;

  @override
  Future<List<McpServerConfig>> loadServers() async => _servers;
}
