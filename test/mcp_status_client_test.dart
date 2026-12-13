// `GET /api/v1/mcp/status` parsing and protocol errors.

import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/server/server_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

AiuiServerClient _client(FakeHttpClient http) => AiuiServerClient(
  origin: Uri.parse('https://server.test'),
  apiToken: _token,
  httpClient: http,
);

const Map<String, Object?> _sampleStatus = <String, Object?>{
  'ok': true,
  'servers': <Object?>[
    <String, Object?>{
      'name': 'internal',
      'label': 'internal tools',
      'address': null,
      'status': 'connected',
      'error': null,
    },
    <String, Object?>{
      'name': 'search',
      'label': null,
      'address': 'https://search.example.com/mcp',
      'status': 'failed',
      'error': <String, Object?>{
        'code': 'MCP_TIMEOUT',
        'message': 'Timed out',
        'status': 503,
      },
    },
    <String, Object?>{
      'name': 'xiaozhi',
      'label': 'xiaozhi tools',
      'address': null,
      'status': 'unknown',
      'error': null,
    },
  ],
};

void main() {
  group('MCP status client', () {
    test('fetchMcpStatus parses every source and its error', () async {
      final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));

      final sources = await _client(http).fetchMcpStatus();

      expect(sources, hasLength(3));
      expect(sources[0].name, 'internal');
      expect(sources[0].label, 'internal tools');
      expect(sources[0].address, isNull);
      expect(sources[0].isConnected, isTrue);
      expect(sources[0].error, isNull);

      expect(sources[1].name, 'search');
      expect(sources[1].address, 'https://search.example.com/mcp');
      expect(sources[1].isFailed, isTrue);
      final error = sources[1].error;
      expect(error, isNotNull);
      expect(error!.code, 'MCP_TIMEOUT');
      expect(error.message, 'Timed out');
      expect(error.status, 503);

      expect(sources[2].name, 'xiaozhi');
      expect(sources[2].status, 'unknown');
      expect(sources[2].hidden, isFalse);

      final request = http.requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/mcp/status');
      expect(request.headers['Authorization'], 'Bearer $_token');
    });

    test('hidden covers disabled and unconfigured sources', () {
      const disabled = McpSourceStatus(name: 'a', status: 'disabled');
      const unconfigured = McpSourceStatus(name: 'b', status: 'unconfigured');
      const unknown = McpSourceStatus(name: 'c', status: 'unknown');

      expect(disabled.hidden, isTrue);
      expect(unconfigured.hidden, isTrue);
      expect(unknown.hidden, isFalse);
    });

    test('a missing servers list is a protocol error', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'ok': true}),
      );

      await expectLater(
        _client(http).fetchMcpStatus(),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'invalid_response')
              .having(
                (error) => error.kind,
                'kind',
                AiuiServerErrorKind.protocol,
              ),
        ),
      );
    });

    test('a non-object server entry is a protocol error', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'servers': <Object?>['not-an-object'],
        }),
      );

      await expectLater(
        _client(http).fetchMcpStatus(),
        throwsA(
          isA<AiuiServerException>().having(
            (error) => error.code,
            'code',
            'invalid_response',
          ),
        ),
      );
    });
  });
}
