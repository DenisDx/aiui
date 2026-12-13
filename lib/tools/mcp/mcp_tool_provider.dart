/// MCP discovery and registration (SPEC 7.6, MCP-01…MCP-04, SAFE-01).
///
/// [McpToolProvider] implements the [ToolProvider] seam: bootstrap supplies it
/// to [ToolRegistryImpl], runs discovery once at startup and the registry reads
/// the current completed set synchronously. Discovery:
///
/// * skips disabled servers (never connects) and unapproved servers
///   ([McpApprovalState.unapproved] — import safety, SAFE-01);
/// * initializes each remaining server and fetches `tools/list`;
/// * applies the server allow-list (empty = all tools);
/// * namespaces every tool as `<serverId>_<toolName>`, sanitized to
///   `[A-Za-z0-9_-]`, and fails explicitly on a collision after sanitization
///   (within the server, with another MCP tool, or with a reserved built-in);
/// * maps the cancellation mode from `readOnlyHint` or the per-server override.
///
/// A failing server is marked unavailable, reported through [McpErrorReporter]
/// and never blocks startup or other servers (MCP-04). Re-discovery is an
/// explicit [discover] call (a reconnect seam); calls themselves follow the
/// client's documented retry policy.
///
/// **Secrets.** Every configured server token is collected from the injected
/// [SecretsProvider] and redacted from server-originated messages, tool
/// content and structured values before they reach diagnostics or the model
/// (R4C-02). The collection spans ALL configured servers, so one server cannot
/// reflect another server's credential.
///
/// **Capabilities.** A server that did not negotiate `capabilities.tools` is
/// not asked for `tools/list` and contributes no tools (R4C-04).
///
/// **Confirmation.** Any non-`request` mode (`execute` or `task`) requires
/// confirmation (SPEC 7.10: side-effecting actions require the exact target and
/// payload); only read-only `request` tools do not (R4C-05).
library;

import 'dart:convert';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../http_client.dart';
import '../secrets.dart';
import 'mcp_client.dart';
import 'mcp_config.dart';
import 'mcp_redaction.dart';
import 'mcp_transport.dart';

/// Upper bound for one model-visible MCP result after redaction.
///
/// Matches the runtime's default result limit so an oversized redacted result
/// is rejected explicitly instead of being constructed and then discarded. The
/// redactor itself is non-expanding, so this only rejects results that were
/// already too large (N4C-06).
const int mcpMaxRedactedResultBytes = 1024 * 1024;

/// Reports a server-level discovery problem (non-fatal, MCP-04).
///
/// Bootstrap wires this to diagnostics and to a `session.error` bridge when a
/// router is available; without a session the diagnostic is the honest sink.
/// Implementations must not throw.
typedef McpErrorReporter = void Function(
  McpServerConfig server,
  String code,
  String message,
);

/// Sanitizes one name part to the model-compatible `[A-Za-z0-9_-]` alphabet.
String sanitizeMcpNamePart(String value) =>
    value.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');

/// Builds the namespaced tool name `<serverId>_<toolName>`.
///
/// Both parts are sanitized; a collision introduced by sanitization is rejected
/// by [McpToolProvider.discover] instead of silently shadowing a tool.
String mcpToolName(String serverId, String toolName) =>
    '${sanitizeMcpNamePart(serverId)}_${sanitizeMcpNamePart(toolName)}';

/// MCP tool provider backed by one [McpClient] per connected server.
final class McpToolProvider implements ToolProvider {
  /// Creates a provider.
  ///
  /// [clientFactory] is injectable for tests; the default creates a real
  /// Streamable HTTP [McpClient] from the server configuration.
  McpToolProvider({
    required HttpClientPort httpClient,
    required SecretsProvider secrets,
    McpClient Function(McpServerConfig config)? clientFactory,
    McpErrorReporter? onError,
    Iterable<String> additionalRedactedSecrets = const <String>[],
  }) : _secrets = secrets,
       _additionalRedactedSecrets = List<String>.unmodifiable(
         additionalRedactedSecrets,
       ),
       _clientFactory =
           clientFactory ??
           ((config) => McpClient(
             config: config,
             httpClient: httpClient,
             secrets: secrets,
           )),
       // ignore: prefer_initializing_formals
       _onError = onError;

  final McpClient Function(McpServerConfig config) _clientFactory;
  final McpErrorReporter? _onError;
  final SecretsProvider _secrets;
  final List<String> _additionalRedactedSecrets;

  List<ToolRegistration> _tools = const <ToolRegistration>[];
  Map<String, McpClient> _clients = <String, McpClient>{};
  final Map<String, String> _unavailable = <String, String>{};
  bool _discovering = false;

  @override
  List<ToolRegistration> get tools => _tools;

  /// Servers that could not be connected at the last discovery, with a
  /// secret-free reason.
  ///
  /// This is the "marked unavailable" status of SPEC 7.6 for the settings/UI
  /// layer; it is not an error state and startup continued (MCP-04).
  Map<String, String> get unavailableServers =>
      Map<String, String>.unmodifiable(_unavailable);

  /// Server ids that connected at the last discovery.
  Set<String> get connectedServers => Set<String>.unmodifiable(_clients.keys);

  /// Discovers tools from [servers] and replaces the registered set.
  ///
  /// [reservedNames] are names that already exist in the catalog (built-ins and
  /// plugin tools); an MCP tool that would shadow one is an explicit collision
  /// error, not a silent replacement. The call is not re-entrant.
  Future<void> discover(
    List<McpServerConfig> servers, {
    Set<String> reservedNames = const <String>{},
  }) async {
    if (_discovering) {
      throw StateError('MCP discovery is already running');
    }
    _discovering = true;
    try {
      await _disposeClients();
      _unavailable.clear();
      // Collect every configured token up front, including servers that are
      // disabled or unapproved: a connected server must never be able to
      // reflect ANY configured credential into diagnostics or a result.
      final redactor = _buildRedactor(servers);
      final registrations = <ToolRegistration>[];
      final clients = <String, McpClient>{};
      final usedNames = <String>{...reservedNames};
      final seenServerIds = <String>{};

      for (final server in servers) {
        if (!server.enabled) continue;
        if (!seenServerIds.add(server.id)) {
          _report(
            server,
            'mcp_config_error',
            'duplicate server id "${redactor.redact(server.id)}"; the later '
                'entry was ignored',
          );
          continue;
        }
        if (!server.approved) {
          _report(
            server,
            'mcp_server_unapproved',
            'not connected: the server is not approved by the user (SAFE-01)',
          );
          continue;
        }
        McpClient? client;
        try {
          client = _clientFactory(server);
          final remoteTools = await client.listTools();
          final localNames = <String>{};
          final localRegistrations = <ToolRegistration>[];
          for (final tool in remoteTools) {
            if (server.allowedTools.isNotEmpty &&
                !server.allowedTools.contains(tool.name)) {
              continue;
            }
            // The model-visible local name is derived from REDACTED parts
            // first; sanitization and collision checks therefore operate on
            // the redacted name, and the raw remote name survives only in the
            // private invocation closure (N4C-01).
            final name = mcpToolName(
              redactor.redact(server.id),
              redactor.redact(tool.name),
            );
            if (!localNames.add(name)) {
              throw McpDiscoveryException(
                'tools "${tool.name}" collide after name sanitization '
                '(as "$name")',
              );
            }
            if (usedNames.contains(name)) {
              throw McpDiscoveryException(
                'tool "$name" collides with an existing tool; the server was '
                'not registered',
              );
            }
            localRegistrations.add(
              _registration(server, tool, name, client, redactor),
            );
          }
          usedNames.addAll(localNames);
          registrations.addAll(localRegistrations);
          clients[server.id] = client;
          _unavailable.remove(server.id);
          client = null; // ownership moved to the provider
        } on McpException catch (error) {
          final reason = redactor.redact(error.message);
          _unavailable[server.id] = reason;
          _report(server, 'mcp_server_unavailable', reason);
          await _disposeClient(client);
        } catch (error) {
          final reason = 'connection failed (${error.runtimeType})';
          _unavailable[server.id] = reason;
          _report(server, 'mcp_server_unavailable', reason);
          await _disposeClient(client);
        }
      }

      _clients = clients;
      _tools = List<ToolRegistration>.unmodifiable(registrations);
    } finally {
      _discovering = false;
    }
  }

  /// Closes every MCP session and forgets the discovered tools.
  Future<void> dispose() async {
    await _disposeClients();
    _tools = const <ToolRegistration>[];
    _unavailable.clear();
  }

  ToolRegistration _registration(
    McpServerConfig server,
    McpRemoteTool tool,
    String name,
    McpClient client,
    McpSecretRedactor redactor,
  ) {
    final mode = mcpToolMode(server, tool);
    final redactedServerId = redactor.redact(server.id);
    final redactedToolName = redactor.redact(tool.name);
    final description = redactor.redact(
      tool.description.trim().isEmpty
          ? 'MCP tool "$redactedToolName" provided by server '
                '"$redactedServerId".'
          : '[$redactedServerId] ${tool.description}',
    );
    // The whole declaration tree is model/UI-bound: keys, descriptions,
    // defaults and enum values included, not only the top-level strings.
    final parameters =
        redactor.redactJson(tool.inputSchema) as Map<String, Object?>;
    return ToolRegistration(
      ToolSpec(
        name: name,
        description: description,
        parameters: parameters,
        mode: mode,
        // Only read-only request-mode calls are exempt. A task override of a
        // side-effecting tool is still dangerous and must be confirmed; a
        // refusal or timeout means no remote tools/call is sent (R4C-05).
        confirmation: mode == ToolMode.request
            ? ToolConfirmationPolicy.none
            : ToolConfirmationPolicy.required,
        target: (_) => 'mcp:$redactedServerId:$redactedToolName',
      ),
      (call) async {
        try {
          // The raw remote name is used only for this private invocation; it
          // is never part of the catalog, the description or the target.
          final result = await client.callTool(
            tool.name,
            call.arguments,
            retryTransport: mode == ToolMode.request,
            outputSchema: tool.outputSchema,
          );
          if (result.isError) {
            throw ToolExecutionException(redactor.redact(result.errorSummary));
          }
          final content = redactor.redactJson(result.content);
          final structured = redactor.redactJson(result.structuredContent);
          // Bound the redacted, model-visible shape before it becomes the
          // final result (N4C-06).
          final size = utf8
              .encode(
                jsonEncode(<String, Object?>{
                  'content': content,
                  'structuredContent': ?structured,
                }),
              )
              .length;
          if (size > mcpMaxRedactedResultBytes) {
            throw ToolExecutionException(
              'the redacted MCP result exceeds the '
              '$mcpMaxRedactedResultBytes byte limit',
              code: ToolErrorCodes.invalidResult,
            );
          }
          return <String, Object?>{
            'content': content,
            'isError': false,
            'structuredContent': ?structured,
          };
        } on ToolExecutionException {
          rethrow;
        } on McpUncertainOutcomeException catch (error) {
          throw ToolExecutionException(
            redactor.redact(error.message),
            code: ToolErrorCodes.uncertainOutcome,
          );
        } on McpInvalidResultException catch (error) {
          throw ToolExecutionException(
            redactor.redact(error.message),
            code: ToolErrorCodes.invalidResult,
          );
        } on McpException catch (error) {
          // A deliberate, secret-free explanation for the model; arbitrary
          // server text never reaches the context outside this bounded path.
          throw ToolExecutionException(redactor.redact(error.message));
        }
      },
    );
  }

  McpSecretRedactor _buildRedactor(List<McpServerConfig> servers) {
    final values = <String>{..._additionalRedactedSecrets};
    for (final server in servers) {
      final reference = server.tokenSecretName;
      if (reference == null) continue;
      try {
        final value = _secrets.lookup(reference);
        if (value != null) values.add(value);
      } on Object {
        // A failing lookup is reported when a request is built; redaction must
        // still cover every credential that can be read.
      }
    }
    return McpSecretRedactor(values);
  }

  void _report(McpServerConfig server, String code, String message) {
    final reporter = _onError;
    if (reporter == null) return;
    try {
      reporter(server, code, message);
    } on Object {
      // A reporting failure must never break discovery or hide other servers.
    }
  }

  Future<void> _disposeClients() async {
    final clients = _clients;
    _clients = <String, McpClient>{};
    for (final client in clients.values) {
      await _disposeClient(client);
    }
  }

  Future<void> _disposeClient(McpClient? client) async {
    if (client == null) return;
    try {
      await client.dispose();
    } on Object {
      // Best effort; the local session is discarded either way.
    }
  }
}
