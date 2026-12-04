/// Web WebSocket transport (`dart:js_interop`).
///
/// A browser WebSocket cannot set an `Authorization` header. The Web build
/// therefore connects to the same-origin transparent auth proxy (SPEC_.md) and
/// sends the upstream target plus the key in the first message; the proxy
/// attaches the Bearer header to the upstream handshake. The key is never in
/// the URL and never logged.
library;

import 'dart:async';
import 'dart:js_interop';

import 'qwen_ws_transport.dart';

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(JSString url);
  external void send(JSAny data);
  external void close();
  external set onopen(JSFunction handler);
  external set onmessage(JSFunction handler);
  external set onerror(JSFunction handler);
  external set onclose(JSFunction handler);
}

@JS('MessageEvent')
extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

/// Browser WebSocket transport.
final class WebQwenWsTransport implements QwenWsTransport {
  _WebSocket? _socket;
  final StreamController<String> _messages = StreamController<String>();
  bool _closed = false;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> connect(
    QwenWsConnectRequest request, {
    required Duration timeout,
  }) async {
    if (_socket != null) {
      throw StateError('the Qwen WebSocket transport is already connected');
    }
    final opened = Completer<void>();
    final _WebSocket socket;
    try {
      socket = _WebSocket(request.url.toString().toJS);
    } on Object {
      throw const QwenWsTransportException('the WebSocket connection failed');
    }
    _socket = socket;

    socket.onopen = (() {
      if (opened.isCompleted) return;
      try {
        final first = request.firstMessage;
        if (first != null) socket.send(first.toJS);
        opened.complete();
      } on Object {
        opened.completeError(
          const QwenWsTransportException(
            'the WebSocket auth message could not be sent',
          ),
        );
      }
    }).toJS;

    socket.onmessage = ((JSObject event) {
      final data = _MessageEvent._(event).data;
      final value = data?.dartify();
      if (value is String && !_messages.isClosed) _messages.add(value);
    }).toJS;

    socket.onerror = ((JSObject event) {
      if (!opened.isCompleted) {
        opened.completeError(
          const QwenWsTransportException('the WebSocket connection failed'),
        );
      } else if (!_messages.isClosed) {
        _messages.addError(
          const QwenWsTransportException('the WebSocket connection failed'),
        );
      }
    }).toJS;

    socket.onclose = ((JSObject event) {
      if (!opened.isCompleted) {
        opened.completeError(
          const QwenWsTransportException('the WebSocket connection failed'),
        );
      }
      if (!_messages.isClosed) _messages.close();
    }).toJS;

    try {
      await opened.future.timeout(
        timeout,
        onTimeout: () {
          try {
            socket.close();
          } on Object {
            // The socket may already be closed.
          }
          throw const QwenWsTransportException(
            'the WebSocket handshake timed out',
          );
        },
      );
    } on QwenWsTransportException {
      rethrow;
    } on Object {
      throw const QwenWsTransportException('the WebSocket connection failed');
    }
  }

  @override
  void send(String message) {
    final socket = _socket;
    if (socket == null || _closed) {
      throw StateError('the Qwen WebSocket transport is not connected');
    }
    socket.send(message.toJS);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      _socket?.close();
    } on Object {
      // A close failure must not hide the session result.
    }
    if (!_messages.isClosed) unawaited(_messages.close());
  }
}

/// Creates the browser transport.
QwenWsTransport createPlatformQwenWsTransport() => WebQwenWsTransport();

/// Browsers connect through the same-origin auth proxy.
const bool usesProxy = true;
