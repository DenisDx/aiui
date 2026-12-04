/// JSON-RPC framing for the MCP Streamable HTTP transport.
///
/// Research reference: MCP specification 2025-06-18, transports and lifecycle.
/// Every client message is one HTTP POST; the response is either a single JSON
/// object (`application/json`) or an SSE stream (`text/event-stream`) whose
/// `data:` events carry JSON-RPC messages. This file contains only the
/// transport-neutral framing and the explicit, secret-free failures.
library;

import 'dart:convert';

import '../http_client.dart';

/// Protocol constants used by the client.
abstract final class McpProtocol {
  /// JSON-RPC version string.
  static const String jsonRpcVersion = '2.0';

  /// Latest protocol version this client proposes during initialization.
  static const String latestVersion = '2025-06-18';

  /// Protocol versions this client accepts from a server.
  ///
  /// The client proposes [latestVersion]; a server may answer with another
  /// version it supports. A version outside this set is rejected explicitly
  /// (the specification recommends disconnecting instead of guessing).
  static const Set<String> supportedVersions = <String>{
    '2025-06-18',
    '2025-03-26',
    '2024-11-05',
  };
}

/// Base of MCP client failures.
///
/// Messages are deliberately generic and never include credentials, request
/// headers or raw response bodies (SPEC 13).
sealed class McpException implements Exception {
  /// Creates a failure.
  const McpException(this.message);

  /// Secret-free description.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// A transport-level failure (timeout, connection error, abort).
final class McpTransportException extends McpException {
  /// Creates a transport failure.
  const McpTransportException(super.message);
}

/// The server response violates the expected JSON-RPC/MCP shape.
final class McpProtocolException extends McpException {
  /// Creates a protocol failure.
  const McpProtocolException(super.message);
}

/// A non-success HTTP status from the MCP endpoint.
final class McpHttpException extends McpException {
  /// Creates an HTTP failure.
  const McpHttpException(this.statusCode, super.message);

  /// HTTP status code.
  final int statusCode;
}

/// The server rejected the `Mcp-Session-Id`; a new session must be created.
final class McpSessionExpiredException extends McpException {
  /// Creates a session-expiry marker.
  const McpSessionExpiredException()
    : super('the MCP session expired; re-initialization is required');
}

/// A side-effecting request may or may not have reached the server.
///
/// Raised when a session-bearing `execute`/`task` call receives a `404` from
/// the server. The request is never replayed automatically: the specification
/// forbids a blind retry of a non-idempotent operation, and a second attempt
/// could duplicate the side effect. The model (or user) must decide whether to
/// retry deliberately (R4C-01, SPEC 7.10).
final class McpUncertainOutcomeException extends McpException {
  /// Creates an uncertain-outcome marker.
  const McpUncertainOutcomeException()
    : super(
        'the MCP session expired while a side-effecting call was in flight; '
        'the server may have executed it, so the call was not retried '
        'automatically and its outcome is uncertain',
      );
}

/// The server returned a malformed `tools/call` result.
///
/// Covers a non-object `structuredContent`, structured content that violates
/// the tool's declared `outputSchema`, and known content variants with required
/// fields missing (R4C-06).
final class McpInvalidResultException extends McpException {
  /// Creates an invalid-result marker.
  const McpInvalidResultException(super.message);
}

/// A server could not be added: malformed declarations, collisions, or an
/// unusable configuration.
final class McpDiscoveryException extends McpException {
  /// Creates a discovery failure.
  const McpDiscoveryException(super.message);
}

/// Parses the `data:` payload of every SSE event in [body].
///
/// Comments (`:`), `event:`, `id:` and `retry:` fields are ignored; multiple
/// `data:` lines of one event are joined with newlines as the SSE standard
/// requires. An event without a trailing blank line is still returned because
/// the whole HTTP body has been received by the transport.
List<String> parseSseDataEvents(String body) {
  final accumulator = SseDataAccumulator();
  final events = accumulator.add(body);
  events.addAll(accumulator.close());
  return events;
}

/// Incrementally parses SSE `data:` events from streamed response chunks.
///
/// Line endings may be LF, CRLF or a bare CR, and a boundary may fall anywhere,
/// including between the CR and LF of one CRLF pair (N4C-03). [add] returns
/// only the data payloads of events that have been terminated by a blank line;
/// [close] flushes a final event that lacks the trailing blank line (allowed
/// because the HTTP exchange ended).
final class SseDataAccumulator {
  final StringBuffer _line = StringBuffer();
  final List<String> _data = <String>[];

  /// Whether the previous character ended a line with a bare CR; a directly
  /// following LF belongs to the same CRLF terminator.
  bool _pendingCr = false;

  /// Consumes [chunk] and returns the payloads of completed events.
  List<String> add(String chunk) {
    final events = <String>[];
    for (var index = 0; index < chunk.length; index++) {
      final char = chunk[index];
      if (_pendingCr) {
        _pendingCr = false;
        if (char == '\n') continue;
      }
      if (char == '\r') {
        _pendingCr = true;
        _terminateLine(events);
      } else if (char == '\n') {
        _terminateLine(events);
      } else {
        _line.write(char);
      }
    }
    return events;
  }

  /// Flushes a final event that has no terminating blank line.
  List<String> close() {
    final events = <String>[];
    _pendingCr = false;
    if (_line.isNotEmpty) _terminateLine(events);
    if (_data.isNotEmpty) {
      events.add(_data.join('\n'));
      _data.clear();
    }
    return events;
  }

  void _terminateLine(List<String> events) {
    final line = _line.toString();
    _line.clear();
    if (line.isEmpty) {
      if (_data.isNotEmpty) {
        events.add(_data.join('\n'));
        _data.clear();
      }
      return;
    }
    _consumeLine(line);
  }

  void _consumeLine(String line) {
    if (line.startsWith(':')) return;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'data') _data.add(value);
  }
}

/// Decodes one JSON-RPC message from an SSE `data:` payload.
Map<String, Object?> decodeJsonRpcMessage(String source) =>
    _message(_decodeJson(source));

/// Decodes one SSE `data:` payload that may carry a single message or an array.
List<Map<String, Object?>> decodeJsonRpcData(String source) {
  final decoded = _decodeJson(source);
  final items = decoded is List ? decoded : <Object?>[decoded];
  return <Map<String, Object?>>[for (final item in items) _message(item)];
}

/// Decodes all JSON-RPC messages in a completed HTTP response.
///
/// Supports both `application/json` (one object or an array) and
/// `text/event-stream` (one or more `data:` events). A missing content type is
/// sniffed for a leading SSE `data:` line because some servers mislabel
/// streams; everything is still parsed as JSON before use.
List<Map<String, Object?>> decodeJsonRpcMessages(
  HttpTransportResponse response,
) {
  final body = response.body;
  if (body.trim().isEmpty) return const <Map<String, Object?>>[];

  final decoded = <Object?>[];
  if (response.contentType == 'text/event-stream') {
    for (final data in parseSseDataEvents(body)) {
      decoded.add(_decodeJson(data));
    }
  } else if (response.contentType == null && _looksLikeSse(body)) {
    for (final data in parseSseDataEvents(body)) {
      decoded.add(_decodeJson(data));
    }
  } else {
    final single = _decodeJson(body);
    if (single is List) {
      decoded.addAll(single);
    } else {
      decoded.add(single);
    }
  }

  final messages = <Map<String, Object?>>[];
  for (final item in decoded) {
    if (item is List) {
      for (final nested in item) {
        messages.add(_message(nested));
      }
    } else {
      messages.add(_message(item));
    }
  }
  return messages;
}

bool _looksLikeSse(String body) {
  for (final line in body.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    return trimmed.startsWith('data:') || trimmed.startsWith('event:');
  }
  return false;
}

Object? _decodeJson(String source) {
  try {
    return _toPlainJson(jsonDecode(source));
  } on FormatException {
    throw const McpProtocolException(
      'the MCP server response is not valid JSON',
    );
  }
}

Map<String, Object?> _message(Object? value) {
  if (value is! Map) {
    throw const McpProtocolException(
      'the MCP server response is not a JSON-RPC message',
    );
  }
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    if (entry.key is! String) {
      throw const McpProtocolException(
        'the MCP server response has a non-string key',
      );
    }
    result[entry.key as String] = entry.value;
  }
  return result;
}

/// Recursively copies decoded JSON into `Map<String, Object?>`/`List` form.
Object? _toPlainJson(Object? value) {
  if (value is Map) {
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw const McpProtocolException(
          'the MCP server response has a non-string key',
        );
      }
      result[entry.key as String] = _toPlainJson(entry.value);
    }
    return result;
  }
  if (value is List) {
    return <Object?>[for (final item in value) _toPlainJson(item)];
  }
  return value;
}
