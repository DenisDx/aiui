/// Regression guards for the browser WebSocket backend.
///
/// `lib/nodes/aiui/aiui_ws_backend_web.dart` imports `dart:js_interop` and
/// cannot run in the VM test runner. Instead of a real browser handshake, this
/// test asserts the two properties without which binary audio is lost:
///
/// * `binaryType` is set to `arraybuffer` before any message handler is
///   installed, so binary frames are not delivered as `Blob`;
/// * a `Blob` message is still decoded through `Blob.arrayBuffer()`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the browser backend reads binary frames as ArrayBuffer', () {
    final source = File('lib/nodes/aiui/aiui_ws_backend_web.dart')
        .readAsStringSync();

    final binaryType = source.indexOf("binaryType = 'arraybuffer'.toJS");
    expect(
      binaryType,
      isNonNegative,
      reason: 'the browser WebSocket must set binaryType = "arraybuffer"',
    );
    final onMessage = source.indexOf('socket.onmessage =');
    expect(onMessage, isNonNegative);
    expect(
      binaryType,
      lessThan(onMessage),
      reason: 'binaryType must be set before the message handler runs',
    );

    // A Blob fallback keeps audio alive on engines that ignore binaryType.
    expect(source, contains('Blob'));
    expect(source, contains('arrayBuffer()'));
    expect(source, contains('isA<_Blob>()'));
  });
}
