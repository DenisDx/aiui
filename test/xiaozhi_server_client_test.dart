// Xiaozhi device endpoints: request shape, parsing and typed failures.

import 'dart:convert';

import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/server/server_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

const Map<String, Object?> _bindSample = <String, Object?>{
  'ok': true,
  'device_id': 'dev-1',
  'mac': '02:00:00:00:00:01',
};

const Map<String, Object?> _devicesSample = <String, Object?>{
  'ok': true,
  'devices': <Object?>[
    <String, Object?>{
      'mac': '02:00:00:00:00:01',
      'client_id': 'client-1',
      'last_seen_at': '2026-12-11T10:00:00Z',
      'tokens_used': 42,
      'multi_account': true,
      'shared': false,
    },
    <String, Object?>{
      'mac': '02:00:00:00:00:02',
      'last_seen_at': null,
      'tokens_used': 0,
      'multi_account': false,
      'shared': true,
    },
    <String, Object?>{'mac': '02:00:00:00:00:03'},
  ],
};

AiuiServerClient _client(FakeHttpClient http) => AiuiServerClient(
  origin: Uri.parse('https://server.test'),
  apiToken: _token,
  httpClient: http,
);

void main() {
  group('Xiaozhi endpoints', () {
    test('bindDevice posts only the MAC credential', () async {
      final http = FakeHttpClient((_) => jsonResponse(_bindSample));
      final result = await _client(
        http,
      ).bindDevice(mac: '  02:00:00:00:00:0A  ');

      expect(result.deviceId, 'dev-1');
      expect(result.mac, '02:00:00:00:00:01');
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/xiaozhi/bind');
      expect(request.headers['Authorization'], 'Bearer $_token');
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      expect(body, <String, Object?>{'mac': '02:00:00:00:00:0a'});
    });

    test('bindDevice posts only the code credential', () async {
      final http = FakeHttpClient((_) => jsonResponse(_bindSample));
      await _client(http).bindDevice(code: ' 123456 ');

      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/xiaozhi/bind');
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      expect(body, <String, Object?>{'code': '123456'});
    });

    test('bindDevice posts a share_code and exposes shared', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          ..._bindSample,
          'shared': true,
        }),
      );
      final result = await _client(http).bindDevice(shareCode: ' 654321 ');

      expect(result.shared, isTrue);
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/xiaozhi/bind');
      expect(
        jsonDecode(request.body!) as Map<String, Object?>,
        <String, Object?>{'share_code': '654321'},
      );
    });

    test('bindDevice defaults shared to false for ordinary binds', () async {
      final http = FakeHttpClient((_) => jsonResponse(_bindSample));
      final result = await _client(http).bindDevice(mac: '02:00:00:00:00:01');
      expect(result.shared, isFalse);
    });

    test('bindDevice rejects zero or multiple credentials', () async {
      final http = FakeHttpClient((_) => jsonResponse(_bindSample));
      final client = _client(http);

      expect(() => client.bindDevice(), throwsArgumentError);
      expect(
        () => client.bindDevice(code: '123456', mac: '02:00:00:00:00:01'),
        throwsArgumentError,
      );
      expect(
        () => client.bindDevice(
          code: '123456',
          mac: '02:00:00:00:00:01',
          shareCode: '654321',
        ),
        throwsArgumentError,
      );
      expect(
        () => client.bindDevice(code: '123456', shareCode: '654321'),
        throwsArgumentError,
      );
      expect(http.requests, isEmpty);
    });

    test('bindDevice surfaces DEVICE_NOT_FOUND as a typed error', () async {
      final http = FakeHttpClient(
        (_) => errorResponse(
          'DEVICE_NOT_FOUND',
          'The device has not contacted the server.',
          status: 404,
        ),
      );

      await expectLater(
        _client(http).bindDevice(mac: '02:00:00:00:00:01'),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'DEVICE_NOT_FOUND')
              .having((error) => error.kind, 'kind', AiuiServerErrorKind.server)
              .having((error) => error.statusCode, 'status', 404),
        ),
      );
    });

    test('fetchDevices parses tokens_used and defaults to zero', () async {
      final http = FakeHttpClient((_) => jsonResponse(_devicesSample));
      final devices = await _client(http).fetchDevices();

      expect(devices, hasLength(3));
      expect(devices.first.mac, '02:00:00:00:00:01');
      expect(devices.first.clientId, 'client-1');
      expect(devices.first.lastSeenAt, DateTime.utc(2026, 12, 11, 10));
      expect(devices.first.tokensUsed, 42);
      expect(devices.first.multiAccount, isTrue);
      expect(devices.first.shared, isFalse);
      expect(devices[1].clientId, isNull);
      expect(devices[1].lastSeenAt, isNull);
      expect(devices[1].tokensUsed, 0);
      expect(devices[1].multiAccount, isFalse);
      expect(devices[1].shared, isTrue);
      expect(devices[2].lastSeenAt, isNull);
      expect(devices[2].tokensUsed, 0);
      expect(devices[2].multiAccount, isNull);
      expect(devices[2].shared, isFalse);
      expect(http.requests.single.method, 'GET');
      expect(http.requests.single.url.path, '/api/v1/xiaozhi/devices');
      expect(http.requests.single.headers['Authorization'], 'Bearer $_token');
    });

    test('fetchDevices rejects a response without a devices list', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await expectLater(
        _client(http).fetchDevices(),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.kind,
            'kind',
            AiuiServerErrorKind.protocol,
          ),
        ),
      );
    });

    test('shareDevice posts the normalized MAC and returns share_code', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'share_code': '654321',
        }),
      );
      final code = await _client(http).shareDevice('  02:00:00:00:00:0A ');

      expect(code, '654321');
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/xiaozhi/share');
      expect(request.headers['Authorization'], 'Bearer $_token');
      expect(
        jsonDecode(request.body!) as Map<String, Object?>,
        <String, Object?>{'mac': '02:00:00:00:00:0a'},
      );
    });

    test('fetchSharedDevices parses the shared list from its endpoint', () async {
      final http = FakeHttpClient((_) => jsonResponse(_devicesSample));
      final devices = await _client(http).fetchSharedDevices();

      expect(devices, hasLength(3));
      expect(devices.first.mac, '02:00:00:00:00:01');
      expect(devices.first.tokensUsed, 42);
      expect(http.requests.single.method, 'GET');
      expect(http.requests.single.url.path, '/api/v1/xiaozhi/shared');
      expect(http.requests.single.headers['Authorization'], 'Bearer $_token');
    });

    test('fetchSharedDevices rejects a response without a devices list', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await expectLater(
        _client(http).fetchSharedDevices(),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.kind,
            'kind',
            AiuiServerErrorKind.protocol,
          ),
        ),
      );
    });

    test('setMultiAccount PUTs enabled and returns multi_account', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'mac': '02:00:00:00:00:01',
          'multi_account': true,
        }),
      );
      final result = await _client(
        http,
      ).setMultiAccount('  02:00:00:00:00:0A ', true);

      expect(result, isTrue);
      final request = http.requests.single;
      expect(request.method, 'PUT');
      expect(request.url.pathSegments, <String>[
        'api',
        'v1',
        'xiaozhi',
        'devices',
        '02:00:00:00:00:0a',
        'multi-account',
      ]);
      expect(
        jsonDecode(request.body!) as Map<String, Object?>,
        <String, Object?>{'enabled': true},
      );
    });

    test('setMultiAccount rejects a response without multi_account', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await expectLater(
        _client(http).setMultiAccount('02:00:00:00:00:01', false),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.kind,
            'kind',
            AiuiServerErrorKind.protocol,
          ),
        ),
      );
    });

    test('removeDevice sends DELETE for the normalized MAC', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );
      await _client(http).removeDevice('02:00:00:00:00:01');

      final request = http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.pathSegments, <String>[
        'api',
        'v1',
        'xiaozhi',
        'devices',
        '02:00:00:00:00:01',
      ]);
      expect(request.headers['Authorization'], 'Bearer $_token');
    });

    test('removeDevice surfaces DEVICE_NOT_FOUND as a typed error', () async {
      final http = FakeHttpClient(
        (_) =>
            errorResponse('DEVICE_NOT_FOUND', 'Unknown device.', status: 404),
      );

      await expectLater(
        _client(http).removeDevice('02:00:00:00:00:09'),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'DEVICE_NOT_FOUND')
              .having((error) => error.statusCode, 'status', 404),
        ),
      );
    });

    test('fetchConnectLog parses entries and tolerates omitted fields', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'entries': <Object?>[
            <String, Object?>{
              'device_id': '02:00:00:00:00:01',
              'checked_account_ids': <Object?>['acctA', 'acctB'],
              'stt_transcript': 'turn on the light',
              'voices': <Object?>['voice-1', 'voice-2'],
              'routed_account_id': 'acctB',
              'reason': null,
              'attempted_at': '2026-12-11T10:00:00Z',
            },
            <String, Object?>{
              'device_id': '02:00:00:00:00:02',
              'stt_transcript': null,
              'routed_account_id': null,
              'reason': 'stt_not_configured',
            },
          ],
        }),
      );
      final entries = await _client(http).fetchConnectLog();

      expect(entries, hasLength(2));
      expect(entries.first.deviceId, '02:00:00:00:00:01');
      expect(entries.first.checkedAccountIds, <String>['acctA', 'acctB']);
      expect(entries.first.sttTranscript, 'turn on the light');
      expect(entries.first.voices, <String>['voice-1', 'voice-2']);
      expect(entries.first.routedAccountId, 'acctB');
      expect(entries.first.reason, isNull);
      expect(entries.first.attemptedAt, DateTime.utc(2026, 12, 11, 10));
      expect(entries[1].deviceId, '02:00:00:00:00:02');
      expect(entries[1].checkedAccountIds, isEmpty);
      expect(entries[1].voices, isEmpty);
      expect(entries[1].sttTranscript, isNull);
      expect(entries[1].routedAccountId, isNull);
      expect(entries[1].reason, 'stt_not_configured');
      expect(entries[1].attemptedAt, isNull);
      expect(http.requests.single.method, 'GET');
      expect(http.requests.single.url.path, '/api/v1/xiaozhi/connect-log');
      expect(http.requests.single.headers['Authorization'], 'Bearer $_token');
    });

    test('fetchConnectLog rejects a response without an entries list', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await expectLater(
        _client(http).fetchConnectLog(),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.kind,
            'kind',
            AiuiServerErrorKind.protocol,
          ),
        ),
      );
    });
  });
}
