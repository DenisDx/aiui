// ServerStatsController: loading, snapshot composition and failure states.

import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/server/server_models.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';
final Uri _origin = Uri.parse('https://server.test');

FakeHttpClient _healthyClient() {
  return FakeHttpClient((request) {
    switch (request.url.path) {
      case '/info':
        return jsonResponse(sampleInfo);
      case '/api/v1/account':
        return jsonResponse(sampleAccount);
      case '/api/v1/account/ledger':
        return jsonResponse(sampleLedger);
      default:
        return errorResponse('NOT_FOUND', 'unknown path', status: 404);
    }
  });
}

void main() {
  group('ServerStatsController', () {
    test('without an origin it performs no I/O and reports it', () async {
      final http = FakeHttpClient((_) => jsonResponse(sampleAccount));
      final controller = ServerStatsController(
        origin: null,
        apiToken: _token,
        httpClient: http,
      );
      addTearDown(controller.dispose);

      await controller.refresh();

      expect(controller.configured, isFalse);
      expect(controller.hasOrigin, isFalse);
      expect(controller.hasToken, isTrue);
      expect(controller.snapshot, isNull);
      expect(controller.error, isNull);
      expect(controller.loading, isFalse);
      expect(http.requests, isEmpty);
    });

    test('without a token it performs no I/O and reports it', () async {
      final http = FakeHttpClient((_) => jsonResponse(sampleAccount));
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: '   ',
        httpClient: http,
      );
      addTearDown(controller.dispose);

      await controller.refresh();

      expect(controller.configured, isFalse);
      expect(controller.hasOrigin, isTrue);
      expect(controller.hasToken, isFalse);
      expect(controller.snapshot, isNull);
      expect(controller.error, isNull);
      expect(http.requests, isEmpty);
    });

    test(
      'a successful refresh builds the snapshot from all three calls',
      () async {
        final http = _healthyClient();
        final controller = ServerStatsController(
          origin: _origin,
          apiToken: _token,
          httpClient: http,
        );
        addTearDown(controller.dispose);

        var notifications = 0;
        controller.addListener(() => notifications++);

        await controller.refresh();

        final snapshot = controller.snapshot;
        expect(snapshot, isNotNull);
        expect(snapshot!.serverName, 'Test server');
        expect(snapshot.serverVersion, '0.1.0');
        expect(snapshot.accountStatus, 'active');
        expect(snapshot.balanceText, '1.5');
        expect(snapshot.balanceMicro, '1500000');
        final ledger = snapshot.ledger;
        expect(ledger, isNotNull);
        expect(ledger!.entryCount, 2);
        expect(ledger.latestKind, 'charge');
        expect(ledger.latestAmountMicro, '-400000');
        expect(ledger.recentSpendMicro, '400000');
        expect(ledger.hasMore, isTrue);
        expect(controller.error, isNull);
        expect(controller.ledgerError, isNull);
        expect(controller.loading, isFalse);
        expect(notifications, greaterThanOrEqualTo(2));

        expect(http.requests, hasLength(3));
        expect(http.requests[1].headers['Authorization'], 'Bearer $_token');
        expect(
          http.requests[2].url.queryParameters['limit'],
          '$aiuiServerLedgerPageSize',
        );
      },
    );

    test('a rejected account key is an explicit unauthorized error', () async {
      final http = FakeHttpClient((request) {
        if (request.url.path == '/info') return jsonResponse(sampleInfo);
        return errorResponse(
          'UNAUTHORIZED',
          'Invalid or expired token',
          status: 401,
        );
      });
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _token,
        httpClient: http,
      );
      addTearDown(controller.dispose);

      await controller.refresh();

      expect(controller.snapshot, isNull);
      expect(controller.error, isNotNull);
      expect(controller.error!.kind, AiuiServerErrorKind.unauthorized);
      expect(controller.error!.statusCode, 401);
      expect(controller.loading, isFalse);
      // The account failure stops the sequence: no ledger request.
      expect(http.requests.map((request) => request.url.path), <String>[
        '/info',
        '/api/v1/account',
      ]);
    });

    test('a transport failure is an explicit network error', () async {
      final http = FakeHttpClient(
        (_) => throw const HttpTransportException('connection refused'),
      );
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _token,
        httpClient: http,
      );
      addTearDown(controller.dispose);

      await controller.refresh();

      expect(controller.snapshot, isNull);
      expect(controller.error, isNotNull);
      expect(controller.error!.kind, AiuiServerErrorKind.network);
    });

    test('an /info failure does not hide a valid account', () async {
      final http = FakeHttpClient((request) {
        if (request.url.path == '/info') {
          throw const HttpTransportException('info down');
        }
        if (request.url.path == '/api/v1/account') {
          return jsonResponse(sampleAccount);
        }
        return jsonResponse(sampleLedger);
      });
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _token,
        httpClient: http,
      );
      addTearDown(controller.dispose);

      await controller.refresh();

      expect(controller.error, isNull);
      expect(controller.snapshot, isNotNull);
      expect(controller.snapshot!.serverName, isNull);
      expect(controller.snapshot!.balanceText, '1.5');
    });

    test(
      'a ledger failure keeps the account and reports the sub-error',
      () async {
        final http = FakeHttpClient((request) {
          if (request.url.path == '/info') return jsonResponse(sampleInfo);
          if (request.url.path == '/api/v1/account') {
            return jsonResponse(sampleAccount);
          }
          return errorResponse(
            'STORAGE_ERROR',
            'ledger unavailable',
            status: 500,
          );
        });
        final controller = ServerStatsController(
          origin: _origin,
          apiToken: _token,
          httpClient: http,
        );
        addTearDown(controller.dispose);

        await controller.refresh();

        expect(controller.error, isNull);
        expect(controller.snapshot, isNotNull);
        expect(controller.snapshot!.balanceText, '1.5');
        expect(controller.snapshot!.ledger, isNull);
        expect(controller.ledgerError, isNotNull);
        expect(controller.ledgerError!.kind, AiuiServerErrorKind.server);
      },
    );

    test('a stale response after dispose is ignored', () async {
      final http = FakeHttpClient((_) => jsonResponse(sampleInfo));
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _token,
        httpClient: http,
      );

      final pending = controller.refresh();
      controller.dispose();
      await pending;

      expect(controller.snapshot, isNull);
      expect(controller.error, isNull);
    });
  });

  group('formatMicroPoints', () {
    test('formats exact micro-points without float parsing', () {
      expect(formatMicroPoints('1500000'), '1.5');
      expect(formatMicroPoints('-400000'), '-0.4');
      expect(formatMicroPoints('0'), '0');
      expect(formatMicroPoints('1234567'), '1.234567');
      expect(formatMicroPoints('100000000000000000000'), '100000000000000');
      expect(formatMicroPoints('not-a-number'), 'not-a-number');
    });
  });
}
