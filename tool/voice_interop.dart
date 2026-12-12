// Standalone voice-interop probe using the CLIENT's real transport.
//
// Connects `AiuisrvWsTransport` to the live `/ws/v1/graph` endpoint, waits for
// `session.started`, sends one `text.input` and prints every inbound packet
// (events + audio) until the response completes or the session ends. This
// verifies the client wire codec against the running server without a browser
// or microphone (text-only).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aiui/nodes/aiui/aiui_ws_transport.dart';
import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

Future<void> main() async {
  final record =
      jsonDecode(await File('local_test_account.json').readAsString())
          as Map<String, dynamic>;
  final token = record['token'] as String;

  final transport = AiuisrvWsTransport(
    origin: Uri.parse('http://192.168.1.111:28083'),
    tokenProvider: () => token,
    handshakeTimeout: const Duration(seconds: 20),
  );

  final session = await transport.connect(
    AiuisrvConnectRequest(sid: 'interop-test'),
  );

  final done = Completer<void>();
  var inputSent = false;

  final sub = session.events.listen(
    (packet) {
      if (packet is EventPacket) {
        stdout.writeln(
          'EVENT ${packet.kind} payload=${jsonEncode(packet.payload ?? const {})}',
        );
        if (packet.kind == EventKinds.sessionStarted && !inputSent) {
          inputSent = true;
          session.sendEvent(
            EventPacket(
              sid: 'interop-test',
              ttl: 8,
              epoch: 0,
              seq: 1,
              ts: DateTime.now().millisecondsSinceEpoch,
              src: 'client',
              kind: EventKinds.textInput,
              payload: <String, Object?>{'text': 'What is 2+2?'},
            ),
          );
        }
        if (packet.kind == EventKinds.responseCompleted ||
            packet.kind == EventKinds.sessionEnded) {
          if (!done.isCompleted) done.complete();
        }
      } else if (packet is AudioPacket) {
        stdout.writeln(
          'AUDIO ${packet.kind} stream=${packet.streamId} '
          'bytes=${packet.data?.length ?? 0} final=${packet.finalValue}',
        );
      }
    },
    onError: (Object e) {
      stdout.writeln('STREAM ERROR: $e');
      if (!done.isCompleted) done.complete();
    },
    onDone: () {
      stdout.writeln('STREAM DONE');
      if (!done.isCompleted) done.complete();
    },
  );

  await done.future.timeout(
    const Duration(seconds: 30),
    onTimeout: () => stdout.writeln('TIMEOUT after 30s'),
  );

  await sub.cancel();
  await session.close();
  stdout.writeln('closed');
}
