/// Adapters from effective `AppConfig` values to runtime tool/provider
/// settings (SPEC §7.6–7.10, §10).
///
/// This is intentionally small and value-only: it maps the settings schema to
/// the existing `McpServerConfig`, `BuiltinToolsConfig` and `QwenConfig`
/// objects, plus the effective per-tool `ToolBudget` consumed by
/// `ToolRuntime` (SPEC §7.10).
library;

import 'package:aiui_core/aiui_core.dart'
    show MapToolEnabledState, ToolBudget, ToolBudgetResolver, ToolEnabledState;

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
/// workspace.
///
/// The DashScope key is not part of the object: the adapter reads it through
/// the credential-ref-aware `SecretsProvider` at connect time.
QwenConfig? qwenConfigFrom(AppConfigValues values) {
  final settings = values.qwen;
  if (!settings.enabled) return null;
  // Both dialects embed the workspace in the host name, so it is required.
  if (settings.workspaceId.trim().isEmpty) return null;
  try {
    return QwenConfig(
      workspaceId: settings.workspaceId,
      region: settings.region,
      model: settings.model,
      baseUrl: settings.baseUrl,
      voice: settings.voice,
      conversationTerminationDelay: Duration(
        seconds: settings.conversationTerminationDelay,
      ),
    );
  } on ArgumentError {
    // A malformed value (for example an invalid workspace or model format) is
    // reported by semantic validation; bootstrap keeps the provider off rather
    // than throwing during startup. An unknown but well-formed model id is
    // accepted and only surfaced as an unverified-model warning.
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
    final budget = effectiveToolBudgetFrom(values, 'mcp.${server.id}');
    result.add(
      McpServerConfig(
        id: server.id,
        host: server.host,
        port: server.port,
        path: server.path,
        tls: server.tls,
        enabled: server.enabled,
        timeout: Duration(milliseconds: server.timeoutMs),
        maxResponseBytes: budget.maxResultBytes ?? 1048576,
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

/// The effective per-tool budget derived from `tools.budgets` (SPEC §7.10).
///
/// Values are sanitized to the schema defaults so a malformed document cannot
/// crash the runtime: negative call/duration/volume limits mean unlimited,
/// and non-positive concurrency/timeout/result caps fall back to the documented
/// defaults.
ToolBudget toolBudgetFrom(ToolBudgetSettings settings) {
  return ToolBudget(
    maxCallsPerMinute: settings.maxCallsPerMinute < 0
        ? 0
        : settings.maxCallsPerMinute,
    maxCallsPerSession: settings.maxCallsPerSession < 0
        ? 0
        : settings.maxCallsPerSession,
    maxDurationMs: settings.maxDurationMs < 0 ? 0 : settings.maxDurationMs,
    maxVolumeBytes: settings.maxVolumeBytes < 0 ? 0 : settings.maxVolumeBytes,
    maxConcurrentCalls: settings.maxConcurrentCalls > 0
        ? settings.maxConcurrentCalls
        : 1,
    callTimeout: Duration(
      milliseconds: settings.timeoutMs > 0 ? settings.timeoutMs : 30000,
    ),
    maxResultBytes: settings.maxResultBytes > 0
        ? settings.maxResultBytes
        : 1048576,
  );
}

/// The effective budget for [tool]: `tools.budgets.defaults` overlaid field by
/// field with `tools.budgets.per_tool.<tool>` (step8a schema).
///
/// Missing fields inherit the defaults map, then the built-in schema defaults,
/// so an imported per-tool fragment does not silently reset unrelated caps.
ToolBudget effectiveToolBudgetFrom(AppConfigValues values, String tool) {
  final budgets = _objectMap(values.rawTools['budgets']);
  final defaults = _objectMap(budgets['defaults']);
  final perTool = _objectMap(_objectMap(budgets['per_tool'])[tool]);
  final merged = <String, Object?>{...defaults, ...perTool};
  return toolBudgetFrom(
    ToolBudgetSettings(
      maxCallsPerMinute: _intValue(merged['max_calls_per_minute'], 0),
      maxCallsPerSession: _intValue(merged['max_calls_per_session'], 0),
      maxDurationMs: _intValue(merged['max_duration_ms'], 0),
      maxVolumeBytes: _intValue(merged['max_volume_bytes'], 0),
      maxConcurrentCalls: _intValue(merged['max_concurrent_calls'], 1),
      timeoutMs: _intValue(merged['timeout_ms'], 30000),
      maxResultBytes: _intValue(merged['max_result_bytes'], 1048576),
    ),
  );
}

/// A `ToolBudgetResolver` over the current effective `AppConfig` values.
final class AppConfigToolBudgetResolver implements ToolBudgetResolver {
  /// Creates a resolver that reads the values at call time.
  AppConfigToolBudgetResolver(this.values);

  /// Current effective values.
  final AppConfigValues Function() values;

  @override
  ToolBudget budgetFor(String tool) => effectiveToolBudgetFrom(values(), tool);
}

Map<String, Object?> _objectMap(Object? value) {
  if (value is! Map) return const <String, Object?>{};
  return <String, Object?>{
    for (final entry in value.entries)
      if (entry.key is String) entry.key as String: entry.value,
  };
}

int _intValue(Object? value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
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
