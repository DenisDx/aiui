/// Native and test HTTP client implementation (`dart:io`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'http_client.dart';

/// `dart:io`-based [HttpClientPort].
///
/// A fresh [HttpClient] is created per call and closed in `finally`, so a
/// timed-out, aborted or failed request cannot leak connections between tool
/// calls.
///
/// **Redirects are not followed.** The built-in network tools call a fixed API
/// with a subscription token in a custom header. Following a redirect would let
/// a compromised or misconfigured endpoint forward that credential to another
/// origin (Dart copies non-standard request headers on redirect). A `3xx`
/// response is therefore returned as a normal response with its status and is
/// mapped to an error by the caller (R4B-01).
///
/// **One deadline.** [timeout] bounds the entire exchange (connect, response
/// headers, and body), not each phase separately (R4B-04). Gzip responses are
/// decompressed automatically by `dart:io`.
///
/// **Bounded streaming.** The body is decoded incrementally. The raw byte count
/// is checked on every chunk and the exchange is aborted once
/// [maxResponseBytes] is exceeded, so an oversized response is never fully
/// buffered (R4C-03). [HttpClientPort.sendStreaming] may also stop early; the
/// open connection is then force-closed before returning (an SSE stream that
/// stays open after the matching JSON-RPC response no longer costs a timeout).
final class IoHttpClient implements HttpClientPort {
  /// Creates a native client.
  const IoHttpClient();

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
  }) async {
    if (maxResponseBytes <= 0) {
      throw ArgumentError.value(
        maxResponseBytes,
        'maxResponseBytes',
        'the response cap must be positive',
      );
    }
    final client = HttpClient()..connectionTimeout = timeout;
    final stopwatch = Stopwatch()..start();
    Timer? deadline;
    var timedOut = false;

    Duration remaining() {
      final left = timeout - stopwatch.elapsed;
      if (left <= Duration.zero) {
        throw TimeoutException('the request deadline elapsed');
      }
      return left;
    }

    try {
      final httpRequest = await client
          .openUrl(request.method, request.url)
          .timeout(remaining());
      // Never forward the credential to another origin via a redirect.
      httpRequest.followRedirects = false;
      request.headers.forEach(httpRequest.headers.set);
      final body = request.body;
      final bodyBytes = request.bodyBytes;
      if (body != null) {
        httpRequest.write(body);
      } else if (bodyBytes != null) {
        httpRequest.contentLength = bodyBytes.length;
        httpRequest.add(bodyBytes);
      }

      final response = await httpRequest.close().timeout(remaining());
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name] = values.join(', ');
      });
      final contentType = _contentType(headers);
      final received = StringBuffer();
      final raw = BytesBuilder(copy: false);
      var bytes = 0;

      // One absolute deadline for the body as well: `Stream.timeout` would
      // restart on every event and could let a slow trickle run forever.
      deadline = Timer(remaining(), () {
        timedOut = true;
        client.close(force: true);
      });

      final chunks = response.map((chunk) {
        bytes += chunk.length;
        if (bytes > maxResponseBytes) {
          throw const HttpTransportException(
            'the response exceeded the maximum size',
          );
        }
        raw.add(chunk);
        return chunk;
      });
      await for (final chunk in const Utf8Decoder(
        allowMalformed: true,
      ).bind(chunks)) {
        received.write(chunk);
        if (onChunk(chunk, contentType)) break;
      }

      return HttpTransportResponse(
        statusCode: response.statusCode,
        headers: headers,
        body: received.toString(),
        bodyBytes: raw.takeBytes(),
      );
    } on HttpTransportException {
      rethrow;
    } on TimeoutException {
      throw const HttpTransportException('the request timed out');
    } on SocketException {
      if (timedOut) {
        throw const HttpTransportException('the request timed out');
      }
      throw const HttpTransportException('the network request failed');
    } on HttpException {
      if (timedOut) {
        throw const HttpTransportException('the request timed out');
      }
      throw const HttpTransportException('the HTTP exchange failed');
    } on IOException {
      if (timedOut) {
        throw const HttpTransportException('the request timed out');
      }
      throw const HttpTransportException('the network request failed');
    } on FormatException {
      throw const HttpTransportException('the response body was not UTF-8');
    } finally {
      deadline?.cancel();
      client.close(force: true);
    }
  }
}

String? _contentType(Map<String, String> headers) {
  String? raw;
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == 'content-type') {
      raw = entry.value;
      break;
    }
  }
  if (raw == null) return null;
  final separator = raw.indexOf(';');
  final mediaType = (separator < 0 ? raw : raw.substring(0, separator))
      .trim()
      .toLowerCase();
  return mediaType.isEmpty ? null : mediaType;
}

/// Creates the native HTTP client.
HttpClientPort createPlatformHttpClient() => const IoHttpClient();
