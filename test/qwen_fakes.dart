/// Test doubles for the Qwen Live adapter and node.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiui/nodes/qwen/qwen_timers.dart';
import 'package:aiui/nodes/qwen/qwen_ws_transport.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

/// A fake WebSocket transport that records client frames and lets the test
/// play the server side.
final class FakeQwenTransport implements QwenWsTransport {
  FakeQwenTransport({this.connectError});

  /// When set, [connect] throws it.
  final Object? connectError;

  /// Whether a client `session.close` is acknowledged automatically.
  ///
  /// Enabled by default so ordinary tests finish the bounded close handshake
  /// immediately; the handshake tests disable it to observe the wait.
  bool autoAckClose = true;

  final StreamController<String> _messages = StreamController<String>();
  final List<String> sent = <String>[];
  QwenWsConnectRequest? request;
  bool connected = false;
  bool closed = false;

  /// Peer close code reported after [serverDone].
  @override
  int? closeCode;

  /// Peer close reason reported after [serverDone].
  @override
  String? closeReason;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> connect(
    QwenWsConnectRequest request, {
    required Duration timeout,
  }) async {
    final error = connectError;
    if (error != null) throw error;
    this.request = request;
    connected = true;
  }

  @override
  void send(String message) {
    if (closed) throw StateError('the fake transport is closed');
    sent.add(message);
    if (autoAckClose && message.contains('"session.close"')) {
      scheduleMicrotask(() {
        if (!_messages.isClosed) {
          _messages.add(
            jsonEncode(<String, Object?>{
              'type': 'session.closed',
              'reason': 'close_requested',
              'event_id': 'evt_close_ack',
            }),
          );
        }
      });
    }
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (!_messages.isClosed) unawaited(_messages.close());
  }

  /// Delivers a transport-level error to the adapter.
  void serverError(Object error) {
    if (!_messages.isClosed) _messages.addError(error);
  }

  /// Closes the inbound stream as a peer close with the configured
  /// [closeCode]/[closeReason].
  void serverDone() {
    if (!_messages.isClosed) unawaited(_messages.close());
  }

  /// Sends one server event to the adapter.
  void serverSend(Map<String, Object?> event) {
    if (!_messages.isClosed) _messages.add(jsonEncode(event));
  }

  /// Sends one raw server frame.
  void serverSendRaw(String frame) {
    if (!_messages.isClosed) _messages.add(frame);
  }

  /// Decoded client frames.
  List<Map<String, Object?>> get sentJson => <Map<String, Object?>>[
    for (final frame in sent)
      Map<String, Object?>.from(jsonDecode(frame) as Map),
  ];
}

/// A factory that creates [FakeQwenTransport]s in order.
final class FakeQwenServer {
  /// Queued connection errors, consumed by the next transports.
  final List<Object> connectErrors = <Object>[];

  /// Every transport created by the factory.
  final List<FakeQwenTransport> transports = <FakeQwenTransport>[];

  /// Returns the transport factory.
  QwenWsTransport create() {
    final error = connectErrors.isEmpty ? null : connectErrors.removeAt(0);
    final transport = FakeQwenTransport(connectError: error);
    transports.add(transport);
    return transport;
  }

  /// The most recently created transport.
  FakeQwenTransport get last => transports.last;

  /// The first transport whose connection succeeded.
  FakeQwenTransport get connectedFirst =>
      transports.firstWhere((transport) => transport.connected);
}

/// A manual timer scheduler.
final class ManualQwenTimerScheduler implements QwenTimerScheduler {
  final List<_ManualTimer> _timers = <_ManualTimer>[];
  int _nowMs = 0;

  @override
  QwenTimerHandle schedule(Duration delay, void Function() action) {
    final timer = _ManualTimer(_nowMs + delay.inMilliseconds, action);
    _timers.add(timer);
    return timer;
  }

  /// Advances time and fires every timer whose deadline is reached.
  void advance(Duration duration) {
    _nowMs += duration.inMilliseconds;
    final due = <_ManualTimer>[
      for (final timer in _timers)
        if (!timer.cancelled && timer.dueMs <= _nowMs) timer,
    ]..sort((a, b) => a.dueMs.compareTo(b.dueMs));
    for (final timer in due) {
      if (timer.cancelled) continue;
      _timers.remove(timer);
      timer.fire();
    }
  }

  /// Number of pending, non-cancelled timers.
  int get pendingCount => _timers.where((timer) => !timer.cancelled).length;
}

final class _ManualTimer implements QwenTimerHandle {
  _ManualTimer(this.dueMs, this._action);

  final int dueMs;
  final void Function() _action;
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;

  void fire() {
    if (cancelled) return;
    _action();
  }
}

/// A session handle whose epoch the test controls.
final class FakeQwenSession implements SessionHandle {
  FakeQwenSession(this.sid, {this.epoch = 0});

  @override
  final String sid;

  @override
  int epoch;
}

/// A host that records packets emitted by a node.
final class RecordingQwenHost implements NodeHost {
  final List<EventPacket> events = <EventPacket>[];
  final List<AudioPacket> audio = <AudioPacket>[];

  @override
  void emit(Packet packet, {String? fromPort}) {
    if (packet is AudioPacket) {
      audio.add(packet);
    } else if (packet is EventPacket) {
      events.add(packet);
    }
  }

  /// Events of [kind], in emission order.
  List<EventPacket> ofKind(String kind) =>
      events.where((event) => event.kind == kind).toList();

  /// The last event of [kind].
  EventPacket lastOfKind(String kind) => ofKind(kind).last;
}

/// Pumps the event loop until [condition] is true.
Future<void> pumpUntil(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(Duration.zero);
  }
  throw StateError('condition was not met after pumping the event loop');
}
