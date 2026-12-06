/// Native WebSocket transport (`dart:io`).
///
/// The DashScope handshake uses an `Authorization: Bearer` header, which a
/// browser cannot set. Native builds therefore connect directly to the
/// workspace endpoint; the key never appears in the URL.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'qwen_ws_transport.dart';

/// `dart:io` WebSocket transport.
final class IoQwenWsTransport implements QwenWsTransport {
  WebSocket? _socket;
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
    try {
      final socket = await WebSocket.connect(
        request.url.toString(),
        headers: request.headers,
        protocols: request.subprotocols.isEmpty ? null : request.subprotocols,
      ).timeout(timeout);
      _socket = socket;
      socket.listen(
        (data) {
          if (_messages.isClosed) return;
          if (data is String) {
            _messages.add(data);
          } else if (data is List<int>) {
            _messages.add(utf8.decode(data));
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (_messages.isClosed) return;
          _messages.addError(
            const QwenWsTransportException('the WebSocket connection failed'),
            stackTrace,
          );
        },
        onDone: () {
          // A proxy refusal closes with 1008 and the error code as the reason.
          // Capture both before the message stream reports completion.
          _closeCode = socket.closeCode;
          _closeReason = socket.closeReason;
          if (!_messages.isClosed) _messages.close();
        },
        cancelOnError: false,
      );
      // The handshake is complete once WebSocket.connect resolves; the server
      // may still close immediately, which arrives as a stream event.
    } on QwenWsTransportException {
      rethrow;
    } on TimeoutException {
      throw const QwenWsTransportException('the WebSocket handshake timed out');
    } on IOException {
      throw const QwenWsTransportException('the WebSocket connection failed');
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
    socket.add(message);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final socket = _socket;
    if (socket != null) {
      try {
        await socket.close();
      } on Object {
        // A close failure must not hide the session result.
      }
    }
    if (!_messages.isClosed) unawaited(_messages.close());
  }
}

/// Creates the native transport.
QwenWsTransport createPlatformQwenWsTransport() => IoQwenWsTransport();

/// Native builds connect directly; no Web proxy is used.
const bool usesProxy = false;
