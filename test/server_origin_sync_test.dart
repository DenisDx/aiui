// Runtime server-origin updates for the account session and stats controller.
//
// A `server.endpoint` edit in Settings must re-point the already built client
// without a restart (user bug report 2026-12-09).

import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

const String _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

final Uri _oldOrigin = Uri.parse('https://old.example');
final Uri _newOrigin = Uri.parse('https://new.example:8443');

void main() {
  group('AuthClient.setOrigin', () {
    test('re-points subsequent exchanges at the new host', () async {
      final server = FakeAuthServer(
        supportedAlgorithms: <String>[authAlgEcdsaP384],
      );
      final http = FakeAuthHttpClient(server.handle);
      final client = AuthClient(origin: _oldOrigin, httpClient: http);

      client.setOrigin(_newOrigin);
      expect(client.origin, _newOrigin);

      await client.login(AuthKeySet.fromMnemonic(_referenceMnemonic));

      expect(http.requests, isNotEmpty);
      expect(http.requests.first.url.origin, _newOrigin.origin);
    });

    test('rejects a relative origin and ignores null', () {
      final client = AuthClient(
        origin: _oldOrigin,
        httpClient: FakeAuthHttpClient(
          (_) => authError('UNEXPECTED', 'no request expected'),
        ),
      );

      expect(
        () => client.setOrigin(Uri.parse('/not-absolute')),
        throwsArgumentError,
      );
      expect(client.origin, _oldOrigin);

      client.setOrigin(null);
      expect(client.origin, _oldOrigin);
    });
  });

  group('AccountSession.setOrigin', () {
    test('forwards to the client and notifies only on a real change', () {
      final session = AccountSession(
        client: AuthClient(
          origin: _oldOrigin,
          httpClient: FakeAuthHttpClient(
            (_) => authError('UNEXPECTED', 'no request expected'),
          ),
        ),
      );
      addTearDown(session.dispose);
      var notifications = 0;
      session.addListener(() => notifications++);

      session.setOrigin(_newOrigin);
      expect(session.client.origin, _newOrigin);
      expect(notifications, 1);

      session.setOrigin(_newOrigin);
      session.setOrigin(null);
      expect(notifications, 1);
    });
  });

  group('ServerStatsController.setOrigin', () {
    FakeHttpClient hostClient() => FakeHttpClient((request) {
      switch (request.url.path) {
        case '/info':
          return jsonResponse(sampleInfo);
        case '/api/v1/account':
          return jsonResponse(<String, Object?>{
            ...sampleAccount,
            'balance': request.url.host,
          });
        case '/api/v1/account/ledger':
          return jsonResponse(sampleLedger);
        default:
          return errorResponse('NOT_FOUND', 'unknown path', status: 404);
      }
    });

    Future<void> waitForSnapshot(ServerStatsController controller) async {
      for (
        var attempt = 0;
        attempt < 50 && controller.snapshot == null;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    test('rebuilds the client and reloads at the new host', () async {
      final http = hostClient();
      final controller = ServerStatsController(
        origin: _oldOrigin,
        apiToken: 'api-token',
        httpClient: http,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.snapshot!.balanceText, _oldOrigin.host);

      controller.setOrigin(_newOrigin);
      expect(controller.origin, _newOrigin);
      await waitForSnapshot(controller);

      expect(controller.snapshot!.balanceText, _newOrigin.host);
      final afterChange = http.requests
          .where((request) => request.url.host == _newOrigin.host)
          .toList();
      expect(afterChange, isNotEmpty);
      expect(
        http.requests.where((request) => request.url.host == _oldOrigin.host),
        hasLength(3),
      );
    });

    test('an equal origin does not reload', () async {
      final http = hostClient();
      final controller = ServerStatsController(
        origin: _oldOrigin,
        apiToken: 'api-token',
        httpClient: http,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      final before = http.requests.length;

      controller.setOrigin(Uri.parse(_oldOrigin.origin));
      await Future<void>.delayed(Duration.zero);

      expect(http.requests.length, before);
      expect(controller.snapshot, isNotNull);
    });

    test('null disables requests and clears the snapshot', () async {
      final http = hostClient();
      final controller = ServerStatsController(
        origin: _oldOrigin,
        apiToken: 'api-token',
        httpClient: http,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.snapshot, isNotNull);

      controller.setOrigin(null);

      expect(controller.hasOrigin, isFalse);
      expect(controller.configured, isFalse);
      expect(controller.snapshot, isNull);
      final before = http.requests.length;
      await controller.refresh();
      expect(http.requests.length, before);
    });
  });
}
