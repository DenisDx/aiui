/// Tests of the aiui graph wire codec (`lib/nodes/aiui/aiui_wire.dart`).
library;

import 'dart:typed_data';

import 'package:aiui/nodes/aiui/aiui_wire.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

AudioDescriptor _descriptor(String streamId, {String role = 'mic'}) =>
    AudioDescriptor(
      streamId: streamId,
      role: role,
      codec: 'pcm_s16le',
      sampleRate: 16000,
      channels: 1,
      frameMs: 20,
      framing: 'raw',
    );

void main() {
  test('event codec round-trips the envelope and correlation fields', () {
    final event = EventPacket(
      sid: 's1',
      ttl: 8,
      epoch: 3,
      seq: 9,
      ts: 1234,
      src: 'node',
      eventId: 'e1',
      responseId: 'r1',
      kind: EventKinds.textInput,
      payload: const <String, Object?>{'text': 'hello'},
    );

    final decoded = decodeEvent(encodeEvent(event));

    expect(decoded.sid, 's1');
    expect(decoded.kind, EventKinds.textInput);
    expect(decoded.ttl, 8);
    expect(decoded.epoch, 3);
    expect(decoded.seq, 9);
    expect(decoded.ts, 1234);
    expect(decoded.src, 'node');
    expect(decoded.eventId, 'e1');
    expect(decoded.responseId, 'r1');
    expect(decoded.payload, const <String, Object?>{'text': 'hello'});
  });

  test('subprotocols carry the base64url token and never the URL', () {
    expect(aiuiSubprotocols('tok'), <String>['aiui.v1', 'aiui.auth.dG9r']);
    // A token whose base64 encoding is padded proves the `=` stripping: `=` is
    // not a valid WebSocket subprotocol token character.
    expect(aiuiSubprotocols('ab'), <String>['aiui.v1', 'aiui.auth.YWI']);
    expect(aiuiSubprotocols('a'), <String>['aiui.v1', 'aiui.auth.YQ']);
    expect(
      aiuiGraphUri(Uri.parse('https://aiui.test/base')),
      Uri.parse('wss://aiui.test/ws/v1/graph'),
    );
    expect(
      aiuiGraphUri(Uri.parse('http://127.0.0.1:8080')),
      Uri.parse('ws://127.0.0.1:8080/ws/v1/graph'),
    );
  });

  test('the graph URI carries an optional percent-encoded codex id', () {
    final uri = aiuiGraphUri(Uri.parse('https://aiui.test'), codexId: 'x y/中文');
    expect(uri.path, '/ws/v1/graph');
    expect(uri.queryParameters, <String, String>{'codex_id': 'x y/中文'});
    expect(uri.query, contains('%2F%E4%B8%AD%E6%96%87'));
    expect(
      aiuiGraphUri(Uri.parse('https://aiui.test'), codexId: ''),
      Uri.parse('wss://aiui.test/ws/v1/graph'),
    );
    expect(
      aiuiGraphUri(Uri.parse('https://aiui.test')),
      Uri.parse('wss://aiui.test/ws/v1/graph'),
    );
  });

  test('audio header has the fixed layout and big-endian fields', () {
    final mapper = StreamIdMapper();
    final frame = encodeAudio(
      AudioPacket(
        sid: 's1',
        ttl: 8,
        epoch: 0x01020304,
        seq: 7,
        ts: 1234567890123,
        src: 'mic',
        kind: 'data',
        streamId: 'mic',
        frameTs: 0,
        data: Uint8List.fromList(<int>[0x11, 0x22]),
      ),
      mapper,
    );

    expect(frame.length, aiuiAudioHeaderSize + 2);
    // The complete golden frame, written out byte by byte: magic "AU", version
    // 1, flags 0, epoch 0x01020304, stream id 1, seq 7, timestamp
    // 1234567890123 (0x0000011F71FB04CB) and the two audio bytes.
    expect(frame, <int>[
      0x41, 0x55, 0x01, 0x00, //
      0x01, 0x02, 0x03, 0x04, //
      0x00, 0x00, 0x00, 0x01, //
      0x00, 0x00, 0x00, 0x07, //
      0x00, 0x00, 0x01, 0x1F, 0x71, 0xFB, 0x04, 0xCB, //
      0x11, 0x22,
    ]);
    expect(frame[0], 0x41); // 'A'
    expect(frame[1], 0x55); // 'U'
    expect(frame[2], aiuiAudioVersion);
    expect(frame[3], 0);
    final header = ByteData.sublistView(frame);
    expect(header.getUint32(4, Endian.big), 0x01020304);
    expect(header.getUint32(8, Endian.big), mapper.toWire('mic'));
    expect(header.getUint32(12, Endian.big), 7);
    expect(header.getUint64(16, Endian.big), 1234567890123);
    expect(frame.sublist(aiuiAudioHeaderSize), <int>[0x11, 0x22]);
  });

  test('audio flags map final and end in both directions', () {
    final mapper = StreamIdMapper();
    final frame = encodeAudio(
      AudioPacket(
        sid: 's1',
        ttl: 8,
        epoch: 1,
        seq: 2,
        ts: 3,
        src: 'mic',
        kind: 'end',
        streamId: 'mic',
        frameTs: 0,
        finalValue: true,
      ),
      mapper,
    );

    expect(frame[3], aiuiAudioFlagFinal | aiuiAudioFlagEnd);
    final decoded = decodeAudio(frame, mapper);
    expect(decoded.kind, 'end');
    expect(decoded.finalValue, isTrue);
    expect(decoded.epoch, 1);
    expect(decoded.seq, 2);
    expect(decoded.ts, 3);
    expect(decoded.streamId, mapper.fromWire(mapper.toWire('mic')));
  });

  test('stream id mapper is stable and keeps directions independent', () {
    final mapper = StreamIdMapper();
    final first = mapper.toWire('mic');
    expect(mapper.toWire('mic'), first);
    expect(mapper.toWire('mic2'), isNot(first));
    expect(mapper.outbound('mic'), first);
    expect(mapper.outbound('unknown'), isNull);

    final inbound = mapper.fromWire(1000);
    expect(mapper.fromWire(1000), inbound);
    expect(mapper.inbound(1000), inbound);
    expect(mapper.outbound(inbound), isNull);
  });

  test('audio.start payload round-trips the descriptor', () {
    final mapper = StreamIdMapper();
    final wireId = mapper.toWire('mic');
    final payload = audioDescriptorPayload(_descriptor('mic'), wireId);
    final parsed = parseAudioStartPayload(payload, mapper);

    expect(parsed, isNotNull);
    expect(parsed!.wireStreamId, wireId);
    expect(parsed.descriptor.streamId, mapper.fromWire(wireId));
    expect(parsed.descriptor.role, 'mic');
    expect(parsed.descriptor.codec, 'pcm_s16le');
    expect(parsed.descriptor.sampleRate, 16000);
    expect(parsed.descriptor.channels, 1);
    expect(parsed.descriptor.frameMs, 20);
    expect(parsed.descriptor.framing, 'raw');
  });

  test('audio start/end events carry the mapped uint32 stream id', () {
    final mapper = StreamIdMapper();
    final start = audioStartEvent(
      AudioPacket(
        sid: 's1',
        ttl: 8,
        epoch: 0,
        seq: 1,
        ts: 2,
        src: 'mic',
        kind: 'start',
        streamId: 'mic',
        frameTs: 0,
        descriptor: _descriptor('mic'),
      ),
      mapper,
    );
    expect(start.kind, aiuiAudioStartKind);
    expect(start.payload!['stream_id'], mapper.toWire('mic'));

    final end = audioEndEvent(
      AudioPacket(
        sid: 's1',
        ttl: 8,
        epoch: 0,
        seq: 2,
        ts: 3,
        src: 'mic',
        kind: 'end',
        streamId: 'mic',
        frameTs: 0,
      ),
      mapper,
    );
    expect(end.kind, aiuiAudioEndKind);
    expect(end.payload!['stream_id'], mapper.toWire('mic'));
  });

  test('audio start/end events keep the correlation fields', () {
    final mapper = StreamIdMapper();
    final end = audioEndEvent(
      AudioPacket(
        sid: 's1',
        ttl: 8,
        epoch: 0,
        seq: 2,
        ts: 3,
        src: 'mic',
        eventId: 'e2',
        turnId: 'turn-1',
        turnIdPresent: true,
        responseId: 'resp-1',
        segmentId: 'seg-1',
        producerId: 'prod-1',
        correlationId: 'corr-1',
        kind: 'end',
        streamId: 'mic',
        frameTs: 0,
      ),
      mapper,
    );
    expect(end.eventId, 'e2');
    expect(end.turnId, 'turn-1');
    expect(end.turnIdPresent, isTrue);
    expect(end.responseId, 'resp-1');
    expect(end.segmentId, 'seg-1');
    expect(end.producerId, 'prod-1');
    expect(end.correlationId, 'corr-1');
  });

  test('a valid session.error event decodes with its payload', () {
    final decoded = decodeEvent(
      '{"type":"event","kind":"session.error","sid":"s","ttl":8,"epoch":1,'
      '"seq":2,"ts":3,"src":"server",'
      '"payload":{"code":"INVALID_EVENT","message":"not allowed"}}',
    );
    expect(decoded.kind, EventKinds.sessionError);
    expect(decoded.sid, 's');
    expect(decoded.epoch, 1);
    expect(decoded.seq, 2);
    expect(decoded.ts, 3);
    expect(decoded.payload?['code'], 'INVALID_EVENT');
    expect(decoded.payload?['message'], 'not allowed');
  });

  test('a refusal frame is recognised before event decoding', () {
    expect(
      decodeRefusal(
        '{"ok":false,"error":{"code":"UNAUTHORIZED",'
        '"message":"A registered account API key is required."}}',
      ),
      <String, Object?>{
        'code': 'UNAUTHORIZED',
        'message': 'A registered account API key is required.',
      },
    );
    // Not refusals: a regular event and a malformed frame.
    expect(decodeRefusal('{"type":"event","kind":"session.started"}'), isNull);
    expect(decodeRefusal('not json'), isNull);
    expect(decodeRefusal('{"ok":false,"error":"nope"}'), isNull);
  });
}
