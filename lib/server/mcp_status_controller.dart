/// Lazy MCP source status for the main-workspace panel.
///
/// The controller resolves the account origin and API token at call time, so a
/// server address or token change applies without recreating it. A missing
/// origin or token is not an error: the panel shows its "not connected" hint
/// and no request is made. Failures are stored as a typed error and never
/// thrown to the caller.
library;

// The public callback names differ from the private fields they seed; an
// initializing formal cannot carry the public name.
// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../tools/http_client.dart';
import 'aiui_server_client.dart';
import 'server_models.dart';

/// Loads `GET /api/v1/mcp/status` into the MCP status panel.
final class McpStatusController extends ChangeNotifier {
  /// Creates a controller over the lazily resolved account credentials.
  ///
  /// [resolveOrigin] and [resolveApiToken] are read at refresh time; the token
  /// may come from the account session. It is never logged.
  McpStatusController({
    required Uri? Function() resolveOrigin,
    required String? Function() resolveApiToken,
    required HttpClientPort httpClient,
    this.timeout = aiuiServerRequestTimeout,
  }) : _resolveOrigin = resolveOrigin,
       _resolveApiToken = resolveApiToken,
       _httpClient = httpClient;

  /// Deadline for one HTTP exchange.
  final Duration timeout;

  final Uri? Function() _resolveOrigin;
  final String? Function() _resolveApiToken;
  final HttpClientPort _httpClient;

  List<McpSourceStatus> _sources = const <McpSourceStatus>[];
  AiuiServerException? _error;
  bool _loading = false;
  bool _busy = false;
  bool _disposed = false;

  /// Whether an origin and a non-empty token are currently resolvable.
  bool get configured => _client() != null;

  /// Whether a refresh is in flight.
  bool get loading => _loading;

  /// The last failure, or `null` after a successful refresh.
  AiuiServerException? get error => _error;

  /// Every reported source, including hidden ones; empty before the first load.
  List<McpSourceStatus> get sources => _sources;

  /// Sources the panel renders (drops `disabled` and `unconfigured`).
  List<McpSourceStatus> get visibleSources => <McpSourceStatus>[
    for (final source in _sources)
      if (!source.hidden) source,
  ];

  /// Reloads the status; clears the state when no credentials are available.
  ///
  /// Concurrent calls are ignored. Never throws: failures become [error].
  Future<void> refresh() async {
    if (_disposed || _busy) return;
    final client = _client();
    if (client == null) {
      _sources = const <McpSourceStatus>[];
      _error = null;
      _loading = false;
      if (!_disposed) notifyListeners();
      return;
    }
    _busy = true;
    _loading = true;
    if (!_disposed) notifyListeners();
    try {
      final sources = await client.fetchMcpStatus();
      if (_disposed) return;
      _sources = List<McpSourceStatus>.unmodifiable(sources);
      _error = null;
    } on AiuiServerException catch (failure) {
      if (_disposed) return;
      _error = failure;
    } on Object {
      if (_disposed) return;
      _error = const AiuiServerException(
        'client_error',
        'The MCP status could not be loaded.',
        kind: AiuiServerErrorKind.server,
      );
    } finally {
      _loading = false;
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  AiuiServerClient? _client() {
    final origin = _resolveOrigin();
    final token = _resolveApiToken()?.trim();
    if (origin == null || token == null || token.isEmpty) return null;
    try {
      return AiuiServerClient(
        origin: origin,
        apiToken: token,
        httpClient: _httpClient,
        timeout: timeout,
      );
    } on ArgumentError {
      return null;
    }
  }
}
