/// WebSocket transport seam for the Qwen adapters (SPEC §9.3, SPEC_.md).
///
/// Native builds connect directly to the upstream service and set the
/// `Authorization: Bearer` handshake header. Browsers cannot set WebSocket
/// headers, so the Web build connects to the provider proxy and carries the
/// server token and the provider key as WebSocket subprotocol tokens, never in
/// the URL (`aiui_proxy_contract.md` §4). The conditional factory selects the
/// implementation at compile time, so `dart:io` and `dart:js_interop` never
/// enter the wrong build.
///
/// **Security.** [QwenWsConnectRequest.headers] and
/// [QwenWsConnectRequest.subprotocols] carry credentials. Implementations never
/// log them, never embed them in an exception, and never append them to the
/// URL. The URL carries only the workspace, region and service model.
library;

import 'qwen_ws_transport_stub.dart'
    if (dart.library.io) 'qwen_ws_transport_io.dart'
    if (dart.library.js_interop) 'qwen_ws_transport_web.dart'
    as platform;

/// One transport connection request.
final class QwenWsConnectRequest {
  /// Creates a request.
  const QwenWsConnectRequest({
    required this.url,
    this.headers = const <String, String>{},
    this.subprotocols = const <String>[],
  });

  /// Connection URL. Never contains a credential.
  final Uri url;

  /// Handshake headers. The native Bearer header lives here.
  final Map<String, String> headers;

  /// WebSocket subprotocol tokens. The Web proxy credentials live here.
  final List<String> subprotocols;
}

/// A transport-level WebSocket failure.
///
/// The message is deliberately generic: request URLs, headers and subprotocol
/// tokens can carry credentials and must not leak into a node event or a log.
final class QwenWsTransportException implements Exception {
  /// Creates a transport failure.
  const QwenWsTransportException(this.message);

  /// Generic, secret-free description.
  final String message;

  @override
  String toString() => 'Qwen WebSocket transport error: $message';
}

/// A platform WebSocket connection.
abstract interface class QwenWsTransport {
  /// Opens the connection, offering [QwenWsConnectRequest.subprotocols] in the
  /// handshake.
  ///
  /// [timeout] bounds the handshake. Throws [QwenWsTransportException] on
  /// failure.
  Future<void> connect(
    QwenWsConnectRequest request, {
    required Duration timeout,
  });

  /// Text frames received from the peer. The stream closes when the peer
  /// closes; transport failures arrive as stream errors.
  Stream<String> get messages;

  /// The close code the peer sent, once the connection closed.
  ///
  /// `null` while the connection is open or when the platform cannot report
  /// one. A close code is a protocol identifier, never a credential, so it may
  /// appear in a diagnostic.
  int? get closeCode;

  /// The close reason the peer sent, once the connection closed.
  ///
  /// `null` while the connection is open or when the peer sent no reason.
  String? get closeReason;

  /// Sends one text frame. Throws [StateError] after [close].
  void send(String message);

  /// Closes the connection. Calling it twice is a no-op.
  Future<void> close();
}

/// Creates a transport for the current platform.
typedef QwenWsTransportFactory = QwenWsTransport Function();

/// Creates the platform transport (native `dart:io` or browser WebSocket).
QwenWsTransport createPlatformQwenWsTransport() =>
    platform.createPlatformQwenWsTransport();

/// Whether the platform connects through the same-origin Web auth proxy.
bool get platformQwenUsesProxy => platform.usesProxy;
