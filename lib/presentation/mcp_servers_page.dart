/// MCP server approval and allow-list UI (SPEC §7.6, §7.8, §7.10).
///
/// Every change is written through the one `AppConfig` document; there is no
/// separate approval store. A new or imported server is `unapproved` and is
/// never connected until the user switches approval on. Changing `enabled`,
/// `approved` or `allowed_tools` persists via the editor and becomes effective
/// at the next configuration reload/restart.
library;

import 'dart:convert';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';

/// The MCP server settings screen.
class McpServersScreen extends StatefulWidget {
  /// Creates the screen.
  const McpServersScreen({super.key, required this.appConfig});

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  @override
  State<McpServersScreen> createState() => _McpServersScreenState();
}

class _McpServersScreenState extends State<McpServersScreen> {
  bool _busy = false;

  AppConfigController? get _controller => widget.appConfig.controller;

  @override
  void initState() {
    super.initState();
    _controller?.editor.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller?.editor.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _setValue(String path, String valueText) async {
    final controller = _controller;
    if (controller == null || _busy) return;
    setState(() => _busy = true);
    try {
      await controller.editor.stageOperation(
        AisetOperation(
          kind: AisetOperationKind.set,
          path: path,
          valueText: valueText,
        ),
      );
      final applied = await controller.editor.applyPending();
      if (!mounted) return;
      if (applied.status != AisetApplyStatus.applied) {
        final message = applied.failure?.message ?? '${applied.status}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('The change was not stored: $message')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editAllowedTools(McpServerSettings server, int index) async {
    final names = await showDialog<List<String>>(
      context: context,
      builder: (context) => _AllowedToolsDialog(
        serverId: server.id,
        initial: server.allowedTools,
      ),
    );
    if (names == null) return;
    await _setValue(
      '/tools/mcp/servers/$index/allowed_tools',
      jsonEncode(names),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MCP servers')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (!widget.appConfig.available) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.appConfig.failureMessage ??
                'The configuration is unavailable, so MCP servers cannot be '
                    'edited.',
          ),
        ),
      );
    }
    final servers = widget.appConfig.values.mcpServers;
    if (servers.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No MCP servers are configured. Add one under tools.mcp.servers '
            'in the settings tree, then approve it here.',
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: servers.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final server = servers[index];
        return _ServerTile(
          server: server,
          index: index,
          busy: _busy,
          onEnabled: (value) =>
              _setValue('/tools/mcp/servers/$index/enabled', '$value'),
          onApproved: (value) =>
              _setValue('/tools/mcp/servers/$index/approved', '$value'),
          onEditAllowedTools: () => _editAllowedTools(server, index),
        );
      },
    );
  }
}

class _ServerTile extends StatelessWidget {
  const _ServerTile({
    required this.server,
    required this.index,
    required this.busy,
    required this.onEnabled,
    required this.onApproved,
    required this.onEditAllowedTools,
  });

  final McpServerSettings server;
  final int index;
  final bool busy;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<bool> onApproved;
  final VoidCallback onEditAllowedTools;

  @override
  Widget build(BuildContext context) {
    final scheme = server.tls ? 'https' : 'http';
    final port = server.port == 0 ? '' : ':${server.port}';
    final endpoint = '$scheme://${server.host}$port${server.path}';
    final allowed = server.allowedTools.isEmpty
        ? 'All tools'
        : 'Allowed: ${server.allowedTools.join(', ')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ListTile(
          title: Text(server.id),
          subtitle: Text('$endpoint\n$allowed'),
          isThreeLine: true,
        ),
        SwitchListTile(
          key: Key('mcp-enabled-$index'),
          title: const Text('Use this server'),
          subtitle: const Text(
            'Disabled servers are not connected and their tools are not '
            'offered to the model.',
          ),
          value: server.enabled,
          onChanged: busy ? null : onEnabled,
        ),
        SwitchListTile(
          key: Key('mcp-approved-$index'),
          title: const Text('Approved'),
          subtitle: Text(
            server.approved
                ? 'The user approved this server.'
                : 'Not approved. A new or imported server stays inactive '
                      'until you approve it.',
          ),
          value: server.approved,
          onChanged: busy ? null : onApproved,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OutlinedButton.icon(
            key: Key('mcp-allowed-tools-$index'),
            onPressed: busy ? null : onEditAllowedTools,
            icon: const Icon(Icons.list_alt),
            label: const Text('Edit allowed tools…'),
          ),
        ),
      ],
    );
  }
}

class _AllowedToolsDialog extends StatefulWidget {
  const _AllowedToolsDialog({required this.serverId, required this.initial});

  final String serverId;
  final List<String> initial;

  @override
  State<_AllowedToolsDialog> createState() => _AllowedToolsDialogState();
}

class _AllowedToolsDialogState extends State<_AllowedToolsDialog> {
  late final TextEditingController _input = TextEditingController(
    text: widget.initial.join(', '),
  );

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Allowed tools — ${widget.serverId}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Comma- or newline-separated remote tool names. An empty list '
            'loads every tool the server exposes.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('mcp-allowed-tools-input'),
            controller: _input,
            minLines: 2,
            maxLines: 6,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('mcp-allowed-tools-save'),
          onPressed: () {
            final value = _input.text
                .split(RegExp(r'[,\n]'))
                .map((entry) => entry.trim())
                .where((entry) => entry.isNotEmpty)
                .toList();
            Navigator.of(context).pop(value);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
