// Mapping tests for auth failures shown by the account windows (T5c F9).

import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/l10n/generated/app_localizations.dart';
import 'package:aiui/presentation/account/account_messages.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

const String networkMessage =
    'The server https://server.test could not be reached. '
    'Check the connection and try again.';
const String protocolMessage = 'The server returned an unexpected response.';
const String address = 'https://server.test';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('en'));

AuthClient _client(FakeAuthHttpClient http) =>
    AuthClient(origin: Uri.parse('https://server.test'), httpClient: http);

void main() {
  test('an HTTP 501 is a server error with its status, not unreachable', () {
    final failure = AuthClientException(
      AuthErrorCodes.invalidResponse,
      'The server returned a non-JSON response (HTTP 501).',
      kind: AuthErrorKind.protocol,
      statusCode: 501,
    );

    expect(
      accountFailureMessage(_l10n, failure, address),
      'The server reported an error (HTTP 501).',
    );
  });

  test('a transport failure still says the server could not be reached', () {
    const failure = AuthClientException(
      AuthErrorCodes.networkError,
      'The authentication server could not be reached.',
      kind: AuthErrorKind.network,
    );

    expect(accountFailureMessage(_l10n, failure, address), networkMessage);
  });

  test('an ok:false envelope with an HTTP error keeps the server status', () {
    const failure = AuthClientException(
      'server_error',
      'The server reported an error.',
      kind: AuthErrorKind.server,
      statusCode: 503,
    );

    expect(
      accountFailureMessage(_l10n, failure, address),
      'The server reported an error (HTTP 503).',
    );
  });

  test('a malformed 2xx response stays a protocol error', () {
    const failure = AuthClientException(
      AuthErrorCodes.invalidResponse,
      'The server response has no ok flag.',
      kind: AuthErrorKind.protocol,
      statusCode: 200,
    );

    expect(accountFailureMessage(_l10n, failure, address), protocolMessage);
  });

  test(
    'the auth client classifies a non-JSON HTTP 501 as a server answer',
    () async {
      final http = FakeAuthHttpClient(
        (_) => const HttpTransportResponse(
          statusCode: 501,
          headers: <String, String>{'content-type': 'text/html'},
          body: '<html>Not Implemented</html>',
        ),
      );
      final keys = AuthKeySet.fromMnemonic(referencePhrase);

      await expectLater(
        _client(http).login(keys),
        throwsA(
          isA<AuthClientException>()
              .having((error) => error.statusCode, 'status', 501)
              .having((error) => error.kind, 'kind', AuthErrorKind.protocol),
        ),
      );
    },
  );

  test(
    'the auth client keeps transport errors in the network category',
    () async {
      final http = FakeAuthHttpClient(
        (_) => throw const HttpTransportException('offline'),
      );
      final keys = AuthKeySet.fromMnemonic(referencePhrase);

      await expectLater(
        _client(http).login(keys),
        throwsA(
          isA<AuthClientException>()
              .having(
                (error) => error.code,
                'code',
                AuthErrorCodes.networkError,
              )
              .having((error) => error.kind, 'kind', AuthErrorKind.network),
        ),
      );
    },
  );
}
