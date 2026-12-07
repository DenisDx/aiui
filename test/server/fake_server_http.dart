// Shared fakes and wire samples for the aiui.services client tests.

import 'dart:async';
import 'dart:convert';

import 'package:aiui/tools/http_client.dart';

/// Reply handler used by [FakeHttpClient].
typedef FakeHandler = FutureOr<HttpTransportResponse> Function(
  HttpTransportRequest request,
);

/// In-memory [HttpClientPort] that records requests and delegates to a handler.
final class FakeHttpClient implements HttpClientPort {
  FakeHttpClient(this.handler);

  final FakeHandler handler;
  final List<HttpTransportRequest> requests = <HttpTransportRequest>[];

  @override
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  @override
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) async {
    requests.add(request);
    return handler(request);
  }
}

/// Builds a JSON response from [body].
HttpTransportResponse jsonResponse(Object? body, {int status = 200}) =>
    HttpTransportResponse(
      statusCode: status,
      headers: const <String, String>{'content-type': 'application/json'},
      body: jsonEncode(body),
    );

/// Builds an error-envelope response.
HttpTransportResponse errorResponse(
  String code,
  String message, {
  int status = 400,
}) => jsonResponse(<String, Object?>{
  'ok': false,
  'error': <String, Object?>{'code': code, 'message': message},
}, status: status);

/// `/info` sample matching the server contract.
const Map<String, Object?> sampleInfo = <String, Object?>{
  'ok': true,
  'server': <String, Object?>{'name': 'Test server', 'version': '0.1.0'},
  'api_version': 'v1',
  'api_versions': <String>['v1'],
  'capabilities': <String, Object?>{
    'modes': <String>['proxy'],
    'supported_auth_algorithms': <String>['ecdsa-p384', 'ml-dsa-65'],
    'proxy': <String, Object?>{'allowed_hosts': <String>[]},
    'mcp': null,
  },
  'limits': <String, Object?>{},
};

/// `/api/v1/account` sample matching the server contract.
const Map<String, Object?> sampleAccount = <String, Object?>{
  'ok': true,
  'account_id': 'acct-1',
  'status': 'active',
  'balance': '1.5',
  'balance_micro': '1500000',
  'limits': <String, Object?>{},
};

/// `/api/v1/account/ledger` sample: newest first.
const Map<String, Object?> sampleLedger = <String, Object?>{
  'ok': true,
  'entries': <Object?>[
    <String, Object?>{
      'id': 'e3',
      'ledger_seq': 3,
      'kind': 'charge',
      'amount_micro': '-400000',
      'balance_after_micro': '1500000',
      'created_at': '2026-12-07T08:00:00Z',
      'service_id': 'llm',
    },
    <String, Object?>{
      'id': 'e2',
      'ledger_seq': 2,
      'kind': 'topup',
      'amount_micro': '1900000',
      'balance_after_micro': '1900000',
      'created_at': '2026-12-06T08:00:00Z',
    },
  ],
  'next_cursor': 'cursor-2',
  'has_more': true,
};
