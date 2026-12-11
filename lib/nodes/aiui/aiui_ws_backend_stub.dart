/// Fallback backend for platforms without a selected WebSocket implementation.
library;

import 'dart:async';
import 'dart:typed_data';

import 'aiui_ws_backend.dart';

/// Creates a backend that fails explicitly on connect.
AiuisrvWsBackend createPlatformAiuisrvWsBackend() =>
    UnavailableAiuisrvWsBackend();

/// A backend whose connection attempt fails with a clear error.
final class UnavailableAiuisrvWsBackend implements AiuisrvWsBackend {
  /// Creates an unavailable backend.
  const UnavailableAiuisrvWsBackend();

  @override
  Stream<Object> get messages => const Stream<Object>.empty();

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> connect(
    Uri url,
    List<String> subprotocols, {
    required Duration timeout,
  }) => Future<void>.error(
    const AiuisrvWsException(
      'no WebSocket backend is available for this platform',
    ),
  );

  @override
  void sendText(String text) =>
      throw StateError('no WebSocket backend is available for this platform');

  @override
  void sendBytes(Uint8List bytes) =>
      throw StateError('no WebSocket backend is available for this platform');

  @override
  Future<void> close() async {}
}
