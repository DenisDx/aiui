/// Injectable HTTP client port for the built-in network tools.
///
/// The port keeps the tools testable and Web-compatible without hosted
/// dependencies: the native/test implementation uses `dart:io`, the Web
/// implementation uses `dart:js_interop` `fetch`. The conditional factory
/// selects the implementation at compile time, so neither `dart:io` nor the
/// browser API enters the wrong build.
///
/// **Security.** Request headers can carry the Brave subscription token. The
/// port never logs or embeds headers in an exception; callers must not either
/// (SPEC 13). Implementations must not forward those headers across origins:
/// automatic redirects that could carry the credential to another origin are
/// disabled or constrained by the implementation.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'http_client_stub.dart'
    if (dart.library.io) 'http_client_io.dart'
    if (dart.library.js_interop) 'http_client_web.dart'
    as platform;

/// Default raw-response byte cap of one HTTP exchange (4 MiB).
///
/// The transport counts decoded body bytes while reading and aborts the
/// exchange when the cap is exceeded, so a misbehaving or hostile endpoint
/// cannot exhaust memory before a tool-level size check runs. Callers may pass
/// a smaller cap per request (the MCP server configuration exposes one).
const int defaultMaxResponseBytes = 4 * 1024 * 1024;

/// Receives decoded response text as it arrives.
///
/// [contentType] is the response media type without parameters, or `null` when
/// the server omitted it. Return `true` when the caller has all the data it
/// needs; the transport then stops reading and aborts the exchange. The bytes
/// already read are returned in [HttpTransportResponse.body].
typedef HttpStreamConsumer = bool Function(String chunk, String? contentType);

/// One HTTP request sent by a tool.
final class HttpTransportRequest {
  /// Creates a request.
  ///
  /// Provide at most one of [body] (text, encoded as UTF-8) or [bodyBytes]
  /// (raw bytes).
  const HttpTransportRequest({
    required this.method,
    required this.url,
    this.headers = const <String, String>{},
    this.body,
    this.bodyBytes,
  }) : assert(
         body == null || bodyBytes == null,
         'specify either body or bodyBytes, not both',
       );

  /// HTTP method, for example `GET`.
  final String method;

  /// Absolute target URL.
  final Uri url;

  /// Request headers, including credentials. Never log these.
  final Map<String, String> headers;

  /// Optional text request body.
  final String? body;

  /// Optional raw request body, for binary endpoints.
  final Uint8List? bodyBytes;
}

/// One HTTP response returned to a tool.
final class HttpTransportResponse {
  /// Creates a response.
  const HttpTransportResponse({
    required this.statusCode,
    this.headers = const <String, String>{},
    this.body = '',
    this.bodyBytes,
  });

  /// HTTP status code.
  final int statusCode;

  /// Response headers.
  final Map<String, String> headers;

  /// Response body decoded as UTF-8 (malformed sequences replaced).
  final String body;

  /// Exact response bytes when the transport retained them.
  final Uint8List? bodyBytes;

  /// Exact response bytes, falling back to the UTF-8 encoding of [body] for
  /// transports (and tests) that only provide the decoded text.
  Uint8List get bytes => bodyBytes ?? Uint8List.fromList(utf8.encode(body));

  /// Case-insensitive header lookup; `null` when absent.
  String? headerValue(String name) {
    final wanted = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  /// `Content-Type` without parameters, lower-cased; `null` when absent.
  ///
  /// MCP Streamable HTTP uses it to distinguish a single JSON response from an
  /// SSE stream (`text/event-stream`).
  String? get contentType {
    final raw = headerValue('content-type');
    if (raw == null) return null;
    final separator = raw.indexOf(';');
    final mediaType = (separator < 0 ? raw : raw.substring(0, separator))
        .trim()
        .toLowerCase();
    return mediaType.isEmpty ? null : mediaType;
  }
}

/// A transport-level HTTP failure.
///
/// The message is deliberately generic: a request URL or headers may contain
/// query text or credentials and must not leak into a tool result or log.
final class HttpTransportException implements Exception {
  /// Creates a transport failure.
  const HttpTransportException(this.message);

  /// Generic, secret-free description.
  final String message;

  @override
  String toString() => 'HTTP transport error: $message';
}

/// Sends HTTP requests for the built-in tools.
abstract interface class HttpClientPort {
  /// Sends [request] and returns the complete response.
  ///
  /// [timeout] bounds the whole exchange. Implementations should abort the
  /// request where the platform supports it. Transport failures are reported as
  /// [HttpTransportException]; an HTTP error status is a normal response and is
  /// interpreted by the caller. The body is capped at [maxResponseBytes].
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  /// Sends [request] and streams decoded response text to [onChunk].
  ///
  /// The response status and headers become available through the returned
  /// [HttpTransportResponse]; [HttpTransportResponse.body] contains every byte
  /// read, including the part read before [onChunk] asked to stop.
  ///
  /// The transport MUST reject a response larger than [maxResponseBytes] with
  /// an [HttpTransportException] while reading, not after buffering the whole
  /// body, and MUST abort the exchange when [onChunk] returns `true` (for
  /// example when a Streamable HTTP SSE stream already carried the matching
  /// JSON-RPC response and the server keeps it open). [timeout] bounds the whole
  /// exchange.
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  });
}

/// Creates the platform HTTP client (native `dart:io`, Web `fetch`).
HttpClientPort createPlatformHttpClient() =>
    platform.createPlatformHttpClient();

/// HTTP client for a build where no network backend is selected.
///
/// Construction never fails; a request fails explicitly at send time. A build
/// that only registers the memory tools therefore starts without touching the
/// platform HTTP backend (N4B-03), and an accidental Brave call fails with a
/// clear, secret-free transport error instead of a startup crash.
final class UnavailableHttpClient implements HttpClientPort {
  /// Creates an unavailable client.
  const UnavailableHttpClient();

  @override
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  @override
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => Future<HttpTransportResponse>.error(
    const HttpTransportException(
      'no HTTP client backend is available for this platform',
    ),
  );
}

/// Creates the platform HTTP client on first use and reuses it afterwards.
///
/// Bootstrap installs this wrapper when no client is injected. A memory-only
/// build (and an MCP-less native build) therefore never calls the platform
/// factory (N4B-03), while the Brave tools and the MCP client still share one
/// lazily created transport. A factory that throws surfaces that failure on the
/// first request instead of during startup.
final class LazyHttpClient implements HttpClientPort {
  /// Creates a lazy client over [factory].
  LazyHttpClient(this._factory);

  final HttpClientPort Function() _factory;
  HttpClientPort? _client;

  HttpClientPort get _resolved => _client ??= _factory();

  @override
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  @override
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => _resolved.sendStreaming(
    request,
    timeout: timeout,
    onChunk: onChunk,
    maxResponseBytes: maxResponseBytes,
  );
}
