import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// A complete event packet without optional correlation fields.
Map<String, Object?> _eventJson({String kind = 'text.delta'}) => {
  'sid': 's1',
  'ttl': 5,
  'epoch': 4,
  'seq': 17,
  'ts': 1764600000000,
  'src': 'qwen',
  'type': 'event',
  'kind': kind,
};

/// A complete audio packet without optional correlation fields.
Map<String, Object?> _audioJson({String kind = 'data'}) => {
  'sid': 's1',
  'ttl': 5,
  'epoch': 4,
  'seq': 17,
  'ts': 100,
  'src': 'snd',
  'type': 'audio',
  'kind': kind,
};

void main() {
  group('envelope', () {
    test('required fields parse and optional fields stay null', () {
      final packet = EventPacket.fromJson(_eventJson());
      expect(packet.sid, 's1');
      expect(packet.ttl, 5);
      expect(packet.epoch, 4);
      expect(packet.seq, 17);
      expect(packet.ts, 1764600000000);
      expect(packet.type, 'event');
      expect(packet.kind, 'text.delta');
      expect(packet.src, 'qwen');
      expect(packet.eventId, isNull);
      expect(packet.turnId, isNull);
      expect(packet.finalValue, isNull);
      expect(packet.audioSpan, isNull);
      expect(packet.extraFields, isEmpty);
    });

    test('a missing required field is rejected with a FormatException', () {
      final json = _eventJson()..remove('sid');
      expect(
        () => EventPacket.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('sid'),
          ),
        ),
      );
    });

    test('correlation fields round-trip', () {
      final json = _eventJson()
        ..addAll({
          'event_id': 'e1',
          'turn_id': 't1',
          'response_id': 'r9',
          'segment_id': 'seg1',
          'producer_id': 'qwen',
          'revision': 3,
          'final': true,
          'config_revision': 7,
          'command_id': 'c1',
          'correlation_id': 'corr1',
          'audio_span': {'start_ms': 10, 'end_ms': 60},
        });
      final packet = EventPacket.fromJson(json);
      expect(packet.eventId, 'e1');
      expect(packet.turnId, 't1');
      expect(packet.responseId, 'r9');
      expect(packet.revision, 3);
      expect(packet.finalValue, isTrue);
      expect(packet.configRevision, 7);
      expect(packet.audioSpan?.startMs, 10);
      expect(packet.audioSpan?.endMs, 60);
      expect(packet.toJson()['audio_span'], {'start_ms': 10, 'end_ms': 60});
    });

    test('unknown fields are preserved and re-emitted', () {
      final json = _eventJson()
        ..addAll({
          'x_future_field': {'nested': true},
          'x_counter': 12,
        });
      final packet = EventPacket.fromJson(json);
      expect(
        packet.extraFields.keys,
        containsAll(['x_future_field', 'x_counter']),
      );
      final encoded = packet.toJson();
      expect(encoded['x_future_field'], {'nested': true});
      expect(encoded['x_counter'], 12);
      final again = EventPacket.fromJson(encoded);
      expect(again.extraFields['x_future_field'], {'nested': true});
    });

    test('a declared field wins over an unknown-field entry', () {
      final json = _eventJson()..addAll({'seq': 99, 'x_note': 'kept'});
      final packet = EventPacket.fromJson(json);
      expect(packet.seq, 99);
      expect(packet.extraFields, {'x_note': 'kept'});
      expect(packet.toJson()['seq'], 99);
    });

    test('the standalone envelope definition parses required fields', () {
      final envelope = Envelope.fromJson({
        'sid': 's1',
        'ttl': 1,
        'epoch': 0,
        'seq': 0,
        'ts': 1,
        'type': 'event',
        'kind': 'notice',
        'src': 'router',
      });
      expect(envelope.type, 'event');
      expect(envelope.kind, 'notice');
      expect(envelope.extraFields, isEmpty);
    });
  });

  group('audio', () {
    test('the stream descriptor round-trips including unknown fields', () {
      final json = <String, Object?>{
        'stream_id': 'mic',
        'role': 'mic',
        'codec': 'pcm_s16le',
        'sample_rate': 16000,
        'channels': 1,
        'frame_ms': 20,
        'framing': 'raw',
        'bitrate': 256000,
        'x_note': 'keep',
      };
      final descriptor = AudioDescriptor.fromJson(json);
      expect(descriptor.streamId, 'mic');
      expect(descriptor.sampleRate, 16000);
      expect(descriptor.frameMs, 20);
      expect(descriptor.bitrate, 256000);
      expect(descriptor.extraFields, {'x_note': 'keep'});

      final again = AudioDescriptor.fromJson(descriptor.toJson());
      expect(again.streamId, 'mic');
      expect(again.codec, 'pcm_s16le');
      expect(again.extraFields, {'x_note': 'keep'});
    });

    test('an unsupported codec or sample rate is rejected', () {
      final json = <String, Object?>{
        'stream_id': 'mic',
        'role': 'mic',
        'codec': 'aac',
        'sample_rate': 16000,
        'channels': 1,
        'frame_ms': 20,
        'framing': 'raw',
      };
      expect(() => AudioDescriptor.fromJson(json), throwsFormatException);
      json['codec'] = 'opus';
      json['sample_rate'] = 44100;
      expect(() => AudioDescriptor.fromJson(json), throwsFormatException);
    });

    test('audio data travels as base64 and becomes bytes', () {
      final bytes = Uint8List.fromList(<int>[1, 2, 3, 250]);
      final json = _audioJson()
        ..addAll({'data': base64Encode(bytes), 'speech': true});
      final packet = AudioPacket.fromJson(json);
      expect(packet.data, bytes);
      expect(packet.speech, isTrue);
      expect(packet.toJson()['data'], base64Encode(bytes));
      expect(packet.toJson()['speech'], isTrue);
    });

    test('the start packet carries the descriptor', () {
      final json = _audioJson(kind: 'start')
        ..['descriptor'] = {
          'stream_id': 'mic',
          'role': 'mic',
          'codec': 'pcm_s16le',
          'sample_rate': 48000,
          'channels': 2,
          'frame_ms': 10,
          'framing': 'raw',
        };
      final packet = AudioPacket.fromJson(json);
      expect(packet.kind, 'start');
      expect(packet.descriptor?.sampleRate, 48000);
      expect(packet.descriptor?.toJson()['channels'], 2);
    });

    test('a wrong type constant is rejected', () {
      final json = _audioJson()..['type'] = 'event';
      expect(() => AudioPacket.fromJson(json), throwsFormatException);
    });
  });

  group('event', () {
    test('attachments round-trip with inline data and unknown fields', () {
      final json = _eventJson(kind: 'text.input')
        ..addAll({
          'payload': {
            'text': 'Hello',
            'options': {'language': 'en'},
          },
          'attachments': [
            {
              'id': 'a1',
              'mime': 'text/plain',
              'size': 5,
              'data': base64Encode(utf8.encode('Hello')),
              'x_attachment_note': 'keep',
            },
            {
              'id': 'a2',
              'mime': 'image/png',
              'size': 1200,
              'uri': 'file:///tmp/a.png',
            },
          ],
        });
      final packet = EventPacket.fromJson(json);
      expect(packet.payload?['text'], 'Hello');
      expect(packet.attachments, hasLength(2));
      expect(packet.attachments!.first.data, utf8.encode('Hello'));
      expect(packet.attachments!.first.extraFields, {
        'x_attachment_note': 'keep',
      });
      expect(packet.attachments!.last.uri, 'file:///tmp/a.png');
      expect(packet.attachments!.last.data, isNull);

      final encoded = packet.toJson();
      final again = EventPacket.fromJson(encoded);
      expect(again.payload?['options'], {'language': 'en'});
      expect(again.attachments, hasLength(2));
      expect(again.attachments!.first.data, utf8.encode('Hello'));
      expect(again.attachments!.last.uri, 'file:///tmp/a.png');
    });

    test('unknown event names are tolerated', () {
      final packet = EventPacket.fromJson(_eventJson(kind: 'plugin.custom'));
      expect(packet.kind, 'plugin.custom');
      expect(packet.toJson()['kind'], 'plugin.custom');
    });

    test('the catalog exposes the Stage 1 names', () {
      expect(EventKinds.textInput, 'text.input');
      expect(EventKinds.cancel, 'cancel');
      expect(EventKinds.pluginEvent, 'plugin.event');
      expect(EventKinds.values, contains('session.started'));
      expect(EventKinds.values, hasLength(34));
    });
  });

  group('copyWith', () {
    test('replaces fields and can clear a nullable field', () {
      final packet = EventPacket.fromJson(
        _eventJson()..addAll({'turn_id': 't1', 'x_note': 'kept'}),
      );
      final changed = packet.copyWith(seq: 18, turnId: null);
      expect(changed.seq, 18);
      expect(changed.turnId, isNull);
      expect(changed.extraFields, {'x_note': 'kept'});
      expect(changed.sid, packet.sid);
      expect(changed.type, 'event');
    });

    test('keeps the type constant', () {
      final packet = AudioPacket.fromJson(_audioJson());
      final changed = packet.copyWith(ttl: 2);
      expect(changed.type, 'audio');
      expect(changed.ttl, 2);
    });
  });

  group('node contract', () {
    test('port types map to and from the wire names', () {
      expect(PortType.fromWireName('audio'), PortType.audio);
      expect(PortType.fromWireName('event'), PortType.event);
      expect(PortType.fromWireName('video'), isNull);
      expect(PortType.audio.wireName, 'audio');
    });

    test('unbounded queues are forbidden', () {
      expect(() => NodeExecution(queueSize: 0), throwsA(isA<AssertionError>()));
      expect(const NodeExecution().queueSize, greaterThan(0));
      expect(const RetryPolicy().retries, isFalse);
      expect(const RetryPolicy(maxAttempts: 3).retries, isTrue);
    });

    test('a node implements the contract without the router', () async {
      final node = _EchoNode();
      expect(node.inputs.single.type, PortType.audio);
      expect(node.supportedEvents, isEmpty);
      final packet = AudioPacket.fromJson(_audioJson());
      final session = _Session(node.id);
      await node.onPacket(packet, session);
      expect(node.received, same(packet));
      expect(session.sid, node.id);
    });
  });
}

final class _EchoNode implements Node {
  Object? received;

  @override
  String get id => 'echo';

  @override
  String get kind => 'echo';

  @override
  List<PortSpec> get inputs => const <PortSpec>[
    PortSpec('audio_in', PortType.audio),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => const SettingsRef('nodes.echo');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => const NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    received = packet;
  }
}

final class _Session implements SessionHandle {
  _Session(this.sid);

  @override
  final String sid;

  @override
  int get epoch => 0;
}
