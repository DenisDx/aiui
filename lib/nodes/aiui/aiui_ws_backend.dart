/// Platform WebSocket backend for the aiui graph transport.
///
/// The backend is a thin byte/text pipe; [AiuisrvWsTransport] owns the wire
/// protocol. Conditional imports select `dart:io` on native builds and
/// `dart:js_interop` in the browser, so no platform library leaks into the
/// wrong build.
library;

import 'dart:async';
import 'dart:typed_data';

import 'aiui_ws_backend_stub.dart'
    if (dart.library.io) 'aiui_ws_backend_io.dart'
    if (dart.library.js_interop) 'aiui_ws_backend_web.dart'
    as platform;

/// A transport-level WebSocket failure.
///
/// The message stays generic: URLs and subprotocol tokens can carry
/// credentials and must never reach a node event or a log.
final class AiuisrvWsException implements Exception {
  /// Creates a transport failure with a secret-free [message].
  const AiuisrvWsException(this.message);

  /// Generic, secret-free description.
  final String message;

  @override
  String toString() => 'aiui graph WebSocket error: $message';
}

/// One platform WebSocket connection.
abstract interface class AiuisrvWsBackend {
  /// Opens [url], offering [subprotocols] in the handshake.
  ///
  /// [timeout] bounds the handshake. Throws [AiuisrvWsException] on failure.
  Future<void> connect(
    Uri url,
    List<String> subprotocols, {
    required Duration timeout,
  });

  /// Frames received from the peer: [String] text or [Uint8List] binary.
  ///
  /// The stream closes when the peer closes; transport failures arrive as
  /// stream errors.
  Stream<Object> get messages;

  /// The close code the peer sent, once the connection closed.
  ///
  /// `null` while the connection is open or when the platform cannot report
  /// one. A close code is a protocol identifier, never a credential, so it may
  /// appear in a diagnostic. A refusal closes with `1008` and the stable reason
  /// code as the close reason.
  int? get closeCode;

  /// The close reason the peer sent, once the connection closed.
  ///
  /// `null` while the connection is open or when the peer sent no reason.
  String? get closeReason;

  /// Sends one text frame. Throws [StateError] after [close].
  void sendText(String text);

  /// Sends one binary frame. Throws [StateError] after [close].
  void sendBytes(Uint8List bytes);

  /// Closes the connection. Calling it twice is a no-op.
  Future<void> close();
}

/// Creates a backend for the current platform.
typedef AiuisrvWsBackendFactory = AiuisrvWsBackend Function();

/// Creates the platform backend (native `dart:io` or browser WebSocket).
AiuisrvWsBackend createPlatformAiuisrvWsBackend() =>
    platform.createPlatformAiuisrvWsBackend();
