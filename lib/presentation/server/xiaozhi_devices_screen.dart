/// The "Connected Xiaozhi devices" screen.
///
/// Loads `GET /api/v1/xiaozhi/devices`, shows MAC, last-seen time and the
/// per-device token count, and removes a binding after confirmation. Without a
/// server origin or API token it shows an explicit notice instead of the list,
/// like the account panels.
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../server/aiui_server_client.dart';
import '../../server/server_config_sync.dart';
import '../../server/server_models.dart';
import '../../tools/http_client.dart';
import '../l10n/l10n.dart';
import 'server_connection.dart';
import 'voice_recognition_prompt.dart';

/// List of the account's bound Xiaozhi devices.
class XiaozhiDevicesScreen extends StatefulWidget {
  /// Creates the screen.
  ///
  /// [refreshSignal] is bumped by the server-functions screen after a bind, so
  /// an open list refetches without user action.
  const XiaozhiDevicesScreen({
    super.key,
    required this.origin,
    required this.tokenProvider,
    required this.httpClient,
    required this.tokenRefresher,
    this.refreshSignal,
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

  /// Optional notification source for external refreshes.
  final Listenable? refreshSignal;

  /// Syncer used by the "enable recognition" prompt; `null` hides the prompt.
  final ServerConfigSync? serverConfigSync;

  /// Supplies the synced server config content for the recognition check.
  final Map<String, Object?> Function()? serverConfigContent;

  @override
  State<XiaozhiDevicesScreen> createState() => _XiaozhiDevicesScreenState();
}

class _XiaozhiDevicesScreenState extends State<XiaozhiDevicesScreen> {
  List<XiaozhiDevice>? _devices;
  AiuiServerException? _error;
  String? _removingMac;
  String? _sharingMac;
  int _epoch = 0;

  // Persisted multi-account flags from the device list when the server
  // publishes `multi_account`; absent (`null`) entries fall back to the last
  // `setMultiAccount` result for this session, reset when the screen is
  // recreated.
  final Set<String> _multiAccountMacs = <String>{};
  final Set<String> _multiAccountBusy = <String>{};

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_onExternalRefresh);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(XiaozhiDevicesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.refreshSignal, widget.refreshSignal)) return;
    oldWidget.refreshSignal?.removeListener(_onExternalRefresh);
    widget.refreshSignal?.addListener(_onExternalRefresh);
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_onExternalRefresh);
    super.dispose();
  }

  void _onExternalRefresh() => unawaited(_load());

  AiuiServerClient? get _client => resolveXiaozhiServerClient(
    origin: widget.origin,
    tokenProvider: widget.tokenProvider,
    httpClient: widget.httpClient,
  );

  Future<void> _load() async {
    final client = _client;
    if (client == null) {
      if (!mounted) return;
      setState(() {
        _devices = null;
        _error = null;
      });
      return;
    }
    final epoch = ++_epoch;
    setState(() {
      _error = null;
    });
    try {
      final devices = await xiaozhiRequest<List<XiaozhiDevice>>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.fetchDevices(),
      );
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _devices = devices;
        for (final device in devices) {
          switch (device.multiAccount) {
            case true:
              _multiAccountMacs.add(device.mac);
            case false:
              _multiAccountMacs.remove(device.mac);
            case null:
              break;
          }
        }
      });
    } on AiuiServerException catch (error) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _error = error;
      });
    }
  }

  Future<void> _remove(XiaozhiDevice device) async {
    final l10n = aiuiL10n(context);
    final detach = device.shared;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: Key(detach ? 'xiaozhi-detach-dialog' : 'xiaozhi-remove-dialog'),
        title: Text(
          detach ? l10n.serverDeviceDetachTitle : l10n.serverDeviceRemoveTitle,
        ),
        content: Text(
          detach
              ? l10n.serverDeviceDetachConfirm
              : l10n.serverDeviceRemoveConfirm(device.mac),
        ),
        actions: <Widget>[
          TextButton(
            key: Key(
              detach ? 'xiaozhi-detach-cancel' : 'xiaozhi-remove-cancel',
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: Key(
              detach ? 'xiaozhi-detach-confirm' : 'xiaozhi-remove-confirm',
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              detach
                  ? l10n.serverDeviceDetachAction
                  : l10n.serverDeviceRemoveAction,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final client = _client;
    if (client == null) return;
    setState(() => _removingMac = device.mac);
    try {
      await xiaozhiRequest<void>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.removeDevice(device.mac),
      );
      if (!mounted) return;
      await _load();
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      final failure = describeXiaozhiFailure(l10n, error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${failure.title}: ${failure.detail}')),
      );
    } finally {
      if (mounted) setState(() => _removingMac = null);
    }
  }

  /// Prompts to configure recognition when it is off (at most once per session).
  Future<void> _maybePromptShareRecognition() =>
      maybeShowShareRecognitionPrompt(
        context,
        serverConfigContent: widget.serverConfigContent,
        serverConfigSync: widget.serverConfigSync,
      );

  /// Creates a share code for [device] and shows it in a dialog.
  Future<void> _share(XiaozhiDevice device) async {
    await _maybePromptShareRecognition();
    if (!mounted) return;
    final client = _client;
    if (client == null) return;
    setState(() => _sharingMac = device.mac);
    String? code;
    try {
      code = await xiaozhiRequest<String>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.shareDevice(device.mac),
      );
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      final l10n = aiuiL10n(context);
      final failure = describeXiaozhiFailure(l10n, error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${failure.title}: ${failure.detail}')),
      );
    } finally {
      if (mounted) setState(() => _sharingMac = null);
    }
    if (!mounted || code == null) return;
    await _showShareCode(code);
  }

  Future<void> _showShareCode(String code) {
    final l10n = aiuiL10n(context);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('xiaozhi-share-dialog'),
        title: Text(l10n.serverDeviceShareTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(l10n.serverDeviceShareBody),
            const SizedBox(height: 16),
            Text(
              code,
              key: const Key('xiaozhi-share-code'),
              style: Theme.of(dialogContext).textTheme.headlineMedium
                  ?.copyWith(letterSpacing: 4),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('xiaozhi-share-close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionClose),
          ),
        ],
      ),
    );
  }

  Future<void> _setMultiAccount(XiaozhiDevice device, bool enabled) async {
    if (_multiAccountBusy.contains(device.mac)) return;
    final client = _client;
    if (client == null) return;
    setState(() => _multiAccountBusy.add(device.mac));
    try {
      final value = await xiaozhiRequest<bool>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.setMultiAccount(device.mac, enabled),
      );
      if (!mounted) return;
      setState(() {
        if (value) {
          _multiAccountMacs.add(device.mac);
        } else {
          _multiAccountMacs.remove(device.mac);
        }
      });
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      final l10n = aiuiL10n(context);
      final failure = describeXiaozhiFailure(l10n, error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${failure.title}: ${failure.detail}')),
      );
    } finally {
      if (mounted) setState(() => _multiAccountBusy.remove(device.mac));
    }
  }

  Future<void> _showConnectLog() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => _ConnectLogDialog(
        origin: widget.origin,
        tokenProvider: widget.tokenProvider,
        httpClient: widget.httpClient,
        tokenRefresher: widget.tokenRefresher,
      ),
    );
  }

  /// Copies [mac] to the clipboard and confirms it with a snackbar.
  Future<void> _copyMac(String mac) async {
    await Clipboard.setData(ClipboardData(text: mac));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(aiuiL10n(context).accountCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final clientAvailable = _client != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.serverDevicesTitle),
        actions: <Widget>[
          IconButton(
            key: const Key('xiaozhi-devices-refresh'),
            tooltip: l10n.serverDevicesRefresh,
            onPressed: clientAvailable ? () => unawaited(_load()) : null,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: clientAvailable ? _body(context, l10n) : _notice(context, l10n),
    );
  }

  Widget _notice(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Center(
      key: const Key('xiaozhi-devices-no-server'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.serverDevicesNoServerTitle,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.serverDevicesNoServerHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n) {
    return Column(
      children: <Widget>[
        Expanded(child: _bodyContent(context, l10n)),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('xiaozhi-devices-connect-log'),
              onPressed: () => unawaited(_showConnectLog()),
              icon: const Icon(Icons.receipt_long),
              label: Text(l10n.serverDevicesConnectLog),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bodyContent(BuildContext context, AppLocalizations l10n) {
    final error = _error;
    if (error != null) {
      final failure = describeXiaozhiFailure(l10n, error);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                failure.title,
                key: const Key('xiaozhi-devices-error'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Text(
                failure.detail,
                key: const Key('xiaozhi-devices-error-detail'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('xiaozhi-devices-retry'),
                onPressed: () => unawaited(_load()),
                child: Text(l10n.accountRetry),
              ),
            ],
          ),
        ),
      );
    }
    final devices = _devices;
    if (devices == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (devices.isEmpty) {
      return Center(
        key: const Key('xiaozhi-devices-empty'),
        child: Text(l10n.serverDevicesEmpty),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        key: const Key('xiaozhi-devices-list'),
        itemCount: devices.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final device = devices[index];
          final removing = _removingMac == device.mac;
          final sharing = _sharingMac == device.mac;
          final multiAccount = _multiAccountMacs.contains(device.mac);
          final multiAccountBusy = _multiAccountBusy.contains(device.mac);
          final actionBusy = _removingMac != null || _sharingMac != null;
          final lastSeen = device.lastSeenAt == null
              ? l10n.serverDevicesNever
              : formatTimestamp(context, device.lastSeenAt!);
          return ListTile(
            key: Key('xiaozhi-device-${device.mac}'),
            isThreeLine: true,
            title: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    device.mac,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (device.shared)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Chip(
                      key: Key('xiaozhi-device-shared-${device.mac}'),
                      label: Text(l10n.serverDeviceSharedBadge),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.zero,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                IconButton(
                  key: Key('xiaozhi-device-copy-${device.mac}'),
                  tooltip: l10n.accountCopy,
                  onPressed: () => unawaited(_copyMac(device.mac)),
                  icon: const Icon(Icons.copy, size: 16),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(l10n.serverDevicesLastSeen(lastSeen)),
                Text(
                  '${l10n.serverDeviceTokens}: ${device.tokensUsed}',
                  key: Key('xiaozhi-device-tokens-${device.mac}'),
                ),
                if (device.shared)
                  Text(
                    l10n.serverDeviceSharedHint,
                    key: Key('xiaozhi-device-shared-hint-${device.mac}'),
                  ),
                if (!device.shared)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Checkbox(
                        key: Key('xiaozhi-device-multi-account-${device.mac}'),
                        value: multiAccount,
                        onChanged: multiAccountBusy || actionBusy
                            ? null
                            : (value) => unawaited(
                                _setMultiAccount(device, value ?? false),
                              ),
                      ),
                      Text(l10n.serverDeviceMultiAccount),
                    ],
                  ),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (!device.shared) ...<Widget>[
                  if (sharing)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    IconButton(
                      key: Key('xiaozhi-device-share-${device.mac}'),
                      tooltip: l10n.serverDeviceShareAction,
                      onPressed: actionBusy || multiAccountBusy
                          ? null
                          : () => unawaited(_share(device)),
                      icon: const Icon(Icons.share_outlined),
                    ),
                  if (removing)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    IconButton(
                      key: Key('xiaozhi-device-remove-${device.mac}'),
                      tooltip: l10n.serverDeviceRemoveAction,
                      onPressed: actionBusy || multiAccountBusy
                          ? null
                          : () => unawaited(_remove(device)),
                      icon: const Icon(Icons.delete_outline),
                    ),
                ] else if (removing)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  IconButton(
                    key: Key('xiaozhi-device-detach-${device.mac}'),
                    tooltip: l10n.serverDeviceDetachAction,
                    onPressed: actionBusy
                        ? null
                        : () => unawaited(_remove(device)),
                    icon: const Icon(Icons.link_off),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Dialog listing the recent shared-device connection attempts.
class _ConnectLogDialog extends StatefulWidget {
  const _ConnectLogDialog({
    required this.origin,
    required this.tokenProvider,
    required this.httpClient,
    required this.tokenRefresher,
  });

  final Uri? origin;
  final ServerTokenProvider tokenProvider;
  final HttpClientPort httpClient;
  final ServerTokenRefresher? tokenRefresher;

  @override
  State<_ConnectLogDialog> createState() => _ConnectLogDialogState();
}

class _ConnectLogDialogState extends State<_ConnectLogDialog> {
  List<XiaozhiConnectLogEntry>? _entries;
  AiuiServerException? _error;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final client = resolveXiaozhiServerClient(
      origin: widget.origin,
      tokenProvider: widget.tokenProvider,
      httpClient: widget.httpClient,
    );
    if (client == null) {
      if (!mounted) return;
      setState(() {
        _entries = null;
        _error = const AiuiServerException(
          'UNAUTHORIZED',
          'The server is not connected.',
          kind: AiuiServerErrorKind.unauthorized,
        );
      });
      return;
    }
    final epoch = ++_epoch;
    setState(() {
      _entries = null;
      _error = null;
    });
    try {
      final entries = await xiaozhiRequest<List<XiaozhiConnectLogEntry>>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.fetchConnectLog(),
      );
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _entries = entries;
      });
    } on AiuiServerException catch (error) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return AlertDialog(
      key: const Key('xiaozhi-connect-log-dialog'),
      title: Text(l10n.serverConnectLogTitle),
      content: SizedBox(
        width: MediaQuery.sizeOf(context).width * 0.8,
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: _content(context, l10n),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('xiaozhi-connect-log-refresh'),
          onPressed: () => unawaited(_load()),
          child: Text(l10n.serverDevicesRefresh),
        ),
        TextButton(
          key: const Key('xiaozhi-connect-log-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionClose),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, AppLocalizations l10n) {
    final error = _error;
    if (error != null) {
      final failure = describeXiaozhiFailure(l10n, error);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                failure.title,
                key: const Key('xiaozhi-connect-log-error'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Text(
                failure.detail,
                key: const Key('xiaozhi-connect-log-error-detail'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('xiaozhi-connect-log-retry'),
                onPressed: () => unawaited(_load()),
                child: Text(l10n.accountRetry),
              ),
            ],
          ),
        ),
      );
    }
    final entries = _entries;
    if (entries == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (entries.isEmpty) {
      return Center(
        key: const Key('xiaozhi-connect-log-empty'),
        child: Text(l10n.serverConnectLogEmpty, textAlign: TextAlign.center),
      );
    }
    return ListView.separated(
      key: const Key('xiaozhi-connect-log-list'),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) =>
          _entry(context, l10n, entries[index]),
    );
  }

  Widget _entry(
    BuildContext context,
    AppLocalizations l10n,
    XiaozhiConnectLogEntry entry,
  ) {
    final theme = Theme.of(context);
    final attemptedAt = entry.attemptedAt;
    final voices = entry.voices.isEmpty
        ? switch (entry.reason) {
            null => l10n.serverConnectLogWakeWordRecognized,
            'voice_unrecognized' => l10n.serverConnectLogNoVoices,
            'wake_word_no_match' => l10n.serverConnectLogWakeWordNoMatch,
            'stt_not_configured' ||
            'no_detection' => l10n.serverConnectLogDetectionDisabled,
            'stt_failed' => l10n.serverConnectLogSttFailed,
            _ => l10n.serverConnectLogNoVoices,
          }
        : '${l10n.serverConnectLogVoiceRecognized}: ${entry.voices.join(', ')}';
    final transcript = entry.sttTranscript;
    final routedAccountId = entry.routedAccountId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  entry.deviceId,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (attemptedAt != null)
                Text(
                  formatTimestamp(context, attemptedAt),
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            voices,
            key: Key('xiaozhi-connect-log-voices-${entry.deviceId}'),
          ),
          if (transcript != null)
            Text(
              '${l10n.serverConnectLogTranscript}: $transcript',
              key: Key('xiaozhi-connect-log-transcript-${entry.deviceId}'),
            ),
          Text(
            routedAccountId != null
                ? l10n.serverConnectLogRouted(routedAccountId)
                : l10n.serverConnectLogDropped,
            key: Key('xiaozhi-connect-log-routed-${entry.deviceId}'),
          ),
          if (entry.checkedAccountIds.isNotEmpty)
            Text(
              '${l10n.serverConnectLogCheckedAccounts}: '
              '${entry.checkedAccountIds.join(', ')}',
              key: Key('xiaozhi-connect-log-checked-${entry.deviceId}'),
            ),
        ],
      ),
    );
  }
}
