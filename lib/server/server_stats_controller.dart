/// Server account state for the `server` panel (proposal T1).
///
/// The controller owns one [AiuiServerClient] built from the resolved origin,
/// the stable API token and the injectable HTTP port. [refresh] loads `/info`,
/// `/account` and the first ledger page and exposes a [ServerAccountSnapshot].
/// Every failure is stored as a typed [AiuiServerException]; it is never thrown
/// from [refresh], so an unreachable server or a rejected key cannot crash the
/// voice page. A controller built without an origin or token performs no I/O and
/// reports that explicitly through [hasOrigin]/[hasToken].
library;

// The public constructor names (`httpClient`, `timeout`) differ from the
// private fields they seed; an initializing formal cannot be used here.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../tools/http_client.dart';
import 'aiui_server_client.dart';
import 'server_models.dart';

/// Loads and holds the aiui.services account data shown by `ServerPanel`.
final class ServerStatsController extends ChangeNotifier {
  /// Creates the controller.
  ///
  /// [origin] is the resolved server origin (debug `server_base_url` or the Web
  /// load origin); [apiToken] is the stable bearer key. Both are required for
  /// any request: a missing value leaves the panel in an explicit placeholder.
  ServerStatsController({
    required this.origin,
    required String? apiToken,
    required HttpClientPort httpClient,
    Duration timeout = aiuiServerRequestTimeout,
    this.ledgerPageSize = aiuiServerLedgerPageSize,
  }) : _httpClient = httpClient,
       _timeout = timeout {
    _token = _normalizeToken(apiToken);
    _client = _buildClient();
  }

  /// The resolved server origin, or `null` when none is available.
  ///
  /// Replaced at runtime through [setOrigin] when the configured server address
  /// changes; [configured] and [refresh] follow the current value.
  Uri? origin;

  /// Requested first-page ledger size.
  final int ledgerPageSize;

  final HttpClientPort _httpClient;
  final Duration _timeout;
  String? _token;
  AiuiServerClient? _client;

  ServerAccountSnapshot? _snapshot;
  AiuiServerException? _error;
  AiuiServerException? _ledgerError;
  bool _loading = false;
  bool _refreshing = false;
  bool _disposed = false;

  /// Incremented when the request target (token or origin) changes.
  ///
  /// A refresh that started with an older target checks it before publishing a
  /// result, so a stale key or origin never overwrites data fetched with the
  /// current one.
  int _tokenEpoch = 0;

  AiuiServerClient? _buildClient() {
    final origin = this.origin;
    final token = _token;
    if (origin == null || token == null) return null;
    return AiuiServerClient(
      origin: origin,
      apiToken: token,
      httpClient: _httpClient,
      timeout: _timeout,
    );
  }

  /// Replaces the bearer token and reloads with it when possible.
  ///
  /// The shell calls this whenever the account session changes: an active
  /// session's API token wins, otherwise the resolved debug secret is used. A
  /// change rebuilds the client, clears the previous snapshot and, when an
  /// origin and token are both available, starts a refresh. An equal token is
  /// a no-op, so the per-frame session notifications do not cause traffic.
  void setApiToken(String? apiToken) {
    final token = _normalizeToken(apiToken);
    if (token == _token) return;
    _token = token;
    _client = _buildClient();
    _tokenEpoch++;
    _refreshing = false;
    _snapshot = null;
    _error = null;
    _ledgerError = null;
    if (_client == null) {
      _loading = false;
      if (!_disposed) notifyListeners();
      return;
    }
    unawaited(refresh());
  }

  static String? _normalizeToken(String? token) {
    final trimmed = token?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// Replaces the server [origin] and reloads against it when possible.
  ///
  /// The shell calls this when the configured server address changes. Like
  /// [setApiToken], a change rebuilds the client, bumps the stale-result guard,
  /// clears the previous snapshot and starts a refresh when both an origin and
  /// a token are available. An equal origin is a no-op so unrelated
  /// configuration changes cause no traffic; `null` disables the controller.
  void setOrigin(Uri? origin) {
    if (origin == this.origin) return;
    this.origin = origin;
    _client = _buildClient();
    _tokenEpoch++;
    _refreshing = false;
    _snapshot = null;
    _error = null;
    _ledgerError = null;
    if (_client == null) {
      _loading = false;
      if (!_disposed) notifyListeners();
      return;
    }
    unawaited(refresh());
  }

  /// Whether a server origin was resolved.
  bool get hasOrigin => origin != null;

  /// Whether a non-empty API token is available.
  bool get hasToken => _token != null;

  /// Whether both an origin and a token are available (requests are possible).
  bool get configured => _client != null;

  /// Latest successfully loaded account snapshot, or `null`.
  ServerAccountSnapshot? get snapshot => _snapshot;

  /// Fatal load failure (account or transport), or `null`.
  ///
  /// A ledger-only failure does not clear the snapshot; it is reported through
  /// [ledgerError] instead.
  AiuiServerException? get error => _error;

  /// Non-fatal ledger failure while the account itself loaded.
  AiuiServerException? get ledgerError => _ledgerError;

  /// Whether a refresh is in flight.
  bool get loading => _loading;

  /// Loads discovery, account and the first ledger page.
  ///
  /// Does nothing when the controller is not [configured] or a refresh is
  /// already running. Never throws: every failure becomes [error] or
  /// [ledgerError]. A stale response arriving after [dispose] is ignored.
  Future<void> refresh() async {
    final client = _client;
    final epoch = _tokenEpoch;
    if (client == null || _refreshing) return;
    _refreshing = true;
    _loading = true;
    _error = null;
    _ledgerError = null;
    if (!_disposed) notifyListeners();
    try {
      // Discovery is supplementary: an /info failure must not hide a valid
      // account. The missing identity is simply absent from the snapshot.
      ServerInfo? info;
      try {
        info = await client.fetchInfo();
      } on AiuiServerException {
        info = null;
      }
      final account = await client.fetchAccount();
      ServerLedgerPage? ledger;
      AiuiServerException? ledgerError;
      try {
        ledger = await client.fetchLedger(limit: ledgerPageSize);
      } on AiuiServerException catch (failure) {
        ledgerError = failure;
      }
      if (_disposed || epoch != _tokenEpoch) return;
      _snapshot = _snapshotOf(info, account, ledger);
      _ledgerError = ledgerError;
      _error = null;
    } on AiuiServerException catch (failure) {
      if (_disposed || epoch != _tokenEpoch) return;
      _snapshot = null;
      _error = failure;
    } on Object {
      if (_disposed || epoch != _tokenEpoch) return;
      _snapshot = null;
      _error = const AiuiServerException(
        'client_error',
        'The server account could not be loaded.',
        kind: AiuiServerErrorKind.server,
      );
    } finally {
      // A token change already reset the flags for the new client; only the
      // still-current refresh may clear them.
      if (epoch == _tokenEpoch) {
        _loading = false;
        _refreshing = false;
      }
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static ServerAccountSnapshot _snapshotOf(
    ServerInfo? info,
    ServerAccount account,
    ServerLedgerPage? ledger,
  ) {
    return ServerAccountSnapshot(
      balanceText: account.balance,
      balanceMicro: account.balanceMicro,
      accountStatus: account.status,
      serverName: info?.name,
      serverVersion: info?.version,
      ledger: ledger == null ? null : _summaryOf(ledger),
      lowBalanceThresholdMicro: info?.lowBalanceThresholdMicro,
    );
  }

  static ServerLedgerSummary _summaryOf(ServerLedgerPage page) {
    final latest = page.entries.isEmpty ? null : page.entries.first;
    return ServerLedgerSummary(
      entryCount: page.entries.length,
      latestKind: latest?.kind,
      latestAmountMicro: latest?.amountMicro,
      recentSpendMicro: _recentSpendMicro(page.entries),
      hasMore: page.hasMore,
    );
  }

  /// Absolute sum of the charges (negative amounts) on one page.
  static String? _recentSpendMicro(List<ServerLedgerEntry> entries) {
    BigInt? total;
    for (final entry in entries) {
      final amount = BigInt.tryParse(entry.amountMicro.trim());
      if (amount == null || !amount.isNegative) continue;
      total = (total ?? BigInt.zero) + amount.abs();
    }
    return total?.toString();
  }
}
