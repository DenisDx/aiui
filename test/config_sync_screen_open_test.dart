// Sync-on-screen-open wiring: server-facing menu entries fire both server syncs,
// while local save/load do not.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/config_sync_store.dart';
import 'package:aiui/settings/settings_file_picker.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

const String _debugOrigin = 'http://localhost:8081';

final class _RecordingPicker implements AppConfigFilePicker {
  PickedConfigFile? openResult;

  @override
  bool get available => true;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) async => openResult;

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async => true;
}

FakeAuthServer _signInServer() => bothAlgorithmServer(
  proofOutcome: const <String, Object?>{
    'ok': true,
    'code': 'TOKEN',
    'token': 'issued-api-token',
    'token_type': 'Bearer',
    'expires_at': '2026-12-07T01:00:00Z',
  },
);

FakeHttpClient _transport(FakeAuthServer auth) => FakeHttpClient((
  request,
) async {
  final path = request.url.path;
  if (path.contains('/auth/')) return auth.handle(request);
  switch (path) {
    case '/api/v1/config':
      if (request.method == 'GET') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'shared',
          'config': <String, Object?>{},
          'revision': 'srv-1',
          'etag': 'srv-1',
          'updated_at': 1000,
        });
      }
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'revision': 'srv-2',
        'etag': 'srv-2',
        'updated_at': 2000,
      });
    case '/api/v1/files':
      return jsonResponse(<String, Object?>{'ok': true, 'files': <Object?>[]});
    case '/api/v1/assets':
      return jsonResponse(<String, Object?>{'ok': true, 'files': <Object?>[]});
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

Future<AiuiRuntime> _bootstrap(
  HttpClientPort http, {
  AppConfigFilePicker? picker,
  int? checkIntervalMs,
}) {
  final syncSection = checkIntervalMs == null
      ? ''
      : 'sync: { check_interval_ms: $checkIntervalMs }, ';
  return bootstrapAiui(
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    braveToolsEnabled: false,
    voiceGraphJson5: 'not a graph',
    appConfigOptions: AppConfigBootstrapOptions.memory(
      memoryStorage: AisetMemoryStorage(
        initialText:
            '{ schema_version: 1, '
            'server: { endpoint: "" }, '
            'diarization: { enabled: true, voices: [] }, '
            '$syncSection'
            'debug: { server_base_url: "$_debugOrigin" } }',
      ),
    ),
    recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    configSyncStore: ConfigSyncStore(InMemoryConfigSyncBackend()),
    configFilePicker: picker,
    httpClient: http,
    secrets: MapSecretsProvider(const <String, String>{}),
  );
}

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 500; attempt++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
  expect(condition(), isTrue);
}

Future<void> _openSignedInApp(
  WidgetTester tester,
  AiuiRuntime runtime,
  FakeHttpClient http,
) async {
  tester.view.physicalSize = const Size(1000, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(AiuiApp(runtime: runtime));
  await tester.pumpAndSettle();
  final close = find.byKey(const Key('start-screen-close'));
  if (close.evaluate().isNotEmpty) {
    await tester.tap(close);
    await tester.pumpAndSettle();
  }
  final session = runtime.accountSession!;
  session.useMnemonic(referencePhrase);
  await tester.pump();
  await tester.runAsync(session.login);
  await tester.pumpAndSettle();
  await _waitFor(
    tester,
    () =>
        session.state == AccountState.active &&
        !(runtime.serverConfigSync?.busy ?? false) &&
        !runtime.configSyncState.busy &&
        _configSyncRequests(http).isNotEmpty &&
        _fileSyncRequests(http).isNotEmpty,
  );
  await tester.pumpAndSettle();
  http.requests.clear();
}

Iterable<HttpTransportRequest> _configSyncRequests(FakeHttpClient http) =>
    http.requests.where(
      (request) =>
          request.method == 'GET' && request.url.path == '/api/v1/config',
    );

Iterable<HttpTransportRequest> _fileSyncRequests(FakeHttpClient http) =>
    http.requests.where(
      (request) =>
          request.method == 'GET' && request.url.path == '/api/v1/files',
    );

Future<void> _openMenuEntry(WidgetTester tester, String entry) async {
  await tester.tap(find.byKey(const Key('aiui-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('aiui-menu-$entry')));
  await tester.pumpAndSettle();
}

void main() {
  for (final entry in const <String>['settings', 'codices', 'speakers']) {
    testWidgets('opening $entry triggers both server syncs', (tester) async {
      final http = _transport(_signInServer());
      final runtime = await _bootstrap(http);
      _disposeAfterTest(tester, runtime);
      await _openSignedInApp(tester, runtime, http);

      await _openMenuEntry(tester, entry);
      await _waitFor(
        tester,
        () =>
            _configSyncRequests(http).isNotEmpty &&
            _fileSyncRequests(http).isNotEmpty,
      );

      expect(_configSyncRequests(http), isNotEmpty);
      expect(_fileSyncRequests(http), isNotEmpty);
    });
  }

  testWidgets('local save does not trigger server syncs', (tester) async {
    final http = _transport(_signInServer());
    final runtime = await _bootstrap(http, picker: _RecordingPicker());
    _disposeAfterTest(tester, runtime);
    await _openSignedInApp(tester, runtime, http);

    await _openMenuEntry(tester, 'save');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    expect(_configSyncRequests(http), isEmpty);
    expect(_fileSyncRequests(http), isEmpty);
  });

  testWidgets('local load does not trigger server syncs', (tester) async {
    final http = _transport(_signInServer());
    final runtime = await _bootstrap(http, picker: _RecordingPicker());
    _disposeAfterTest(tester, runtime);
    await _openSignedInApp(tester, runtime, http);

    await _openMenuEntry(tester, 'load');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    expect(_configSyncRequests(http), isEmpty);
    expect(_fileSyncRequests(http), isEmpty);
  });

  testWidgets('background timer re-syncs at the configured interval', (
    tester,
  ) async {
    final http = _transport(_signInServer());
    final runtime = await _bootstrap(http, checkIntervalMs: 1000);
    _disposeAfterTest(tester, runtime);
    await _openSignedInApp(tester, runtime, http);

    await tester.pump(const Duration(seconds: 2));
    await _waitFor(
      tester,
      () =>
          _configSyncRequests(http).isNotEmpty &&
          _fileSyncRequests(http).isNotEmpty,
    );

    expect(_configSyncRequests(http), isNotEmpty);
    expect(_fileSyncRequests(http), isNotEmpty);
  });
}
