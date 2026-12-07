// ServerStatsController dynamic-token seam (proposal T5, T1 finding F1).

import 'dart:async';

import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _debugToken = 'debug-server-token';
const String _accountToken = 'issued-api-token';
final Uri _origin = Uri.parse('https://server.test');

FakeHttpClient _tokenClient() => FakeHttpClient((request) {
  final token = request.headers['Authorization'];
  final authorized =
      token == 'Bearer $_debugToken' || token == 'Bearer $_accountToken';
  switch (request.url.path) {
    case '/info':
      return jsonResponse(sampleInfo);
    case '/api/v1/account':
      if (!authorized) {
        return errorResponse('UNAUTHORIZED', 'bad token', status: 401);
      }
      return jsonResponse(
        token == 'Bearer $_accountToken'
            ? <String, Object?>{
                ...sampleAccount,
                'balance': '2',
                'balance_micro': '2000000',
              }
            : sampleAccount,
      );
    case '/api/v1/account/ledger':
      return jsonResponse(sampleLedger);
    default:
      return errorResponse('NOT_FOUND', 'unknown path', status: 404);
  }
});

void main() {
  group('ServerStatsController.setApiToken', () {
    test('an equal token does not reload', () async {
      final http = _tokenClient();
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _debugToken,
        httpClient: http,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      final before = http.requests.length;

      controller.setApiToken('  $_debugToken  ');
      await Future<void>.delayed(Duration.zero);

      expect(http.requests.length, before);
      expect(controller.snapshot, isNotNull);
    });

    test('a new token rebuilds the client and reloads with it', () async {
      final http = _tokenClient();
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _debugToken,
        httpClient: http,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.snapshot!.balanceText, '1.5');

      controller.setApiToken(_accountToken);
      for (var attempt = 0; attempt < 20 && controller.loading; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await Future<void>.delayed(const Duration(milliseconds: 1));

      expect(controller.snapshot!.balanceText, '2');
      expect(
        http.requests
            .lastWhere((request) => request.url.path == '/api/v1/account')
            .headers['Authorization'],
        'Bearer $_accountToken',
      );
    });

    test('removing the token clears the snapshot and stops requests', () async {
      final http = _tokenClient();
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: _debugToken,
        httpClient: http,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.snapshot, isNotNull);

      controller.setApiToken(null);
      expect(controller.hasToken, isFalse);
      expect(controller.configured, isFalse);
      expect(controller.snapshot, isNull);
      final before = http.requests.length;
      await controller.refresh();
      expect(http.requests.length, before);
    });

    test('an in-flight response for a superseded token is ignored', () async {
      final oldAccount = Completer<HttpTransportResponse>();
      final http = FakeHttpClient((request) {
        final token = request.headers['Authorization'];
        if (token == 'Bearer old-token') {
          if (request.url.path == '/info') return jsonResponse(sampleInfo);
          if (request.url.path == '/api/v1/account') return oldAccount.future;
          return jsonResponse(sampleLedger);
        }
        if (request.url.path == '/info') return jsonResponse(sampleInfo);
        if (request.url.path == '/api/v1/account') {
          return jsonResponse(<String, Object?>{
            ...sampleAccount,
            'balance': '7',
            'balance_micro': '7000000',
          });
        }
        return jsonResponse(sampleLedger);
      });
      final controller = ServerStatsController(
        origin: _origin,
        apiToken: 'old-token',
        httpClient: http,
      );
      addTearDown(controller.dispose);

      final pending = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      controller.setApiToken('new-token');
      for (
        var attempt = 0;
        attempt < 20 && controller.snapshot == null;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(controller.snapshot!.balanceText, '7');

      oldAccount.complete(jsonResponse(sampleAccount));
      await pending;

      expect(controller.snapshot!.balanceText, '7');
    });

    test('without an origin a token never enables requests', () async {
      final http = _tokenClient();
      final controller = ServerStatsController(
        origin: null,
        apiToken: null,
        httpClient: http,
      );
      addTearDown(controller.dispose);

      controller.setApiToken(_accountToken);

      expect(controller.hasToken, isTrue);
      expect(controller.hasOrigin, isFalse);
      expect(controller.configured, isFalse);
      await controller.refresh();
      expect(http.requests, isEmpty);
    });
  });
}
