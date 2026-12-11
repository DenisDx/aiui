/// Native WebSocket backend (`dart:io`).
///
/// A browser cannot set a handshake header, so both builds authenticate through
/// subprotocol tokens; this backend sends no extra header and keeps any
/// credential out of the URL.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'aiui_ws_backend.dart';

/// `dart:io` WebSocket backend.
final class IoAiuisrvWsBackend implements AiuisrvWsBackend {
  WebSocket? _socket;
  final StreamController<Object> _messages = StreamController<Object>();
  bool _closed = false;
  int? _closeCode;
  String? _closeReason;

  @override
  Stream<Object> get messages => _messages.stream;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

  @override
  Future<void> connect(
    Uri url,
    List<String> subprotocols, {
    required Duration timeout,
  }) async {
    if (_socket != null) {
      throw StateError('the aiui graph WebSocket is already connected');
    }
    try {
      final socket = await WebSocket.connect(
        url.toString(),
        protocols: subprotocols.isEmpty ? null : subprotocols,
      ).timeout(timeout);
      _socket = socket;
      socket.listen(
        (data) {
          if (_messages.isClosed) return;
          if (data is String) {
            _messages.add(data);
          } else if (data is List<int>) {
            _messages.add(Uint8List.fromList(data));
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (_messages.isClosed) return;
          _messages.addError(
            const AiuisrvWsException('the WebSocket connection failed'),
            stackTrace,
          );
        },
        onDone: () {
          // A refusal closes with 1008 and the error code as the reason. Keep
          // both for the session before the message stream reports completion.
          _closeCode = socket.closeCode;
          _closeReason = socket.closeReason;
          if (!_messages.isClosed) _messages.close();
        },
        cancelOnError: false,
      );
    } on AiuisrvWsException {
      rethrow;
    } on TimeoutException {
      throw const AiuisrvWsException('the WebSocket handshake timed out');
    } on IOException {
      throw const AiuisrvWsException('the WebSocket connection failed');
    } on Object {
      throw const AiuisrvWsException('the WebSocket connection failed');
    }
  }

  @override
  void sendText(String text) {
    final socket = _socket;
    if (socket == null || _closed) {
      throw StateError('the aiui graph WebSocket is not connected');
    }
    socket.add(text);
  }

  @override
  void sendBytes(Uint8List bytes) {
    final socket = _socket;
    if (socket == null || _closed) {
      throw StateError('the aiui graph WebSocket is not connected');
    }
    socket.add(bytes);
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

/// Creates the native backend.
AiuisrvWsBackend createPlatformAiuisrvWsBackend() => IoAiuisrvWsBackend();
