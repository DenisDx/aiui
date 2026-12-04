/// Adapters from effective `AppConfig` values to runtime tool/provider
/// settings (SPEC §7.6–7.10, §10).
///
/// This is intentionally small and value-only: it maps the settings schema to
/// the existing `McpServerConfig`, `BuiltinToolsConfig` and `QwenConfig`
/// objects. Tool budget enforcement itself is a later runtime step; the schema
/// and its validation are defined here.
library;

import 'package:aiui_core/aiui_core.dart'
    show MapToolEnabledState, ToolEnabledState;

import '../nodes/qwen/qwen_config.dart';
import '../tools/builtin_tools.dart';
import '../tools/mcp/mcp_config.dart';
import 'app_config_schema.dart';

/// The enable state derived from `tools.<name>.enabled` for every tool
/// (built-in, MCP and plugin) plus per-tool MCP overrides.
ToolEnabledState toolEnabledStateFrom(AppConfigValues values) {
  return MapToolEnabledState(values.toolEnabled);
}

/// The built-in tool configuration derived from `tools.*`.
BuiltinToolsConfig builtinToolsConfigFrom(AppConfigValues values) {
  return BuiltinToolsConfig(
    maxSearchResults: values.maxSearchResults,
    maxFetchUrls: values.maxFetchUrls,
    maxFetchTokens: values.maxFetchTokens,
    maxFetchTokensPerUrl: values.maxFetchTokensPerUrl,
    maxFetchSnippets: values.maxFetchSnippets,
    memoryWriteConfirmation:
        values.confirmSideEffects && values.memoryWriteConfirmation,
    defaultCountry: values.braveCountry,
    defaultSearchLanguage: values.braveLanguage,
  );
}

/// The Qwen configuration, or `null` when the provider is disabled or has no
/// workspace configured.
///
/// The DashScope key is not part of the object: the adapter reads it through
/// the credential-ref-aware `SecretsProvider` at connect time.
QwenConfig? qwenConfigFrom(AppConfigValues values) {
  final settings = values.qwen;
  if (!settings.enabled || settings.workspaceId.trim().isEmpty) return null;
  try {
    return QwenConfig(
      workspaceId: settings.workspaceId,
      region: settings.region,
      model: settings.model,
      voice: settings.voice,
    );
  } on ArgumentError {
    // An invalid value is reported by semantic validation; bootstrap keeps the
    // provider off rather than throwing during startup.
    return null;
  }
}

/// The MCP server configurations derived from `tools.mcp.servers[]`.
///
/// A server connects only when the user approved it; a new or imported server
/// stays unapproved until the MCP approval UI or the settings tree records the
/// approval in the same `AppConfig` document (SPEC §7.6 import safety, step
/// 8b). The shipped Web `origin` preset is approved separately by bootstrap.
List<McpServerConfig> mcpServersFrom(AppConfigValues values) {
  final result = <McpServerConfig>[];
  for (final server in values.mcpServers) {
    final budget = values.budgetFor('mcp.${server.id}');
    result.add(
      McpServerConfig(
        id: server.id,
        host: server.host,
        port: server.port,
        path: server.path,
        tls: server.tls,
        enabled: server.enabled,
        timeout: Duration(milliseconds: server.timeoutMs),
        maxResponseBytes: budget.maxResultBytes,
        tokenSecretName: server.tokenCredentialRef,
        allowedTools: server.allowedTools,
        approval: server.approved
            ? McpApprovalState.approved
            : McpApprovalState.unapproved,
      ),
    );
  }
  return result;
}

/// An `McpConfigProvider` over the current effective values.
final class AppConfigMcpConfigProvider implements McpConfigProvider {
  /// Creates a provider that reads the values at call time.
  AppConfigMcpConfigProvider(this.values);

  /// Current effective values.
  final AppConfigValues Function() values;

  @override
  Future<List<McpServerConfig>> loadServers() async => mcpServersFrom(values());
}
