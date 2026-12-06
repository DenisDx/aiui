/// Web WebSocket transport (`dart:js_interop`).
///
/// A browser WebSocket cannot set an `Authorization` header. The Web build
/// therefore connects to the aiui provider proxy and carries the server token
/// and the provider key as WebSocket subprotocol tokens
/// (`aiui_proxy_contract.md` §4). The proxy is a transparent pipe, so there is
/// no auth frame. Credentials are never in the URL and never logged.
library;

import 'dart:async';
import 'dart:js_interop';

import 'qwen_ws_transport.dart';

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(JSString url, JSArray<JSString> protocols);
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

@JS('CloseEvent')
extension type _CloseEvent._(JSObject _) implements JSObject {
  external int? get code;
  external String? get reason;
}

/// Browser WebSocket transport.
final class WebQwenWsTransport implements QwenWsTransport {
  _WebSocket? _socket;
  final StreamController<String> _messages = StreamController<String>();
  bool _closed = false;
  int? _closeCode;
  String? _closeReason;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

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
      socket = _WebSocket(
        request.url.toString().toJS,
        request.subprotocols.map((value) => value.toJS).toList().toJS,
      );
    } on Object {
      throw const QwenWsTransportException('the WebSocket connection failed');
    }
    _socket = socket;

    socket.onopen = (() {
      if (opened.isCompleted) return;
      opened.complete();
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
      // A proxy refusal completes the upgrade, sends one error frame and
      // closes with code 1008 and the error code as the reason. Keep both so
      // the adapter can report why the session never became ready.
      try {
        final close = _CloseEvent._(event);
        _closeCode = close.code;
        _closeReason = close.reason;
      } on Object {
        // Older engines may not expose the CloseEvent fields.
      }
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
