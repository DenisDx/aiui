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
    },
    <String, Object?>{'mac': '02:00:00:00:00:02', 'last_seen_at': null},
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
    test('bindDevice posts the MAC and parses the bind result', () async {
      final http = FakeHttpClient((_) => jsonResponse(_bindSample));
      final result = await _client(http).bindDevice('02:00:00:00:00:01');

      expect(result.deviceId, 'dev-1');
      expect(result.mac, '02:00:00:00:00:01');
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/xiaozhi/bind');
      expect(request.headers['Authorization'], 'Bearer $_token');
      expect(
        (jsonDecode(request.body!) as Map<String, Object?>)['mac'],
        '02:00:00:00:00:01',
      );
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
        _client(http).bindDevice('02:00:00:00:00:01'),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'DEVICE_NOT_FOUND')
              .having((error) => error.kind, 'kind', AiuiServerErrorKind.server)
              .having((error) => error.statusCode, 'status', 404),
        ),
      );
    });

    test('fetchDevices parses null client id and last seen', () async {
      final http = FakeHttpClient((_) => jsonResponse(_devicesSample));
      final devices = await _client(http).fetchDevices();

      expect(devices, hasLength(3));
      expect(devices.first.mac, '02:00:00:00:00:01');
      expect(devices.first.clientId, 'client-1');
      expect(devices.first.lastSeenAt, DateTime.utc(2026, 12, 11, 10));
      expect(devices[1].clientId, isNull);
      expect(devices[1].lastSeenAt, isNull);
      expect(devices[2].lastSeenAt, isNull);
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
  });
}
