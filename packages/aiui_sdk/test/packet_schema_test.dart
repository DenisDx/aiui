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

Map<String, Object?> _descriptorJson() => {
  'stream_id': 'mic',
  'role': 'mic',
  'codec': 'pcm_s16le',
  'sample_rate': 16000,
  'channels': 1,
  'frame_ms': 20,
  'framing': 'raw',
};

/// A complete audio packet in the wire shape of SPEC 4.2 / SPEC_.md:
/// `start` carries the descriptor, `data`/`end` carry top-level `stream_id`;
/// every packet carries `frame_ts`.
Map<String, Object?> _audioJson({String kind = 'data'}) {
  final json = <String, Object?>{
    'sid': 's1',
    'ttl': 5,
    'epoch': 4,
    'seq': 17,
    'ts': 1764600000000,
    'src': 'snd',
    'type': 'audio',
    'kind': kind,
    'frame_ts': kind == 'start' ? 0 : 20,
  };
  if (kind == 'start') {
    json['descriptor'] = _descriptorJson();
  } else {
    json['stream_id'] = 'mic';
  }
  return json;
}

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
      expect(packet.turnIdPresent, isNull);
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

    test('correlation fields round-trip completely', () {
      final json = _eventJson(kind: 'transcript.final')
        ..addAll({
          'event_id': 'e1',
          'turn_id': 't1',
          'response_id': 'r9',
          'segment_id': 'seg1',
          'producer_id': 'qwen_live_sound_llm',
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
      expect(packet.segmentId, 'seg1');
      expect(packet.producerId, 'qwen_live_sound_llm');
      expect(packet.revision, 3);
      expect(packet.finalValue, isTrue);
      expect(packet.configRevision, 7);
      expect(packet.commandId, 'c1');
      expect(packet.correlationId, 'corr1');
      expect(packet.audioSpan?.startMs, 10);
      expect(packet.audioSpan?.endMs, 60);
      // Every correlation field survives serialization, not only audio_span.
      expect(packet.toJson(), equals(json));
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

  group('explicit null', () {
    test('optional non-nullable fields reject an explicit null', () {
      final cases = <Map<String, Object?>>[
        _audioJson()..['speech'] = null,
        _audioJson()..['revision'] = null,
        _audioJson()..['descriptor'] = null,
        _audioJson()..['data'] = null,
        _audioJson()..['stream_id'] = null,
        _eventJson()..['attachments'] = null,
        _eventJson()..['payload'] = null,
      ];
      for (final json in cases) {
        final packet = json['type'] == 'audio'
            ? () => AudioPacket.fromJson(json)
            : () => EventPacket.fromJson(json);
        expect(
          packet,
          throwsA(isA<FormatException>()),
          reason: 'explicit null must not be treated as absence: $json',
        );
      }
    });

    test('absent optional fields stay absent on the wire', () {
      final packet = AudioPacket.fromJson(_audioJson());
      expect(packet.toJson().containsKey('speech'), isFalse);
      expect(packet.toJson().containsKey('revision'), isFalse);
    });

    test('an explicitly nullable field keeps its serialized presence', () {
      final absent = EventPacket.fromJson(_eventJson());
      expect(absent.turnId, isNull);
      expect(absent.turnIdPresent, isNull);
      expect(absent.toJson().containsKey('turn_id'), isFalse);

      final explicitNull = EventPacket.fromJson(
        _eventJson()..['turn_id'] = null,
      );
      expect(explicitNull.turnId, isNull);
      expect(explicitNull.turnIdPresent, isTrue);
      expect(explicitNull.toJson().containsKey('turn_id'), isTrue);
      expect(explicitNull.toJson()['turn_id'], isNull);

      final valued = EventPacket.fromJson(_eventJson()..['turn_id'] = 't1');
      expect(valued.turnId, 't1');
      expect(valued.turnIdPresent, isTrue);
      expect(valued.toJson()['turn_id'], 't1');
      expect(valued.toJson(), equals(_eventJson()..['turn_id'] = 't1'));
    });

    test('copyWith keeps explicit-null presence controllable', () {
      final valued = EventPacket.fromJson(_eventJson()..['turn_id'] = 't1');
      final cleared = valued.copyWith(turnId: null);
      expect(cleared.turnId, isNull);
      expect(cleared.toJson().containsKey('turn_id'), isFalse);

      final explicit = valued.copyWith(turnId: null, turnIdPresent: true);
      expect(explicit.toJson().containsKey('turn_id'), isTrue);
      expect(explicit.toJson()['turn_id'], isNull);

      final set = EventPacket.fromJson(_eventJson()).copyWith(turnId: 't2');
      expect(set.toJson()['turn_id'], 't2');
    });
  });

  group('turn_id presence', () {
    Map<String, Object?> encoded({String? turnId, bool? present}) =>
        EventPacket(
          sid: 's1',
          ttl: 1,
          epoch: 0,
          seq: 0,
          ts: 1,
          src: 'n',
          kind: 'notice',
          turnId: turnId,
          turnIdPresent: present,
        ).toJson();

    test('constructor presence states serialize canonically', () {
      expect(encoded().containsKey('turn_id'), isFalse);
      expect(
        encoded(turnId: null, present: false).containsKey('turn_id'),
        isFalse,
      );
      expect(encoded(turnId: 't1'), containsPair('turn_id', 't1'));
      // A false flag never hides a non-null value (N5).
      expect(
        encoded(turnId: 't1', present: false),
        containsPair('turn_id', 't1'),
      );
      expect(
        encoded(turnId: null, present: true),
        containsPair('turn_id', null),
      );
    });

    test('copying an explicit-null packet with unrelated changes', () {
      final explicitNull = EventPacket.fromJson(
        _eventJson()..['turn_id'] = null,
      );
      final changed = explicitNull.copyWith(seq: 18);
      expect(changed.seq, 18);
      expect(changed.turnId, isNull);
      expect(changed.turnIdPresent, isTrue);
      expect(changed.toJson().containsKey('turn_id'), isTrue);
      expect(changed.toJson()['turn_id'], isNull);

      final cleared = explicitNull.copyWith(turnId: null);
      expect(cleared.turnIdPresent, isFalse);
      expect(cleared.toJson().containsKey('turn_id'), isFalse);
    });

    test('a false presence parameter does not drop a copied value', () {
      final valued = EventPacket.fromJson(_eventJson()..['turn_id'] = 't1');
      final changed = valued.copyWith(turnIdPresent: false);
      expect(changed.turnId, 't1');
      expect(changed.turnIdPresent, isFalse);
      expect(changed.toJson(), containsPair('turn_id', 't1'));

      final explicit = valued.copyWith(turnId: null, turnIdPresent: false);
      expect(explicit.turnId, isNull);
      expect(explicit.toJson().containsKey('turn_id'), isFalse);
    });
  });

  group('audio', () {
    test('a spec-shaped start packet round-trips', () {
      final json = _audioJson(kind: 'start');
      final packet = AudioPacket.fromJson(json);
      expect(packet.kind, 'start');
      expect(packet.frameTs, 0);
      expect(packet.streamId, isNull);
      expect(packet.descriptor?.streamId, 'mic');
      expect(packet.toJson(), equals(json));
    });

    test('a spec-shaped data packet round-trips', () {
      final bytes = Uint8List.fromList(<int>[1, 2, 3, 250]);
      final json = _audioJson()
        ..['data'] = base64Encode(bytes)
        ..['speech'] = true;
      final packet = AudioPacket.fromJson(json);
      expect(packet.streamId, 'mic');
      expect(packet.frameTs, 20);
      expect(packet.data, bytes);
      expect(packet.speech, isTrue);
      expect(packet.toJson(), equals(json));
    });

    test('a spec-shaped end packet round-trips', () {
      final json = _audioJson(kind: 'end')..['final'] = true;
      final packet = AudioPacket.fromJson(json);
      expect(packet.kind, 'end');
      expect(packet.streamId, 'mic');
      expect(packet.toJson(), equals(json));
    });

    test('continuation packets require a top-level stream_id', () {
      for (final kind in <String>['data', 'end']) {
        final json = _audioJson(kind: kind)..remove('stream_id');
        expect(
          () => AudioPacket.fromJson(json),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('stream_id'),
            ),
          ),
          reason: '$kind without stream_id must be rejected',
        );
      }
    });

    test('a wrong-type stream_id is rejected', () {
      final json = _audioJson()..['stream_id'] = 42;
      expect(() => AudioPacket.fromJson(json), throwsFormatException);
    });

    test('descriptor and top-level stream_id must agree', () {
      final json = _audioJson(kind: 'start')..['stream_id'] = 'tts';
      expect(
        () => AudioPacket.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('equal'),
          ),
        ),
      );
      // Agreement is accepted.
      final agreed = _audioJson(kind: 'start')..['stream_id'] = 'mic';
      final packet = AudioPacket.fromJson(agreed);
      expect(packet.streamId, 'mic');
      expect(packet.descriptor?.streamId, 'mic');
      expect(packet.toJson(), equals(agreed));
    });

    test('the start packet requires a descriptor and frame_ts 0', () {
      final noDescriptor = _audioJson(kind: 'start')..remove('descriptor');
      expect(
        () => AudioPacket.fromJson(noDescriptor),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('descriptor'),
          ),
        ),
      );
      final movedFrame = _audioJson(kind: 'start')..['frame_ts'] = 20;
      expect(
        () => AudioPacket.fromJson(movedFrame),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('frame_ts'),
          ),
        ),
      );
    });

    test('frame_ts is required, integer and independent of ts', () {
      final missing = _audioJson()..remove('frame_ts');
      expect(() => AudioPacket.fromJson(missing), throwsFormatException);

      final wrongType = _audioJson()..['frame_ts'] = '20';
      expect(() => AudioPacket.fromJson(wrongType), throwsFormatException);

      final json = _audioJson()
        ..['ts'] = 1764600000000
        ..['frame_ts'] = 40;
      final packet = AudioPacket.fromJson(json);
      expect(packet.ts, 1764600000000, reason: 'ts stays the creation time');
      expect(packet.frameTs, 40, reason: 'frame_ts is the frame position');
      expect(packet.toJson()['ts'], 1764600000000);
      expect(packet.toJson()['frame_ts'], 40);
    });

    test('the stream descriptor round-trips including unknown fields', () {
      final json = <String, Object?>{
        ..._descriptorJson(),
        'bitrate': 256000,
        'x_note': 'keep',
      };
      final descriptor = AudioDescriptor.fromJson(json);
      expect(descriptor.streamId, 'mic');
      expect(descriptor.bitrate, 256000);
      expect(descriptor.extraFields, {'x_note': 'keep'});

      final again = AudioDescriptor.fromJson(descriptor.toJson());
      expect(again.streamId, 'mic');
      expect(again.codec, 'pcm_s16le');
      expect(again.extraFields, {'x_note': 'keep'});
    });

    test('an unsupported codec or sample rate is rejected', () {
      final json = <String, Object?>{..._descriptorJson(), 'codec': 'aac'};
      expect(() => AudioDescriptor.fromJson(json), throwsFormatException);
      json['codec'] = 'opus';
      json['sample_rate'] = 44100;
      expect(() => AudioDescriptor.fromJson(json), throwsFormatException);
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
      expect(encoded, equals(json));
    });

    test('invalid base64 and wrong-type data are rejected', () {
      final invalid = _audioJson()..['data'] = 'not base64!!';
      expect(
        () => AudioPacket.fromJson(invalid),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('base64'),
          ),
        ),
      );
      final wrongType = _audioJson()..['data'] = 123;
      expect(
        () => AudioPacket.fromJson(wrongType),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('base64 string'),
          ),
        ),
      );
      final attachment = _eventJson(kind: 'attachment.added')
        ..['attachments'] = [
          {'id': 'a1', 'mime': 'text/plain', 'size': 1, 'data': '%%%'},
        ];
      expect(() => EventPacket.fromJson(attachment), throwsFormatException);
    });

    test('unknown event names are tolerated', () {
      final packet = EventPacket.fromJson(_eventJson(kind: 'plugin.custom'));
      expect(packet.kind, 'plugin.custom');
      expect(packet.toJson()['kind'], 'plugin.custom');
    });

    test('the catalog exposes the Stage 1 names', () {
      expect(EventKinds.textInput, 'text.input');
      expect(EventKinds.textNote, 'text.note');
      expect(EventKinds.cancel, 'cancel');
      expect(EventKinds.pluginEvent, 'plugin.event');
      expect(EventKinds.values, contains('session.started'));
      expect(EventKinds.values, hasLength(35));
    });
  });

  group('Packet interface', () {
    test('generic code reads correlation fields without downcasting', () {
      final json = _eventJson(kind: 'transcript.final')
        ..addAll({
          'event_id': 'e1',
          'turn_id': 't1',
          'response_id': 'r9',
          'segment_id': 'seg1',
          'producer_id': 'qwen_live_sound_llm',
          'revision': 3,
          'final': true,
          'config_revision': 7,
          'command_id': 'c1',
          'correlation_id': 'corr1',
          'audio_span': {'start_ms': 10, 'end_ms': 60},
        });
      final Packet packet = EventPacket.fromJson(json);
      expect(packet.eventId, 'e1');
      expect(packet.turnId, 't1');
      expect(packet.responseId, 'r9');
      expect(packet.segmentId, 'seg1');
      expect(packet.producerId, 'qwen_live_sound_llm');
      expect(packet.revision, 3);
      expect(packet.finalValue, isTrue);
      expect(packet.configRevision, 7);
      expect(packet.commandId, 'c1');
      expect(packet.correlationId, 'corr1');
      expect(packet.audioSpan?.startMs, 10);
      expect(packet.ts, 1764600000000);
      expect(packet.extraFields, isEmpty);

      final Packet audio = AudioPacket.fromJson(_audioJson());
      expect(audio.type, 'audio');
      expect(audio.eventId, isNull);
      expect(audio.audioSpan, isNull);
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
      expect(changed.frameTs, 20);
    });
  });

  group('schema validation', () {
    test('an attachment requires exactly one of uri and data on the wire', () {
      final both = <String, Object?>{
        'id': 'a1',
        'mime': 'text/plain',
        'size': 1,
        'uri': 'file:///tmp/a',
        'data': base64Encode(<int>[1]),
      };
      final neither = <String, Object?>{
        'id': 'a1',
        'mime': 'text/plain',
        'size': 1,
      };
      for (final json in <Map<String, Object?>>[both, neither]) {
        expect(
          () => Attachment.fromJson(json),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('exactly one'),
            ),
          ),
          reason: '$json must be rejected',
        );
      }

      final uriOnly = <String, Object?>{
        'id': 'a1',
        'mime': 'text/plain',
        'size': 1,
        'uri': 'file:///tmp/a',
      };
      final dataOnly = <String, Object?>{
        'id': 'a2',
        'mime': 'text/plain',
        'size': 1,
        'data': base64Encode(<int>[1]),
      };
      expect(Attachment.fromJson(uriOnly).uri, 'file:///tmp/a');
      expect(Attachment.fromJson(dataOnly).data, <int>[1]);
    });

    test('EventPacket.fromJson validates every attachment', () {
      final json = _eventJson(kind: 'text.input')
        ..['attachments'] = <Object?>[
          <String, Object?>{'id': 'a1', 'mime': 'text/plain', 'size': 1},
        ];
      expect(
        () => EventPacket.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('exactly one'),
          ),
        ),
      );
    });

    test('programmatic attachments are validated by validate()', () {
      final neither = const Attachment(id: 'a1', mime: 'text/plain', size: 1);
      final both = Attachment(
        id: 'a2',
        mime: 'text/plain',
        size: 1,
        uri: 'file:///tmp/a',
        data: Uint8List.fromList(<int>[1]),
      );
      expect(neither.validate, throwsFormatException);
      expect(both.validate, throwsFormatException);

      final packet = EventPacket(
        sid: 's1',
        ttl: 1,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'chat',
        kind: 'text.input',
        attachments: <Attachment>[neither],
      );
      expect(packet.validate, throwsFormatException);
    });

    test(
      'audio cross-field and numeric rules apply to constructed packets',
      () {
        final startWithoutDescriptor = AudioPacket(
          sid: 's1',
          ttl: 5,
          epoch: 0,
          seq: 1,
          ts: 1,
          src: 'snd',
          kind: 'start',
          frameTs: 0,
        );
        expect(startWithoutDescriptor.validate, throwsFormatException);

        final negativeTtl = AudioPacket(
          sid: 's1',
          ttl: -1,
          epoch: 0,
          seq: 1,
          ts: 1,
          src: 'snd',
          kind: 'start',
          frameTs: 0,
          descriptor: AudioDescriptor.fromJson(_descriptorJson()),
        );
        expect(negativeTtl.validate, throwsFormatException);

        final negativeFrame = AudioPacket(
          sid: 's1',
          ttl: 5,
          epoch: 0,
          seq: 1,
          ts: 1,
          src: 'snd',
          kind: 'data',
          streamId: 'mic',
          frameTs: -1,
          data: Uint8List.fromList(<int>[1]),
        );
        expect(negativeFrame.validate, throwsFormatException);
      },
    );

    test('descriptor enumerations apply to constructed values', () {
      final descriptor = AudioDescriptor(
        streamId: 'mic',
        role: 'mic',
        codec: 'aac',
        sampleRate: 16000,
        channels: 1,
        frameMs: 20,
        framing: 'raw',
      );
      expect(descriptor.validate, throwsFormatException);
    });

    test('a valid constructed packet passes validate()', () {
      final packet = AudioPacket(
        sid: 's1',
        ttl: 5,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'snd',
        kind: 'start',
        frameTs: 0,
        descriptor: AudioDescriptor.fromJson(_descriptorJson()),
      );
      expect(packet.validate, returnsNormally);
    });
  });

  group('node contract', () {
    test('port types map to and from the wire names', () {
      expect(PortType.fromWireName('audio'), PortType.audio);
      expect(PortType.fromWireName('event'), PortType.event);
      expect(PortType.fromWireName('video'), isNull);
      expect(PortType.audio.wireName, 'audio');
    });

    test('invalid construction throws ArgumentError in every mode', () {
      expect(() => PortSpec('', PortType.audio), throwsArgumentError);
      expect(() => PortSpec('a.b', PortType.audio), throwsArgumentError);
      expect(() => SettingsRef(''), throwsArgumentError);
      expect(() => RetryPolicy(maxAttempts: 0), throwsArgumentError);
      expect(() => RetryPolicy(backoffFactor: 0.5), throwsArgumentError);
      expect(() => RetryPolicy(backoffFactor: double.nan), throwsArgumentError);
      expect(() => NodeExecution(queueSize: 0), throwsArgumentError);
      expect(() => NodeExecution(queueSize: -1), throwsArgumentError);
    });

    test('valid construction keeps the documented defaults', () {
      expect(PortSpec('audio_in', PortType.audio).name, 'audio_in');
      expect(SettingsRef('nodes.echo').path, 'nodes.echo');
      expect(RetryPolicy.none.maxAttempts, 1);
      expect(RetryPolicy.none.retries, isFalse);
      expect(RetryPolicy(maxAttempts: 3).retries, isTrue);
      expect(RetryPolicy(backoffFactor: 2.0).backoffFactor, 2.0);
      expect(NodeExecution().queueSize, greaterThan(0));
      expect(NodeExecution().retry, same(RetryPolicy.none));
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
  String get type => 'echo';

  @override
  List<PortSpec> get inputs => <PortSpec>[PortSpec('audio_in', PortType.audio)];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => SettingsRef('nodes.echo');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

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
