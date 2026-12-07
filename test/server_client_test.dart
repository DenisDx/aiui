// aiui.services client: envelope, model parsing and error mapping.

import 'package:aiui/server/aiui_server_client.dart';
import 'package:aiui/server/server_models.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

void main() {
  group('AiuiServerClient', () {
    test('fetchInfo parses discovery without sending a credential', () async {
      final http = FakeHttpClient((_) => jsonResponse(sampleInfo));
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      final info = await client.fetchInfo();

      expect(info.name, 'Test server');
      expect(info.version, '0.1.0');
      expect(info.apiVersion, 'v1');
      expect(info.apiVersions, <String>['v1']);
      expect(info.modes, <String>['proxy']);
      expect(info.supportedAuthAlgorithms, <String>['ecdsa-p384', 'ml-dsa-65']);
      expect(http.requests, hasLength(1));
      expect(http.requests.single.url.path, '/info');
      expect(
        http.requests.single.headers.containsKey('Authorization'),
        isFalse,
      );
    });

    test('fetchAccount sends the bearer key and keeps money exact', () async {
      final http = FakeHttpClient((_) => jsonResponse(sampleAccount));
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      final account = await client.fetchAccount();

      expect(account.accountId, 'acct-1');
      expect(account.status, 'active');
      expect(account.balance, '1.5');
      expect(account.balanceMicro, '1500000');
      expect(http.requests.single.url.path, '/api/v1/account');
      expect(http.requests.single.headers['Authorization'], 'Bearer $_token');
    });

    test('fetchLedger parses the page and sends cursor and limit', () async {
      final http = FakeHttpClient((_) => jsonResponse(sampleLedger));
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      final page = await client.fetchLedger(cursor: 'cursor-1', limit: 5);

      expect(page.entries, hasLength(2));
      final latest = page.entries.first;
      expect(latest.id, 'e3');
      expect(latest.ledgerSeq, 3);
      expect(latest.kind, 'charge');
      expect(latest.amountMicro, '-400000');
      expect(latest.balanceAfterMicro, '1500000');
      expect(latest.serviceId, 'llm');
      expect(latest.createdAt, DateTime.utc(2026, 12, 7, 8));
      expect(page.nextCursor, 'cursor-2');
      expect(page.hasMore, isTrue);
      expect(http.requests.single.url.path, '/api/v1/account/ledger');
      expect(http.requests.single.url.queryParameters, <String, String>{
        'cursor': 'cursor-1',
        'limit': '5',
      });
      expect(http.requests.single.headers['Authorization'], 'Bearer $_token');
    });

    test('an ok:false envelope maps to a typed server error', () async {
      final http = FakeHttpClient(
        (_) => errorResponse('QUOTA_EXCEEDED', 'Not enough funds', status: 402),
      );
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      await expectLater(
        client.fetchAccount(),
        throwsA(
          isA<AiuiServerException>()
              .having((error) => error.code, 'code', 'QUOTA_EXCEEDED')
              .having((error) => error.message, 'message', 'Not enough funds')
              .having((error) => error.kind, 'kind', AiuiServerErrorKind.server)
              .having((error) => error.statusCode, 'status', 402),
        ),
      );
    });

    test('HTTP 401 is classified as unauthorized', () async {
      final http = FakeHttpClient(
        (_) => errorResponse(
          'UNAUTHORIZED',
          'Invalid or expired token',
          status: 401,
        ),
      );
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      await expectLater(
        client.fetchAccount(),
        throwsA(
          isA<AiuiServerException>()
              .having(
                (error) => error.kind,
                'kind',
                AiuiServerErrorKind.unauthorized,
              )
              .having((error) => error.statusCode, 'status', 401),
        ),
      );
    });

    test(
      'a transport failure maps to network without leaking the key',
      () async {
        final http = FakeHttpClient(
          (_) => throw const HttpTransportException('connection refused'),
        );
        final client = AiuiServerClient(
          origin: Uri.parse('https://server.test'),
          apiToken: _token,
          httpClient: http,
        );

        await expectLater(
          client.fetchAccount(),
          throwsA(
            isA<AiuiServerException>()
                .having(
                  (error) => error.kind,
                  'kind',
                  AiuiServerErrorKind.network,
                )
                .having((error) => error.code, 'code', 'network_error')
                .having(
                  (error) => error.toString(),
                  'toString',
                  isNot(contains(_token)),
                ),
          ),
        );
      },
    );

    test('the server message has the API key redacted', () async {
      final http = FakeHttpClient(
        (_) =>
            errorResponse('BAD_REQUEST', 'rejected key $_token', status: 400),
      );
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      try {
        await client.fetchAccount();
        fail('expected an AiuiServerException');
      } on AiuiServerException catch (error) {
        expect(error.message, isNot(contains(_token)));
        expect(error.message, contains('<redacted>'));
      }
    });

    test('non-JSON and malformed envelopes are protocol errors', () async {
      final html = FakeHttpClient(
        (_) => const HttpTransportResponse(
          statusCode: 200,
          headers: <String, String>{'content-type': 'text/html'},
          body: '<html>not json</html>',
        ),
      );
      final missingOk = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{'result': 1}),
      );

      for (final http in <FakeHttpClient>[html, missingOk]) {
        final client = AiuiServerClient(
          origin: Uri.parse('https://server.test'),
          apiToken: _token,
          httpClient: http,
        );
        await expectLater(
          client.fetchInfo(),
          throwsA(
            isA<AiuiServerException>().having(
              (error) => error.kind,
              'kind',
              AiuiServerErrorKind.protocol,
            ),
          ),
        );
      }
    });

    test('a missing required field is a protocol error', () async {
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{
          'ok': true,
          'account_id': 'acct-1',
          'status': 'active',
        }),
      );
      final client = AiuiServerClient(
        origin: Uri.parse('https://server.test'),
        apiToken: _token,
        httpClient: http,
      );

      await expectLater(
        client.fetchAccount(),
        throwsA(
          isA<AiuiServerException>()
              .having(
                (error) => error.kind,
                'kind',
                AiuiServerErrorKind.protocol,
              )
              .having((error) => error.code, 'code', 'invalid_response'),
        ),
      );
    });

    test('constructor rejects an empty token and a relative origin', () {
      expect(
        () => AiuiServerClient(
          origin: Uri.parse('https://server.test'),
          apiToken: '   ',
          httpClient: FakeHttpClient((_) => jsonResponse(sampleInfo)),
        ),
        throwsArgumentError,
      );
      expect(
        () => AiuiServerClient(
          origin: Uri.parse('/relative'),
          apiToken: _token,
          httpClient: FakeHttpClient((_) => jsonResponse(sampleInfo)),
        ),
        throwsArgumentError,
      );
    });
  });
}
