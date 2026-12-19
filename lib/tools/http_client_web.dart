/// Web HTTP client implementation (`dart:js_interop` `fetch`).
///
/// No hosted dependency is used. The browser applies CORS to this request. The
/// Brave built-ins are not registered on Web (SPEC_.md platform policy); Web
/// search/fetch are provided by the same-origin MCP server preset (step 4c).
/// This client remains available for the same-origin MCP endpoint and rejects
/// redirects so a credential-bearing request is never forwarded to another
/// origin. A user-configured CROSS-ORIGIN MCP server must send CORS headers;
/// the same-origin preset avoids CORS entirely.
///
/// The response body is read as a `ReadableStream`, so the raw byte cap is
/// enforced while reading and the exchange can be aborted as soon as the caller
/// has its matching message (R4C-03). `fetch` would otherwise buffer the whole
/// body, including an SSE stream that a server keeps open.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'http_client.dart';

@JS('fetch')
external JSPromise<_JsResponse> _fetch(JSAny input, _FetchInit init);

@JS('AbortController')
extension type _AbortController._(JSObject _) implements JSObject {
  external factory _AbortController();
  external _AbortSignal get signal;
  external void abort();
}

extension type _AbortSignal._(JSObject _) implements JSObject {}

@JS('Headers')
extension type _Headers._(JSObject _) implements JSObject {
  external factory _Headers();
  external void set(JSString name, JSString value);
  external void forEach(JSFunction callback);
}

@JS('Object')
extension type _FetchInit._(JSObject _) implements JSObject {
  external factory _FetchInit();
  external set method(JSString value);
  external set headers(_Headers value);
  external set body(JSAny? value);
  external set signal(_AbortSignal value);
  external set redirect(JSString value);
}

extension type _JsResponse._(JSObject _) implements JSObject {
  external int get status;
  external _Headers get headers;
  external JSPromise<JSString> text();
  external _ReadableStream? get body;
}

@JS('ReadableStream')
extension type _ReadableStream._(JSObject _) implements JSObject {
  external _ReadableStreamReader getReader();
}

@JS('ReadableStreamDefaultReader')
extension type _ReadableStreamReader._(JSObject _) implements JSObject {
  external JSPromise<_ReadResult> read();
  external JSPromise<JSAny?> cancel();
}

extension type _ReadResult._(JSObject _) implements JSObject {
  external bool get done;
  external JSAny? get value;
}

@JS('TextDecoder')
extension type _TextDecoder._(JSObject _) implements JSObject {
  external factory _TextDecoder();
  external JSString decode(JSUint8Array input, _DecodeOptions options);
}

// `@JS('Object')` is required: an extension-type factory compiles to
// `new <JS name>()`, so without it the name resolves to nothing and the
// construction throws `TypeError: ... is not a constructor`.
@JS('Object')
extension type _DecodeOptions._(JSObject _) implements JSObject {
  external factory _DecodeOptions();
  external set stream(bool value);
}

/// Browser `fetch`-based [HttpClientPort].
///
/// The abort timer covers the whole exchange (`fetch` through the response
/// body). Redirects are rejected (`redirect: 'error'`), matching the native
/// client's no-cross-origin-credential policy.
final class WebHttpClient implements HttpClientPort {
  /// Creates a Web client.
  const WebHttpClient();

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
    final controller = _AbortController();
    var timedOut = false;
    final timer = Timer(timeout, () {
      timedOut = true;
      try {
        controller.abort();
      } on Object {
        // The request may already have settled.
      }
    });

    try {
      final headers = _Headers();
      request.headers.forEach((name, value) {
        headers.set(name.toJS, value.toJS);
      });
      final init = _FetchInit()
        ..method = request.method.toJS
        ..headers = headers
        ..signal = controller.signal
        ..redirect = 'error'.toJS;
      final body = request.body;
      final bodyBytes = request.bodyBytes;
      if (body != null) {
        init.body = body.toJS;
      } else if (bodyBytes != null) {
        init.body = bodyBytes.toJS;
      }

      final response = await _fetch(request.url.toString().toJS, init).toDart;
      final responseHeaders = <String, String>{};
      response.headers.forEach(
        ((JSString value, JSString name) {
          responseHeaders[name.toDart] = value.toDart;
        }).toJS,
      );
      final contentType = _contentType(responseHeaders);
      final buffer = StringBuffer();
      final raw = BytesBuilder(copy: false);
      final reader = response.body?.getReader();

      if (reader == null) {
        // No stream (typically an empty 204/304 body): read the text fallback
        // and apply the cap after the platform has produced it.
        final text = (await response.text().toDart).toDart;
        final textBytes = utf8.encode(text);
        _checkSize(textBytes.length, maxResponseBytes);
        raw.add(textBytes);
        if (text.isNotEmpty) onChunk(text, contentType);
        buffer.write(text);
      } else {
        final decoder = _TextDecoder();
        final options = _DecodeOptions()..stream = true;
        var bytes = 0;
        try {
          while (true) {
            final result = await reader.read().toDart;
            if (result.done) break;
            final value = result.value;
            if (value == null) continue;
            final typed = value as JSUint8Array;
            final chunk = typed.toDart;
            bytes += chunk.length;
            if (bytes > maxResponseBytes) {
              await reader.cancel().toDart;
              throw const HttpTransportException(
                'the response exceeded the maximum size',
              );
            }
            raw.add(chunk);
            final text = decoder.decode(typed, options).toDart;
            if (text.isEmpty) continue;
            buffer.write(text);
            if (onChunk(text, contentType)) {
              await reader.cancel().toDart;
              break;
            }
          }
        } finally {
          // Flush a trailing partial multi-byte sequence. Harmless after an
          // early stop: the caller already has the matching message.
          try {
            final tail = decoder
                .decode(JSUint8Array.withLength(0), _DecodeOptions())
                .toDart;
            if (tail.isNotEmpty) buffer.write(tail);
          } on Object {
            // A decoder flush failure never changes the already-read data.
          }
        }
      }

      return HttpTransportResponse(
        statusCode: response.status,
        headers: responseHeaders,
        body: buffer.toString(),
        bodyBytes: raw.takeBytes(),
      );
    } on HttpTransportException {
      rethrow;
    } on Object {
      if (timedOut) {
        throw const HttpTransportException('the request timed out');
      }
      throw const HttpTransportException('the network request failed');
    } finally {
      timer.cancel();
    }
  }
}

void _checkSize(int bytes, int maxResponseBytes) {
  if (bytes > maxResponseBytes) {
    throw const HttpTransportException(
      'the response exceeded the maximum size',
    );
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

/// Creates the Web HTTP client.
HttpClientPort createPlatformHttpClient() => const WebHttpClient();
