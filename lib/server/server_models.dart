/// Typed aiui.services models and the panel snapshot (proposal T1).
///
/// Money is kept as the exact decimal strings the server sends
/// (`balance`/`balance_micro`): a double cannot represent the micro-point
/// amount above 2^53, so parsing never converts it to a floating-point value.
/// The compact [ServerAccountSnapshot] is what the presentation layer renders;
/// [ServerPanel] re-exports it so existing imports keep working.
library;

import 'package:flutter/foundation.dart' show immutable;

/// Classifies a client failure for the panel (unauth vs network vs server).
enum AiuiServerErrorKind {
  /// The API key was rejected or has expired (HTTP 401 / `UNAUTHORIZED`).
  unauthorized,

  /// The exchange failed before a response was available.
  network,

  /// The server answered with an `ok:false` envelope or an HTTP error status.
  server,

  /// The response did not follow the documented envelope or field contract.
  protocol,
}

/// A typed aiui.services client failure.
///
/// [message] is the server-provided explanation (or a generic description for
/// transport/protocol failures); [toString] deliberately omits both the message
/// and the request so a diagnostic cannot leak a credential.
final class AiuiServerException implements Exception {
  /// Creates a failure.
  const AiuiServerException(
    this.code,
    this.message, {
    this.kind = AiuiServerErrorKind.server,
    this.statusCode,
  });

  /// Stable machine-readable failure code (`UNAUTHORIZED`, `network_error`, …).
  final String code;

  /// Human-readable explanation; never contains a credential.
  final String message;

  /// Category used to pick the localized panel message.
  final AiuiServerErrorKind kind;

  /// HTTP status when a response was received.
  final int? statusCode;

  @override
  String toString() => 'AiuiServerException($code, $kind)';
}

/// Discovery data from the unauthenticated `GET /info`.
@immutable
final class ServerInfo {
  /// Creates server information.
  const ServerInfo({
    required this.name,
    this.version,
    required this.apiVersion,
    this.apiVersions = const <String>[],
    this.modes = const <String>[],
    this.supportedAuthAlgorithms = const <String>[],
    this.lowBalanceThresholdMicro,
  });

  /// Server name shown to the user.
  final String name;

  /// Server build version, when published.
  final String? version;

  /// The API version served under `/api/v1`.
  final String apiVersion;

  /// Every supported API version.
  final List<String> apiVersions;

  /// Advertised modes (for example `proxy`).
  final List<String> modes;

  /// Authentication algorithms the server currently accepts.
  final List<String> supportedAuthAlgorithms;

  /// Server-published low-balance threshold in micro-points, when present.
  final int? lowBalanceThresholdMicro;
}

/// Account state and balance from the authenticated `GET /api/v1/account`.
@immutable
final class ServerAccount {
  /// Creates an account summary.
  const ServerAccount({
    required this.accountId,
    required this.status,
    required this.balance,
    required this.balanceMicro,
  });

  /// Server account identifier.
  final String accountId;

  /// Account state (`active`, `suspended`, …).
  final String status;

  /// Balance in points as an exact decimal string.
  final String balance;

  /// Balance in micro-points as an exact integer string.
  final String balanceMicro;
}

/// One append-only ledger entry.
@immutable
final class ServerLedgerEntry {
  /// Creates a ledger entry.
  const ServerLedgerEntry({
    required this.id,
    required this.ledgerSeq,
    required this.kind,
    required this.amountMicro,
    required this.balanceAfterMicro,
    this.createdAt,
    this.serviceId,
  });

  /// Entry identifier.
  final String id;

  /// Per-account application order (newest first when paged).
  final int ledgerSeq;

  /// Entry kind (`charge`, `topup`, …).
  final String kind;

  /// Signed change in micro-points as an exact integer string.
  final String amountMicro;

  /// Balance after applying the entry, in micro-points.
  final String balanceAfterMicro;

  /// Creation time, when the server reported a parseable value.
  final DateTime? createdAt;

  /// Related service identifier, when present.
  final String? serviceId;
}

/// One page of ledger history.
@immutable
final class ServerLedgerPage {
  /// Creates a ledger page.
  const ServerLedgerPage({
    required this.entries,
    this.nextCursor,
    this.hasMore = false,
  });

  /// Entries newest first.
  final List<ServerLedgerEntry> entries;

  /// Opaque cursor for the next page.
  final String? nextCursor;

  /// Whether another page exists.
  final bool hasMore;
}

/// The per-account config from `GET /api/v1/config`.
///
/// [config] is the server's user layer (the writable graph config);
/// [revision] is the CAS token required by a write; [updatedAt] is the
/// server-authoritative last-modified time in ms (absent for an empty layer).
@immutable
final class ServerConfigDocument {
  /// Creates a server config document.
  const ServerConfigDocument({
    required this.config,
    required this.revision,
    this.updatedAt,
  });

  /// The user-layer config (`nodes`, `codices`, `selection`, future keys).
  final Map<String, Object?> config;

  /// The server layer revision (CAS token).
  final String revision;

  /// The server-side last-modified time in ms, or `null` when not reported.
  final int? updatedAt;
}

/// The result of `PUT /api/v1/config`.
///
/// [revision] is the new CAS token and [updatedAt] the server-authoritative
/// write time in ms; the write response carries no config body.
@immutable
final class ServerConfigWrite {
  /// Creates a write result.
  const ServerConfigWrite({required this.revision, this.updatedAt});

  /// The new server layer revision (CAS token).
  final String revision;

  /// The server-side last-modified time in ms, or `null` when not reported.
  final int? updatedAt;
}

/// One operator-defined graph template from `GET /api/v1/graph/templates`.
///
/// Only the [id] and [description] are published; the template's config
/// fragment stays on the server and is applied by
/// `POST /api/v1/graph/templates/{id}/apply`.
@immutable
final class GraphTemplate {
  /// Creates a graph template entry.
  const GraphTemplate({required this.id, required this.description});

  /// Stable template id shown to the user.
  final String id;

  /// Short human-readable description of the preset.
  final String description;
}

/// The result of `POST /api/v1/graph/use_codex`.
///
/// The switch is ephemeral: it changes the live graph sessions' context and
/// never writes `selection.codex_id`. [passContext] reports whether the
/// accumulated conversation was kept; [sessionsSwitched] is the number of live
/// sessions the server switched (`null` when not reported).
@immutable
final class ServerCodexSwitch {
  /// Creates a codex-switch result.
  const ServerCodexSwitch({
    required this.codexId,
    this.description,
    this.passContext = true,
    this.sessionsSwitched,
  });

  /// The codex id the live sessions now use.
  final String codexId;

  /// Short human-readable description of that codex, when published.
  final String? description;

  /// Whether the accumulated conversation was kept.
  final bool passContext;

  /// Number of live sessions switched, when the server reports it.
  final int? sessionsSwitched;
}

/// A structured failure reported for one MCP tool source.
///
/// [code] is the stable machine identifier, [message] the server-provided
/// detail, and [status] the remote HTTP status when the server answered with a
/// non-2xx response (absent otherwise).
@immutable
final class McpSourceError {
  /// Creates an MCP source error.
  const McpSourceError({
    required this.code,
    required this.message,
    this.status,
  });

  /// Stable machine-readable failure code (`MCP_TIMEOUT`, …).
  final String code;

  /// Human-readable failure detail.
  final String message;

  /// Remote HTTP status, when a response was received.
  final int? status;
}

/// One MCP tool source from `GET /api/v1/mcp/status`.
///
/// [status] is one of `connected`, `failed`, `disabled`, `unconfigured` or
/// `unknown`. [address] is the user server URL and is absent for the built-in
/// and Xiaozhi sources; [label] is the display label of those sources.
@immutable
final class McpSourceStatus {
  /// Creates an MCP source status.
  const McpSourceStatus({
    required this.name,
    this.label,
    this.address,
    required this.status,
    this.error,
  });

  /// Stable source id (`internal`, a user server name, `xiaozhi`).
  final String name;

  /// Display label for the non-server sources.
  final String? label;

  /// User MCP server URL, or `null` for the built-in and Xiaozhi sources.
  final String? address;

  /// Connection state reported for the last session.
  final String status;

  /// Failure detail when [status] is `failed`.
  final McpSourceError? error;

  /// Whether the source connected in the recorded session.
  bool get isConnected => status == 'connected';

  /// Whether the source failed in the recorded session.
  bool get isFailed => status == 'failed';

  /// Whether the panel hides this source (`disabled` or `unconfigured`).
  bool get hidden => status == 'disabled' || status == 'unconfigured';
}

/// Metadata for one encrypted file in the account's file store.
@immutable
final class ServerFileInfo {
  /// Creates file metadata.
  const ServerFileInfo({
    required this.key,
    required this.revision,
    required this.size,
    this.updatedAt,
  });

  /// File key (a safe file name).
  final String key;

  /// Stored revision (the SHA-256 of the decoded bytes).
  final String revision;

  /// Decoded byte count.
  final int size;

  /// Server-side last-modified time in ms, when reported.
  final int? updatedAt;
}

/// One file from `GET /api/v1/files/{key}`.
@immutable
final class ServerFileDocument {
  /// Creates a file document.
  const ServerFileDocument({
    required this.key,
    required this.source,
    required this.revision,
    this.updatedAt,
  });

  /// File key.
  final String key;

  /// Standard base64 of the raw file bytes.
  final String source;

  /// Stored revision (the SHA-256 of the decoded bytes).
  final String revision;

  /// Server-side last-modified time in ms, when reported.
  final int? updatedAt;
}

/// Metadata for one raw file in the universal per-account asset store.
///
/// Unlike the encrypted [ServerFileInfo] store, the wire shape is
/// `{name, size, updated}` where [updated] is an ISO-8601 timestamp string.
@immutable
final class ServerAssetInfo {
  /// Creates asset metadata.
  const ServerAssetInfo({required this.name, required this.size, this.updated});

  /// Slash-free asset name (for example `speakers.<id>`).
  final String name;

  /// Stored byte count.
  final int size;

  /// Server-side last-modified ISO-8601 timestamp, when reported.
  final String? updated;

  /// Parses [updated] as a UTC/local [DateTime], or `null` when absent or
  /// unparseable.
  DateTime? get updatedAt {
    final raw = updated;
    return raw == null ? null : DateTime.tryParse(raw);
  }
}

/// One uploaded recording in the account's music file store.
///
/// Unlike [ServerAssetInfo], the file is addressed by its relative POSIX
/// [path] (folders separated by `/`); [updatedAt] is the parsed ISO-8601
/// `updated` value.
@immutable
final class MusicFile {
  /// Creates music file metadata.
  const MusicFile({
    required this.path,
    required this.size,
    this.updatedAt,
  });

  /// Relative POSIX path (e.g. `album/song.mp3`).
  final String path;

  /// Stored byte count.
  final int size;

  /// Server-side last-modified time, when reported and parseable.
  final DateTime? updatedAt;
}

/// One Xiaozhi voice device bound to the current account.
///
/// [mac] is the normalized (`xx:xx:xx:xx:xx:xx`) device address; [clientId] is
/// the server-side client identifier when reported; [lastSeenAt] is the last
/// contact time, or `null` when the device has not contacted the server since
/// binding; [tokensUsed] is the device's total consumed model-token counter
/// (`0` when the server omits it); [multiAccount] is the persisted
/// multi-account sharing flag when the server publishes it; [shared] is `true`
/// when the device is owned by another account and shared with this one.
@immutable
final class XiaozhiDevice {
  /// Creates a bound Xiaozhi device.
  const XiaozhiDevice({
    required this.mac,
    this.clientId,
    this.lastSeenAt,
    this.tokensUsed = 0,
    this.multiAccount,
    this.shared = false,
  });

  /// Normalized device MAC address.
  final String mac;

  /// Server-side client identifier, when reported.
  final String? clientId;

  /// Last contact time, or `null` when never reported.
  final DateTime? lastSeenAt;

  /// Total model tokens consumed by this device (`0` when not reported).
  final int tokensUsed;

  /// The server-published `multi_account` flag, or `null` when the server list
  /// does not include it.
  final bool? multiAccount;

  /// Whether the device is owned by another account and shared with this one.
  final bool shared;
}

/// One shared-device connection attempt from
/// `GET /api/v1/xiaozhi/connect-log`.
///
/// [deviceId] is the normalized device MAC; [checkedAccountIds] are the
/// accounts checked by speaker recognition in routing order; [voices] are the
/// recognized voice ids (`sttTranscript` is the recognized text, when any);
/// [routedAccountId] is the account the attempt was routed to, or `null` when
/// it was dropped; [reason] classifies why an attempt produced no route
/// (`voice_unrecognized`, `wake_word_no_match`, `stt_not_configured`,
/// `no_detection`, `stt_failed`, or `null` when routed); [attemptedAt] is the
/// attempt time when parseable.
@immutable
final class XiaozhiConnectLogEntry {
  /// Creates a connect-log entry.
  const XiaozhiConnectLogEntry({
    required this.deviceId,
    this.checkedAccountIds = const <String>[],
    this.sttTranscript,
    this.voices = const <String>[],
    this.routedAccountId,
    this.reason,
    this.attemptedAt,
  });

  /// Normalized device MAC address.
  final String deviceId;

  /// Account ids checked by speaker recognition, in routing order.
  final List<String> checkedAccountIds;

  /// Recognized speech text, when reported.
  final String? sttTranscript;

  /// Recognized voice ids (`empty` when no voice matched).
  final List<String> voices;

  /// Account id the attempt was routed to, or `null` when dropped.
  final String? routedAccountId;

  /// Why the attempt was not routed (`voice_unrecognized`,
  /// `wake_word_no_match`, `stt_not_configured`, `no_detection`, `stt_failed`),
  /// or `null` when it was routed successfully.
  final String? reason;

  /// Attempt time, or `null` when absent or unparseable.
  final DateTime? attemptedAt;
}

/// The result of `POST /api/v1/xiaozhi/bind`.
///
/// [deviceId] is the service-side device identifier and [mac] the normalized
/// address the server linked to the current account. [shared] is `true` when
/// the bind consumed a share code (a device shared by its primary account).
@immutable
final class XiaozhiBindResult {
  /// Creates a bind result.
  const XiaozhiBindResult({
    required this.deviceId,
    required this.mac,
    this.shared = false,
  });

  /// Service-side device identifier.
  final String deviceId;

  /// Normalized device MAC address.
  final String mac;

  /// Whether the device was added through a share code.
  final bool shared;
}

/// Compact ledger information carried by the panel snapshot.
///
/// [recentSpendMicro] is the absolute sum of the charges on the FIRST page; it
/// is a recent total, not a lifetime statement (the server does not expose a
/// lifetime aggregate here).
@immutable
final class ServerLedgerSummary {
  /// Creates a ledger summary.
  const ServerLedgerSummary({
    required this.entryCount,
    this.latestKind,
    this.latestAmountMicro,
    this.recentSpendMicro,
    this.hasMore = false,
  });

  /// Number of entries in the fetched page.
  final int entryCount;

  /// Kind of the newest entry.
  final String? latestKind;

  /// Signed amount of the newest entry, in micro-points.
  final String? latestAmountMicro;

  /// Absolute sum of the charges on the fetched page, in micro-points.
  final String? recentSpendMicro;

  /// Whether the server reported more pages.
  final bool hasMore;
}

/// Server-owned account data supplied to [ServerPanel].
///
/// The aiui.services client fills the exact string fields ([balanceText],
/// [balanceMicro], [accountStatus], [serverName], [serverVersion], [ledger]).
/// The numeric [balance]/[spend]/[currency] fields remain as a display fallback
/// for embedders that prepared a snapshot before the account client existed;
/// they are never populated from server money.
@immutable
final class ServerAccountSnapshot {
  /// Creates an account snapshot.
  const ServerAccountSnapshot({
    this.balance,
    this.spend,
    this.currency,
    this.balanceText,
    this.balanceMicro,
    this.accountStatus,
    this.serverName,
    this.serverVersion,
    this.ledger,
    this.lowBalanceThresholdMicro,
  });

  /// Legacy numeric balance for prepared/embedding states.
  final num? balance;

  /// Legacy numeric spending for prepared/embedding states.
  final num? spend;

  /// Optional currency label for the legacy numeric values.
  final String? currency;

  /// Exact balance in points as reported by the server.
  final String? balanceText;

  /// Exact balance in micro-points as reported by the server.
  final String? balanceMicro;

  /// Account state from `GET /api/v1/account`.
  final String? accountStatus;

  /// Server name from `GET /info`.
  final String? serverName;

  /// Server version from `GET /info`.
  final String? serverVersion;

  /// Compact first-page ledger summary.
  final ServerLedgerSummary? ledger;

  /// Server-published low-balance threshold in micro-points, when present.
  final int? lowBalanceThresholdMicro;
}

/// Formats an exact micro-point integer string as exact decimal points.
///
/// `1500000` becomes `1.5`, `-400000` becomes `-0.4`; a value that is not an
/// integer string is returned unchanged so an unexpected wire value is visible
/// instead of being silently reinterpreted.
String formatMicroPoints(String micro) {
  final value = BigInt.tryParse(micro.trim());
  if (value == null) return micro;
  final negative = value.isNegative;
  final absolute = value.abs();
  const scale = 1000000;
  final whole = absolute ~/ BigInt.from(scale);
  var fraction = (absolute % BigInt.from(scale)).toString().padLeft(6, '0');
  fraction = fraction.replaceFirst(RegExp(r'0+$'), '');
  final sign = negative ? '-' : '';
  return fraction.isEmpty ? '$sign$whole' : '$sign$whole.$fraction';
}
