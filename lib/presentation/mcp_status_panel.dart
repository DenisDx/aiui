/// Per-account MCP source status for the main workspace.
///
/// The panel lists every visible source (the built-in tools, user MCP servers
/// and the Xiaozhi tools), hides `disabled`/`unconfigured` sources, and offers a
/// details dialog for failures. It reloads when the voice session connects and
/// once more shortly after, so the server's context-build probe result is
/// picked up.
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../nodes/node_qwen_live_sound_llm.dart' show QwenConnectionState;
import '../server/mcp_status_controller.dart';
import '../server/server_models.dart';
import '../settings/app_config_schema.dart' show McpServerSettings;
import '../tools/mcp/mcp_tool_provider.dart';
import 'l10n/l10n.dart';
import 'theme/aiui_tokens.dart';

/// One rendered MCP row (a local setting or a server-reported source).
final class _McpEntry {
  const _McpEntry({
    required this.key,
    required this.name,
    required this.connected,
    required this.local,
    this.failureTitle,
    this.failureMessage,
    this.failureStatus,
  });

  /// Stable row id (`local:<id>` or `server:<name>`).
  final String key;

  /// Display name (host[:port] for local, address without scheme for server).
  final String name;

  /// Whether the source is usable at the last discovery/probe.
  final bool connected;

  /// Whether the entry comes from the client's local configuration.
  final bool local;

  /// Failure code/title when [connected] is false.
  final String? failureTitle;

  /// Failure detail, when known.
  final String? failureMessage;

  /// Remote HTTP status for server failures, when present.
  final int? failureStatus;

  /// Whether a details action exists; a local failure without a reason has none.
  bool get hasDetails =>
      failureTitle != null &&
      (!local || (failureMessage != null && failureMessage!.isNotEmpty));
}

/// Standard panel body showing the account's MCP source states.
class McpStatusPanel extends StatefulWidget {
  /// Creates the panel.
  ///
  /// [controller] is `null` when no account server is configured; the panel
  /// then shows its "not connected" hint. [connectionChanges] drives the
  /// post-connect refresh.
  const McpStatusPanel({
    super.key,
    required this.controller,
    this.localServers = const <McpServerSettings>[],
    this.mcpProvider,
    this.connectionChanges = const Stream<QwenConnectionState>.empty(),
  });

  /// The status loader; `null` shows the not-connected hint.
  final McpStatusController? controller;

  /// The client's own MCP servers (`tools.mcp.servers[]`).
  final List<McpServerSettings> localServers;

  /// Discovery outcome for the local servers; `null` means not discovered.
  final McpToolProvider? mcpProvider;

  /// Model connection changes; `connected` triggers a refresh.
  final Stream<QwenConnectionState> connectionChanges;

  @override
  State<McpStatusPanel> createState() => _McpStatusPanelState();
}

class _McpStatusPanelState extends State<McpStatusPanel> {
  StreamSubscription<QwenConnectionState>? _subscription;
  Timer? _delayedRefresh;

  @override
  void initState() {
    super.initState();
    _subscription = widget.connectionChanges.listen(_onConnection);
    final controller = widget.controller;
    if (controller != null &&
        controller.configured &&
        controller.sources.isEmpty &&
        !controller.loading) {
      unawaited(controller.refresh());
    }
  }

  @override
  void didUpdateWidget(covariant McpStatusPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.connectionChanges, widget.connectionChanges)) {
      _subscription?.cancel();
      _subscription = widget.connectionChanges.listen(_onConnection);
    }
  }

  /// Refreshes now and once more after the server's probe has settled.
  void _onConnection(QwenConnectionState state) {
    if (state != QwenConnectionState.connected) return;
    final controller = widget.controller;
    if (controller == null) return;
    unawaited(controller.refresh());
    _delayedRefresh?.cancel();
    _delayedRefresh = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) unawaited(controller.refresh());
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _delayedRefresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    if (controller == null) {
      final local = _entries(null);
      if (local.isEmpty) {
        return _hint(context, aiuiL10n(context).mcpStatusNotConnected);
      }
      return _list(context, local);
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = aiuiL10n(context);
        final entries = _entries(controller);
        if (!controller.configured) {
          if (entries.isEmpty) {
            return _hint(context, l10n.mcpStatusNotConnected);
          }
          return _list(context, entries);
        }
        if (controller.loading &&
            controller.sources.isEmpty &&
            entries.isEmpty) {
          return const Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        if (controller.error != null &&
            controller.sources.isEmpty &&
            entries.isEmpty) {
          return _error(context, controller);
        }
        if (entries.isEmpty) return _hint(context, l10n.mcpStatusEmpty);
        return _list(context, entries);
      },
    );
  }

  /// Local entries first, then the server-reported visible sources.
  List<_McpEntry> _entries(McpStatusController? controller) {
    final entries = <_McpEntry>[];
    for (final server in widget.localServers) {
      if (!server.enabled || !server.approved) continue;
      final connected =
          widget.mcpProvider?.connectedServers.contains(server.id) ?? false;
      final reason = widget.mcpProvider?.unavailableServers[server.id];
      final name = server.port == 0
          ? server.host
          : '${server.host}:${server.port}';
      entries.add(
        _McpEntry(
          key: 'local:${server.id}',
          name: name,
          connected: connected,
          local: true,
          failureTitle: connected ? null : 'mcp_server_unavailable',
          failureMessage: connected ? null : reason,
        ),
      );
    }
    if (controller != null) {
      for (final source in controller.visibleSources) {
        entries.add(
          _McpEntry(
            key: 'server:${source.name}',
            name: _displayName(source),
            connected: source.isConnected,
            local: false,
            failureTitle: source.isFailed
                ? (source.error?.code ?? source.status)
                : null,
            failureMessage: source.error?.message,
            failureStatus: source.error?.status,
          ),
        );
      }
    }
    return entries;
  }

  /// The combined, vertically scrollable list.
  Widget _list(BuildContext context, List<_McpEntry> entries) {
    return ListView.separated(
      key: const Key('mcp-status-list'),
      padding: EdgeInsets.all(AiuiTokens.of(context).spacing.small),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (context, index) => _row(context, entries[index]),
    );
  }

  /// "Not connected" / "no servers" hint.
  Widget _hint(BuildContext context, String text) {
    final tokens = AiuiTokens.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(tokens.spacing.small),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: tokens.palette.onSurfaceVariant),
        ),
      ),
    );
  }

  /// Load failure plus a retry action.
  Widget _error(BuildContext context, McpStatusController controller) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            l10n.mcpStatusError,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
          SizedBox(height: tokens.spacing.extraSmall),
          TextButton(
            key: const Key('mcp-status-retry'),
            onPressed: () => unawaited(controller.refresh()),
            child: Text(l10n.mcpStatusRetry),
          ),
        ],
      ),
    );
  }

  /// One entry row: status icon, name, origin badge, optional details action.
  ///
  /// A failed entry with a message is wrapped in a tooltip showing the failure
  /// code and detail, so the reason is visible without opening the dialog.
  Widget _row(BuildContext context, _McpEntry entry) {
    final tokens = AiuiTokens.of(context);
    final l10n = aiuiL10n(context);
    final iconColor = entry.connected
        ? tokens.palette.success
        : Theme.of(context).colorScheme.error;
    final row = Row(
      key: Key('mcp-status-row-${entry.key}'),
      children: <Widget>[
        Icon(
          entry.connected ? Icons.check_circle : Icons.cancel,
          size: 18,
          color: iconColor,
        ),
        SizedBox(width: tokens.spacing.extraSmall),
        Expanded(
          child: Text(
            entry.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        SizedBox(width: tokens.spacing.extraSmall),
        _originBadge(context, entry),
        if (entry.hasDetails)
          IconButton(
            key: Key('mcp-status-details-${entry.key}'),
            tooltip: l10n.mcpStatusDetails,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.info_outline, size: 18),
            onPressed: () => _showDetails(context, entry),
          ),
      ],
    );
    final hint = _failureHint(entry);
    if (hint == null) return row;
    return Tooltip(
      key: Key('mcp-status-hint-${entry.key}'),
      message: hint,
      child: row,
    );
  }

  /// The one-line failure hint for [entry], or `null` when there is none.
  ///
  /// A connected entry never hints; a failure without a message (a local
  /// server that was not discovered) has nothing to add to its title.
  static String? _failureHint(_McpEntry entry) {
    if (entry.connected) return null;
    final message = entry.failureMessage?.trim();
    if (message == null || message.isEmpty) return null;
    final title = entry.failureTitle?.trim();
    final base = title == null || title.isEmpty ? message : '$title: $message';
    final status = entry.failureStatus;
    return status == null ? base : '$base (HTTP $status)';
  }

  /// Tiny tag distinguishing a local setting from a server source.
  Widget _originBadge(BuildContext context, _McpEntry entry) {
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.palette.surfaceVariant.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        entry.local
            ? aiuiL10n(context).mcpOriginLocal
            : aiuiL10n(context).mcpOriginServer,
        style: theme.textTheme.labelSmall?.copyWith(
          color: tokens.palette.onSurfaceVariant,
        ),
      ),
    );
  }

  /// The address without its URL scheme, else the label, else the source id.
  static String _displayName(McpSourceStatus source) {
    final address = source.address?.trim();
    if (address != null && address.isNotEmpty) {
      return address.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*://'), '');
    }
    final label = source.label?.trim();
    if (label != null && label.isNotEmpty) return label;
    return source.name;
  }

  /// Opens the failure detail dialog for [entry].
  Future<void> _showDetails(BuildContext context, _McpEntry entry) =>
      showDialog<void>(
        context: context,
        builder: (dialogContext) {
          final l10n = aiuiL10n(dialogContext);
          final theme = Theme.of(dialogContext);
          return AlertDialog(
            key: const Key('mcp-status-details-dialog'),
            title: Text(l10n.mcpStatusDetailsTitle),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entry.failureTitle ?? '',
                    key: const Key('mcp-status-details-code'),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(entry.failureMessage ?? ''),
                  if (entry.failureStatus != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text('HTTP ${entry.failureStatus}'),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                key: const Key('mcp-status-details-close'),
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.actionClose),
              ),
            ],
          );
        },
      );
}
