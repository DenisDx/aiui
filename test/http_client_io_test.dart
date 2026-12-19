import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/http_client_io.dart';
import 'package:flutter_test/flutter_test.dart';

const String _token = 'test-subscription-token-not-a-real-secret';

final class _RecordingServer {
  _RecordingServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;
  final List<HttpRequest> requests = <HttpRequest>[];
  FutureOr<void> Function(HttpRequest request)? handler;

  static Future<_RecordingServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _RecordingServer._(server);
  }

  Uri get baseUri => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> _handle(HttpRequest request) async {
    requests.add(request);
    final handler = this.handler;
    if (handler != null) {
      await handler(request);
      return;
    }
    request.response.statusCode = 200;
    request.response.write('ok');
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

void main() {
  test(
    'a redirect is not followed and the token never reaches another origin',
    () async {
      final second = await _RecordingServer.start();
      addTearDown(second.close);
      final first = await _RecordingServer.start();
      addTearDown(first.close);

      first.handler = (request) async {
        request.response.statusCode = 302;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          second.baseUri.resolve('/steal').toString(),
        );
        await request.response.close();
      };

      final response = await const IoHttpClient().send(
        HttpTransportRequest(
          method: 'GET',
          url: first.baseUri.resolve('/api'),
          headers: const <String, String>{'X-Subscription-Token': _token},
        ),
        timeout: const Duration(seconds: 2),
      );

      expect(response.statusCode, 302);
      expect(first.requests, hasLength(1));
      expect(
        first.requests.single.headers.value('X-Subscription-Token'),
        _token,
      );
      expect(
        second.requests,
        isEmpty,
        reason: 'the redirect target must not receive the credential',
      );
    },
  );

  test('raw request and response bytes round-trip unchanged', () async {
    final server = await _RecordingServer.start();
    addTearDown(server.close);
    const requestBytes = <int>[0, 1, 255, 10, 128];
    const responseBytes = <int>[255, 0, 2, 128];

    server.handler = (request) async {
      final received = <int>[];
      await for (final chunk in request) {
        received.addAll(chunk);
      }
      expect(received, requestBytes);
      request.response.headers.contentType = ContentType.binary;
      request.response.add(responseBytes);
      await request.response.close();
    };

    final response = await const IoHttpClient().send(
      HttpTransportRequest(
        method: 'PUT',
        url: server.baseUri.resolve('/api/v1/assets/speakers.one'),
        headers: const <String, String>{
          'Content-Type': 'application/octet-stream',
        },
        bodyBytes: Uint8List.fromList(requestBytes),
      ),
      timeout: const Duration(seconds: 2),
    );

    expect(response.statusCode, 200);
    expect(response.bytes, responseBytes);
  });

  test('the timeout bounds the whole exchange, not each phase', () async {
    final server = await _RecordingServer.start();
    addTearDown(server.close);

    server.handler = (request) async {
      // Each phase stays below the deadline; their sum exceeds it.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      request.response.write('first');
      await request.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      request.response.write('second');
      await request.response.close();
    };

    final stopwatch = Stopwatch()..start();
    await expectLater(
      const IoHttpClient().send(
        HttpTransportRequest(
          method: 'GET',
          url: server.baseUri.resolve('/slow'),
        ),
        timeout: const Duration(milliseconds: 200),
      ),
      throwsA(
        isA<HttpTransportException>().having(
          (error) => error.message,
          'message',
          contains('timed out'),
        ),
      ),
    );
    stopwatch.stop();

    expect(
      stopwatch.elapsed,
      lessThan(const Duration(milliseconds: 1200)),
      reason: 'the client must abort at the absolute deadline',
    );
  });
}
