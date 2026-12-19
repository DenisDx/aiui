/// The "Server" screen: the entry point for server-side features.
///
/// For now it holds exactly the two Xiaozhi device actions required by
/// `proposal_server_tasks.md`: the bound-device list and the authorize dialog.
/// The origin is resolved by the shell; the token is read on demand so the
/// screen always uses the current account session.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../server/server_config_sync.dart';
import '../../tools/http_client.dart';
import '../l10n/l10n.dart';
import 'server_connection.dart';
import 'xiaozhi_authorize_dialog.dart';
import 'xiaozhi_devices_screen.dart';

/// Server-functions menu with the Xiaozhi device actions.
class ServerFunctionsScreen extends StatefulWidget {
  /// Creates the screen.
  ///
  /// [origin] is the resolved server origin; [tokenProvider] supplies the
  /// current bearer token; [httpClient] is the shared transport.
  const ServerFunctionsScreen({
    super.key,
    required this.origin,
    required this.tokenProvider,
    required this.httpClient,
    this.tokenRefresher,
    this.serverConfigSync,
    this.serverConfigContent,
  });

  /// Resolved server origin, or `null` when no server is configured.
  final Uri? origin;

  /// Current account API token supplier.
  final ServerTokenProvider tokenProvider;

  /// Shared application HTTP transport.
  final HttpClientPort httpClient;

  /// Refreshes an expired API token after an `unauthorized` response.
  final ServerTokenRefresher? tokenRefresher;

  /// Syncer used by the "enable recognition" prompt; `null` hides the prompt.
  final ServerConfigSync? serverConfigSync;

  /// Supplies the synced server config content for the recognition check.
  final Map<String, Object?> Function()? serverConfigContent;

  @override
  State<ServerFunctionsScreen> createState() => _ServerFunctionsScreenState();
}

class _ServerFunctionsScreenState extends State<ServerFunctionsScreen> {
  /// Bumped after a successful bind so an open device list refetches.
  final ValueNotifier<int> _devicesRevision = ValueNotifier<int>(0);

  @override
  void dispose() {
    _devicesRevision.dispose();
    super.dispose();
  }

  Future<void> _openDevices() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => XiaozhiDevicesScreen(
        origin: widget.origin,
        tokenProvider: widget.tokenProvider,
        httpClient: widget.httpClient,
        tokenRefresher: widget.tokenRefresher,
        refreshSignal: _devicesRevision,
        serverConfigSync: widget.serverConfigSync,
        serverConfigContent: widget.serverConfigContent,
      ),
    ),
  );

  Future<void> _openAuthorize() => showXiaozhiAuthorizeDialog(
    context,
    origin: widget.origin,
    tokenProvider: widget.tokenProvider,
    httpClient: widget.httpClient,
    tokenRefresher: widget.tokenRefresher,
    onBound: () => _devicesRevision.value += 1,
    serverConfigSync: widget.serverConfigSync,
    serverConfigContent: widget.serverConfigContent,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.menuServer)),
      body: ListView(
        children: <Widget>[
          ListTile(
            key: const Key('server-menu-devices'),
            leading: const Icon(Icons.speaker_outlined),
            title: Text(l10n.serverDevicesTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openDevices,
          ),
          ListTile(
            key: const Key('server-menu-authorize'),
            leading: const Icon(Icons.add_circle_outline),
            title: Text(l10n.serverAuthorizeTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openAuthorize,
          ),
        ],
      ),
    );
  }
}
