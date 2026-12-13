// McpStatusController: lazy credentials, refresh, filtering and failures.

import 'package:aiui/server/mcp_status_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';
final Uri _origin = Uri.parse('https://server.test');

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
      'error': <String, Object?>{'code': 'MCP_TIMEOUT', 'message': 'Timed out'},
    },
    <String, Object?>{
      'name': 'off',
      'label': null,
      'address': 'https://off.example.com/mcp',
      'status': 'disabled',
      'error': null,
    },
    <String, Object?>{
      'name': 'pending',
      'label': null,
      'address': 'https://pending.example.com/mcp',
      'status': 'unconfigured',
      'error': null,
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

McpStatusController _controller(
  FakeHttpClient http, {
  bool withOrigin = true,
  String? token = _token,
}) => McpStatusController(
  resolveOrigin: () => withOrigin ? _origin : null,
  resolveApiToken: () => token,
  httpClient: http,
);

void main() {
  group('McpStatusController', () {
    test(
      'refresh loads every source and hides disabled/unconfigured',
      () async {
        final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
        final controller = _controller(http);
        addTearDown(controller.dispose);

        expect(controller.configured, isTrue);
        await controller.refresh();

        expect(controller.error, isNull);
        expect(controller.loading, isFalse);
        expect(controller.sources, hasLength(5));
        expect(controller.visibleSources.map((source) => source.name), <String>[
          'internal',
          'search',
          'xiaozhi',
        ]);
        expect(
          controller.visibleSources.map((source) => source.name),
          isNot(contains('off')),
        );
        expect(http.requests.single.url.path, '/api/v1/mcp/status');
      },
    );

    test('no origin performs no I/O and clears the state', () async {
      final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
      final controller = _controller(http, withOrigin: false);
      addTearDown(controller.dispose);

      expect(controller.configured, isFalse);
      await controller.refresh();

      expect(http.requests, isEmpty);
      expect(controller.sources, isEmpty);
      expect(controller.error, isNull);
    });

    test('no token performs no I/O and clears the state', () async {
      final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
      final controller = _controller(http, token: '   ');
      addTearDown(controller.dispose);

      expect(controller.configured, isFalse);
      await controller.refresh();

      expect(http.requests, isEmpty);
      expect(controller.sources, isEmpty);
      expect(controller.error, isNull);
    });

    test(
      'a later missing credential clears previously loaded sources',
      () async {
        final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
        Uri? origin = _origin;
        final controller = McpStatusController(
          resolveOrigin: () => origin,
          resolveApiToken: () => _token,
          httpClient: http,
        );
        addTearDown(controller.dispose);

        await controller.refresh();
        expect(controller.sources, isNotEmpty);

        origin = null;
        await controller.refresh();
        expect(controller.sources, isEmpty);
        expect(controller.error, isNull);
        expect(http.requests, hasLength(1));
      },
    );

    test('a server failure becomes a typed error without throwing', () async {
      final http = FakeHttpClient(
        (_) => errorResponse('STORAGE_ERROR', 'unavailable', status: 503),
      );
      final controller = _controller(http);
      addTearDown(controller.dispose);

      await controller.refresh();

      final error = controller.error;
      expect(error, isNotNull);
      expect(error!.code, 'STORAGE_ERROR');
      expect(error.statusCode, 503);
      expect(controller.sources, isEmpty);
      expect(controller.loading, isFalse);
    });
  });
}
