/// Browser WebSocket backend (`dart:js_interop`).
///
/// A browser WebSocket cannot set an `Authorization` header, so the universal
/// API key rides in the `aiui.auth.<base64url key>` subprotocol token. The key
/// never appears in the URL and is never logged.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'aiui_ws_backend.dart';

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(JSString url, JSArray<JSString> protocols);
  external void send(JSAny data);
  external void close();
  external set binaryType(JSString value);
  external set onopen(JSFunction handler);
  external set onmessage(JSFunction handler);
  external set onerror(JSFunction handler);
  external set onclose(JSFunction handler);
}

@JS('MessageEvent')
extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

@JS('CloseEvent')
extension type _CloseEvent._(JSObject _) implements JSObject {
  external int? get code;
  external String? get reason;
}

/// Browser WebSocket backend.
final class WebAiuisrvWsBackend implements AiuisrvWsBackend {
  _WebSocket? _socket;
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
    final opened = Completer<void>();
    final _WebSocket socket;
    try {
      socket = _WebSocket(
        url.toString().toJS,
        subprotocols.map((value) => value.toJS).toList().toJS,
      );
    } on Object {
      throw const AiuisrvWsException('the WebSocket connection failed');
    }
    _socket = socket;
    // Binary frames are read as ArrayBuffer; without this the browser delivers
    // them as Blob and the aiui `AU` header cannot be parsed synchronously.
    socket.binaryType = 'arraybuffer'.toJS;

    socket.onopen = (() {
      if (opened.isCompleted) return;
      opened.complete();
    }).toJS;

    socket.onmessage = ((JSObject event) {
      final data = _MessageEvent._(event).data;
      if (data == null || _messages.isClosed) return;
      if (data.isA<JSString>()) {
        _messages.add(data.dartify()! as String);
      } else if (data.isA<JSArrayBuffer>()) {
        _messages.add((data as JSArrayBuffer).toDart.asUint8List());
      } else if (data.isA<JSUint8Array>()) {
        _messages.add((data as JSUint8Array).toDart);
      } else if (data.isA<_Blob>()) {
        // Older engines ignore `binaryType`; decode the Blob asynchronously so
        // the audio reaches the session instead of being silently dropped.
        final blob = _Blob._(data as JSObject);
        unawaited(
          blob.arrayBuffer().toDart.then((buffer) {
            if (_messages.isClosed) return;
            _messages.add(buffer.toDart.asUint8List());
          }),
        );
      }
    }).toJS;

    socket.onerror = ((JSObject event) {
      if (!opened.isCompleted) {
        opened.completeError(
          const AiuisrvWsException('the WebSocket connection failed'),
        );
      } else if (!_messages.isClosed) {
        _messages.addError(
          const AiuisrvWsException('the WebSocket connection failed'),
        );
      }
    }).toJS;

    socket.onclose = ((JSObject event) {
      // A refusal closes with 1008 and the error code as the reason. Keep both
      // so the session can report why it ended.
      try {
        final close = _CloseEvent._(event);
        _closeCode = close.code;
        _closeReason = close.reason;
      } on Object {
        // Older engines may not expose the CloseEvent fields.
      }
      if (!opened.isCompleted) {
        opened.completeError(
          const AiuisrvWsException('the WebSocket connection failed'),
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
          throw const AiuisrvWsException('the WebSocket handshake timed out');
        },
      );
    } on AiuisrvWsException {
      rethrow;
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
    socket.send(text.toJS);
  }

  @override
  void sendBytes(Uint8List bytes) {
    final socket = _socket;
    if (socket == null || _closed) {
      throw StateError('the aiui graph WebSocket is not connected');
    }
    socket.send(bytes.toJS);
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

/// Creates the browser backend.
AiuisrvWsBackend createPlatformAiuisrvWsBackend() => WebAiuisrvWsBackend();
