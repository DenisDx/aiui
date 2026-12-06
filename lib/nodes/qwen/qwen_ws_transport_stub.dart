/// Fallback transport for platforms without a selected WebSocket backend.
library;

import 'qwen_ws_transport.dart';

/// Creates a transport that fails explicitly on connect.
QwenWsTransport createPlatformQwenWsTransport() => UnavailableQwenWsTransport();

/// Unknown platforms do not use the Web proxy.
const bool usesProxy = false;

/// A transport whose connection attempt fails with a clear error.
final class UnavailableQwenWsTransport implements QwenWsTransport {
  /// Creates an unavailable transport.
  const UnavailableQwenWsTransport();

  @override
  Stream<String> get messages => const Stream<String>.empty();

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> connect(
    QwenWsConnectRequest request, {
    required Duration timeout,
  }) => Future<void>.error(
    const QwenWsTransportException(
      'no WebSocket backend is available for this platform',
    ),
  );

  @override
  void send(String message) =>
      throw StateError('no WebSocket backend is available for this platform');

  @override
  Future<void> close() async {}
}
