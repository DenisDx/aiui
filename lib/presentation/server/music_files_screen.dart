/// The "Uploaded recordings" screen.
///
/// Lists the account's music files from `GET /api/v1/music`, uploads a picked
/// file with `PUT /api/v1/music/{path}` (folder picks keep their relative path)
/// and deletes a recording after confirmation. Without a server origin or API
/// token it shows an explicit notice instead of the list, like the account
/// panels.
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../server/aiui_server_client.dart';
import '../../server/server_models.dart';
import '../../settings/settings_file_picker.dart';
import '../../tools/http_client.dart';
import '../l10n/l10n.dart';
import 'server_connection.dart';

/// List of the account's uploaded recordings.
class MusicFilesScreen extends StatefulWidget {
  /// Creates the screen.
  const MusicFilesScreen({
    super.key,
    required this.origin,
    required this.tokenProvider,
    required this.httpClient,
    this.tokenRefresher,
    this.filePicker,
  });

  /// Resolved server origin, or `null` when no server is configured.
  final Uri? origin;

  /// Current account API token supplier.
  final ServerTokenProvider tokenProvider;

  /// Shared application HTTP transport.
  final HttpClientPort httpClient;

  /// Refreshes an expired API token after an `unauthorized` response.
  final ServerTokenRefresher? tokenRefresher;

  /// Picks local files to upload; `null` disables the upload button.
  final MultiFilePicker? filePicker;

  @override
  State<MusicFilesScreen> createState() => _MusicFilesScreenState();
}

class _MusicFilesScreenState extends State<MusicFilesScreen> {
  List<MusicFile>? _files;
  AiuiServerException? _error;
  String? _deletingName;
  bool _uploading = false;
  int _uploadDone = 0;
  int _uploadTotal = 0;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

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
        _files = null;
        _error = null;
      });
      return;
    }
    final epoch = ++_epoch;
    setState(() {
      _error = null;
    });
    try {
      final files = await xiaozhiRequest<List<MusicFile>>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.fetchMusic(),
      );
      if (!mounted || epoch != _epoch) return;
      setState(() => _files = files);
    } on AiuiServerException catch (error) {
      if (!mounted || epoch != _epoch) return;
      setState(() => _error = error);
    }
  }

  Future<void> _upload() async {
    final picker = widget.filePicker;
    final client = _client;
    if (picker == null || client == null) return;
    final l10n = aiuiL10n(context);
    final directory = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        key: const Key('settings-server-music-select-dialog'),
        title: Text(l10n.serverMusicUpload),
        children: <Widget>[
          SimpleDialogOption(
            key: const Key('settings-server-music-select-files'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.serverMusicSelectFiles),
          ),
          SimpleDialogOption(
            key: const Key('settings-server-music-select-folder'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.serverMusicSelectFolder),
          ),
        ],
      ),
    );
    if (directory == null || !mounted) return;
    final picked = await picker(directory: directory);
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _uploading = true;
      _uploadDone = 0;
      _uploadTotal = picked.length;
    });
    var uploaded = 0;
    var failed = 0;
    String? firstError;
    try {
      for (final file in picked) {
        final path = file.relativePath ?? file.name;
        try {
          await xiaozhiRequest<void>(
            client: client,
            origin: widget.origin,
            tokenRefresher: widget.tokenRefresher,
            httpClient: widget.httpClient,
            request: (client) => client.putMusic(path, file.bytes),
          );
          uploaded++;
        } on AiuiServerException catch (error) {
          failed++;
          if (firstError == null) {
            final failure = describeXiaozhiFailure(l10n, error);
            firstError = '${failure.title}: ${failure.detail}';
          }
        }
        if (mounted) setState(() => _uploadDone++);
      }
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      final summary = failed == 0
          ? l10n.serverMusicUploaded(uploaded)
          : '${l10n.serverMusicUploaded(uploaded)}; $failed '
                '${l10n.stateFailed} — $firstError';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(summary)));
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadDone = 0;
          _uploadTotal = 0;
        });
      }
    }
  }

  Future<void> _delete(MusicFile file) async {
    final l10n = aiuiL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-server-music-delete-dialog'),
        title: Text(l10n.serverMusicDeleteTitle),
        content: Text(file.path),
        actions: <Widget>[
          TextButton(
            key: const Key('settings-server-music-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('settings-server-music-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.serverMusicDeleteAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final client = _client;
    if (client == null) return;
    setState(() => _deletingName = file.path);
    try {
      await xiaozhiRequest<void>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.deleteMusic(file.path),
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
      if (mounted) setState(() => _deletingName = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final clientAvailable = _client != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.serverMusicTitle),
        actions: <Widget>[
          IconButton(
            key: const Key('settings-server-music-refresh'),
            tooltip: l10n.serverDevicesRefresh,
            onPressed: clientAvailable ? () => unawaited(_load()) : null,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: clientAvailable ? _body(context, l10n) : _notice(context, l10n),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n) => Column(
    children: <Widget>[
      Expanded(child: _content(context, l10n)),
      _uploadBar(context, l10n),
    ],
  );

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
                key: const Key('settings-server-music-error'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Text(
                failure.detail,
                key: const Key('settings-server-music-error-detail'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('settings-server-music-retry'),
                onPressed: () => unawaited(_load()),
                child: Text(l10n.accountRetry),
              ),
            ],
          ),
        ),
      );
    }
    final files = _files;
    if (files == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (files.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) => RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            key: const Key('settings-server-music-empty'),
            physics: const AlwaysScrollableScrollPhysics(),
            children: <Widget>[
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(child: Text(l10n.serverMusicEmpty)),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        key: const Key('settings-server-music-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: files.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) =>
            _fileTile(context, l10n, files[index]),
      ),
    );
  }

  Widget _fileTile(
    BuildContext context,
    AppLocalizations l10n,
    MusicFile file,
  ) {
    final deleting = _deletingName == file.path;
    final updatedAt = file.updatedAt;
    final size = _formatFileSize(file.size);
    final subtitle = updatedAt == null
        ? size
        : '$size · ${formatTimestamp(context, updatedAt)}';
    return ListTile(
      key: Key('settings-server-music-${file.path}'),
      title: Text(file.path, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      trailing: deleting
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              key: Key('settings-server-music-delete-${file.path}'),
              tooltip: l10n.serverMusicDeleteAction,
              onPressed: _uploading || _deletingName != null
                  ? null
                  : () => unawaited(_delete(file)),
              icon: const Icon(Icons.delete_outline),
            ),
    );
  }

  Widget _uploadBar(BuildContext context, AppLocalizations l10n) {
    final canUpload =
        widget.filePicker != null && !_uploading && _deletingName == null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('settings-server-music-upload'),
            onPressed: canUpload ? () => unawaited(_upload()) : null,
            icon: _uploading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file),
            label: Text(
              _uploading
                  ? (_uploadTotal > 1
                        ? l10n.serverMusicUploadProgress(
                            _uploadDone,
                            _uploadTotal,
                          )
                        : l10n.accountWorking)
                  : l10n.serverMusicUpload,
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Center(
      key: const Key('settings-server-music-no-server'),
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
}

/// Formats a byte count as a compact KB/MB value.
String _formatFileSize(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / kb).toStringAsFixed(1)} KB';
}
