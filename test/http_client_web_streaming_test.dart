/// Browser-only regression test for the Web `fetch` transport.
///
/// `dart:js_interop` cannot be exercised by the Dart VM, and every response
/// with a body used to fail with `TypeError: constr is not a constructor`:
/// `_DecodeOptions` declared an external factory without a `@JS` name, so
/// dart2js emitted `new _DecodeOptions()` against an undefined global. The
/// generic catch turned that into `HttpTransportException`, which the auth
/// client reports as "the server could not be reached".
///
/// The requests use `data:` URLs, so the test needs no server and no CORS.
/// Run with `flutter test --platform chrome test/http_client_web_streaming_test.dart`.
@TestOn('browser')
library;

import 'package:aiui/tools/http_client.dart';
import 'package:flutter_test/flutter_test.dart';

Uri _dataJson(String json) => Uri.parse(
  'data:application/json;charset=utf-8,${Uri.encodeComponent(json)}',
);

void main() {
  test('send returns a 200 JSON response body without throwing', () async {
    const payload = '{"ok":true,"code":"CHALLENGE","nonce":"n"}';
    final response = await createPlatformHttpClient().send(
      HttpTransportRequest(method: 'GET', url: _dataJson(payload)),
      timeout: const Duration(seconds: 10),
    );
    expect(response.statusCode, 200);
    expect(response.contentType, 'application/json');
    expect(response.body, payload);
  });

  test('send decodes non-ASCII UTF-8 through the streaming reader', () async {
    const payload = '{"key":"ключ"}';
    final response = await createPlatformHttpClient().send(
      HttpTransportRequest(method: 'GET', url: _dataJson(payload)),
      timeout: const Duration(seconds: 10),
    );
    expect(response.statusCode, 200);
    expect(response.body, payload);
  });

  test('sendStreaming delivers the body to onChunk and returns it', () async {
    const payload = '{"ok":true,"code":"TOKEN"}';
    final chunks = <String>[];
    final response = await createPlatformHttpClient().sendStreaming(
      HttpTransportRequest(method: 'GET', url: _dataJson(payload)),
      timeout: const Duration(seconds: 10),
      onChunk: (chunk, contentType) {
        chunks.add(chunk);
        expect(contentType, 'application/json');
        return false;
      },
    );
    expect(response.statusCode, 200);
    expect(chunks.join(), payload);
    expect(response.body, payload);
  });
}
