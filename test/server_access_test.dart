// App-side ServerAccess adapter: origin, token and envelope over HttpClientPort.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

Future<AiuiRuntime> _bootstrap({
  required String config,
  required HttpClientPort httpClient,
}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(initialText: config),
  ),
  recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
  httpClient: httpClient,
);

void main() {
  test('serves the resolved origin/token and decodes the envelope', () async {
    final server = FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384],
    );
    final http = FakeAuthHttpClient((request) async {
      if (request.url.path.contains('/auth/')) return server.handle(request);
      if (request.url.path == '/api/v1/skills') {
        if (request.headers['Authorization'] != 'Bearer issued-api-token') {
          return errorResponse('UNAUTHORIZED', 'bad token', status: 401);
        }
        return jsonResponse(<String, Object?>{
          'ok': true,
          'skills': <Object?>[
            <String, Object?>{'id': 'demo', 'description': 'Demo'},
          ],
        });
      }
      return errorResponse('NOT_FOUND', 'unknown', status: 404);
    });
    final runtime = await _bootstrap(
      config:
          '{ schema_version: 1, debug: { server_base_url: "http://localhost:8081" } }',
      httpClient: http,
    );
    addTearDown(runtime.dispose);
    final session = runtime.accountSession!;
    session.useMnemonic(referencePhrase);
    await session.login();

    final access = runtime.registry.services.get<ServerAccess>();
    expect(access.origin, Uri.parse('http://localhost:8081'));
    expect(access.tokenProvider(), 'issued-api-token');

    final response = await access.sendJson('GET', '/api/v1/skills');
    expect(response.statusCode, 200);
    expect(response.body['ok'], isTrue);
    expect((response.body['skills'] as List).single, containsPair('id', 'demo'));
  });

  test('missing token or origin fails fast with ServerAccessException', () async {
    final http = FakeHttpClient(
      (_) => errorResponse('NOT_FOUND', 'unused', status: 404),
    );
    final runtime = await _bootstrap(
      config:
          '{ schema_version: 1, debug: { server_base_url: "http://localhost:8081" } }',
      httpClient: http,
    );
    addTearDown(runtime.dispose);
    final access = runtime.registry.services.get<ServerAccess>();
    expect(access.tokenProvider(), isNull);
    await expectLater(
      access.sendJson('GET', '/api/v1/skills'),
      throwsA(
        isA<ServerAccessException>().having(
          (error) => error.code,
          'code',
          'UNAUTHORIZED',
        ),
      ),
    );
    expect(
      http.requests.where((request) => request.url.path == '/api/v1/skills'),
      isEmpty,
    );

    final noOrigin = await _bootstrap(
      config: '{ schema_version: 1, server: { endpoint: "" } }',
      httpClient: http,
    );
    addTearDown(noOrigin.dispose);
    final originless = noOrigin.registry.services.get<ServerAccess>();
    expect(originless.origin, isNull);
    await expectLater(
      originless.sendJson('GET', '/api/v1/skills'),
      throwsA(
        isA<ServerAccessException>().having(
          (error) => error.code,
          'code',
          'SERVER_NOT_CONFIGURED',
        ),
      ),
    );
  });

  test('server error envelopes become ServerAccessException', () async {
    final server = FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384],
    );
    final http = FakeAuthHttpClient((request) async {
      if (request.url.path.contains('/auth/')) return server.handle(request);
      if (request.url.path == '/api/v1/skills/missing') {
        return errorResponse(
          'SKILL_NOT_FOUND',
          'No such skill',
          status: 404,
        );
      }
      return errorResponse('NOT_FOUND', 'unknown', status: 404);
    });
    final runtime = await _bootstrap(
      config:
          '{ schema_version: 1, debug: { server_base_url: "http://localhost:8081" } }',
      httpClient: http,
    );
    addTearDown(runtime.dispose);
    final session = runtime.accountSession!;
    session.useMnemonic(referencePhrase);
    await session.login();

    final access = runtime.registry.services.get<ServerAccess>();
    await expectLater(
      access.sendJson('GET', '/api/v1/skills/missing'),
      throwsA(
        isA<ServerAccessException>()
            .having((error) => error.code, 'code', 'SKILL_NOT_FOUND')
            .having((error) => error.statusCode, 'statusCode', 404),
      ),
    );
  });
}
