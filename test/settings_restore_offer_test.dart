// After sign-in the shell syncs the whole configuration by hash and server
// `updated_at`; concurrent edits raise the single conflict popup.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/config_sync_state.dart';
import 'package:aiui/settings/config_sync_store.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

FakeAuthServer _signInServer() => bothAlgorithmServer(
  proofOutcome: const <String, Object?>{
    'ok': true,
    'code': 'TOKEN',
    'token': 'issued-api-token',
    'token_type': 'Bearer',
    'expires_at': '2026-12-07T01:00:00Z',
  },
);

class _FileServer {
  _FileServer({String? text})
    : source = text == null ? null : base64Encode(utf8.encode(text));

  String? source;
  String revision = 'rev-1';
  int updatedAt = 1000;
  final List<Map<String, Object?>> puts = <Map<String, Object?>>[];

  HttpClientPort transport(FakeAuthServer auth) =>
      FakeAuthHttpClient((request) async {
        if (request.url.path.contains('/auth/')) return auth.handle(request);
        switch (request.url.path) {
          case '/info':
            return jsonResponse(sampleInfo);
          case '/api/v1/account':
            return jsonResponse(sampleAccount);
          case '/api/v1/account/ledger':
            return jsonResponse(sampleLedger);
          case '/api/v1/files':
            return jsonResponse(<String, Object?>{
              'ok': true,
              'files': <Object?>[
                if (source != null)
                  <String, Object?>{
                    'key': 'app_settings',
                    'revision': revision,
                    'size': base64Decode(source!).length,
                    'updated_at': updatedAt,
                  },
              ],
            });
          case '/api/v1/files/app_settings':
            if (request.method == 'GET') {
              final current = source;
              if (current == null) {
                return errorResponse('FILE_EMPTY', 'no file', status: 404);
              }
              return jsonResponse(<String, Object?>{
                'ok': true,
                'document': 'file',
                'key': 'app_settings',
                'source': current,
                'revision': revision,
                'updated_at': updatedAt,
              });
            }
            if (request.method == 'PUT') {
              final body = jsonDecode(request.body!) as Map<String, Object?>;
              puts.add(<String, Object?>{...body});
              final expected = body['expected_revision'] as String?;
              if (source == null && expected != null) {
                return errorResponse(
                  'REVISION_CONFLICT',
                  'exists',
                  status: 409,
                );
              }
              if (source != null && expected != revision) {
                return errorResponse(
                  'REVISION_CONFLICT',
                  'stale',
                  status: 409,
                );
              }
              source = body['source']! as String;
              revision = 'rev-2';
              updatedAt = 2000;
              return jsonResponse(<String, Object?>{
                'ok': true,
                'revision': revision,
              });
            }
            return errorResponse(
              'NOT_FOUND',
              'unknown path',
              status: 404,
            );
          default:
            return errorResponse('NOT_FOUND', 'unknown path', status: 404);
        }
      });
}

Future<AiuiRuntime> _bootstrap(
  HttpClientPort http, {
  ConfigSyncStore? configSyncStore,
}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'server: { endpoint: "" }, '
          'debug: { server_base_url: "http://localhost:8081" } }',
    ),
  ),
  recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
  configSyncStore:
      configSyncStore ?? ConfigSyncStore(InMemoryConfigSyncBackend()),
  httpClient: http,
  secrets: MapSecretsProvider(const <String, String>{}),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _signIn(WidgetTester tester, AiuiRuntime runtime) async {
  final session = runtime.accountSession!;
  session.useMnemonic(referencePhrase);
  await tester.pump();
  await tester.runAsync(() async {
    await session.login();
  });
  await tester.pumpAndSettle();
}

/// Polls [condition] under real async until it holds or the budget is spent.
Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int attempts = 500,
}) async {
  for (var attempt = 0; attempt < attempts; attempt++) {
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
) async {
  await tester.pumpWidget(AiuiApp(runtime: runtime));
  await tester.pumpAndSettle();
  // Close the start screen without creating a key.
  await tester.tap(find.byKey(const Key('start-screen-close')));
  await tester.pumpAndSettle();
  await _signIn(tester, runtime);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a clean local config silently adopts the server copy after sign-in',
    (tester) async {
      final auth = _signInServer();
      final server = _FileServer(
        text:
            '{ schema_version: 1, ui: { theme_mode: "dark" } }',
      );
      final runtime = await _bootstrap(server.transport(auth));
      _disposeAfterTest(tester, runtime);

      await _openSignedInApp(tester, runtime);
      await _waitFor(
        tester,
        () => runtime.appConfig.values.uiThemeMode == 'dark',
      );

      expect(find.byKey(const Key('settings-restore-offer')), findsNothing);
      expect(find.byKey(const Key('config-sync-conflict')), findsNothing);
      expect(runtime.appConfig.values.uiThemeMode, 'dark');
      expect(runtime.appConfig.values.configRevision, 0);
    },
  );

  testWidgets('no stored copy leaves the local config untouched', (
    tester,
  ) async {
    final auth = _signInServer();
    final server = _FileServer();
    final runtime = await _bootstrap(server.transport(auth));
    _disposeAfterTest(tester, runtime);

    await _openSignedInApp(tester, runtime);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-restore-offer')), findsNothing);
    expect(find.byKey(const Key('config-sync-conflict')), findsNothing);
    expect(runtime.appConfig.values.uiThemeMode, isNot('dark'));
  });

  testWidgets('matching sync metadata does not reload the server copy', (
    tester,
  ) async {
    final auth = _signInServer();
    final server = _FileServer(
      text: '{ schema_version: 1, ui: { theme_mode: "dark" } }',
    );
    final store = ConfigSyncStore(InMemoryConfigSyncBackend());
    final runtime = await _bootstrap(server.transport(auth), configSyncStore: store);
    _disposeAfterTest(tester, runtime);
    final localText = (await runtime.appConfig.controller!.export()).sourceText!;
    await store.save(
      ConfigSyncMetadata(
        savedRevision: server.revision,
        savedUpdatedAt: server.updatedAt,
        savedLocalHash: configSyncHash(localText),
      ),
    );

    await _openSignedInApp(tester, runtime);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('config-sync-conflict')), findsNothing);
    expect(runtime.appConfig.values.uiThemeMode, isNot('dark'));
  });

  testWidgets(
    'concurrent local edit and server change shows one conflict popup; '
    'take from server loads it',
    (tester) async {
      final auth = _signInServer();
      final server = _FileServer(
        text: '{ schema_version: 1, ui: { theme_mode: "dark" } }',
      );
      final store = ConfigSyncStore(InMemoryConfigSyncBackend());
      await store.save(
        ConfigSyncMetadata(
          savedRevision: 'old-revision',
          savedUpdatedAt: 500,
          savedLocalHash: configSyncHash('an older local config'),
        ),
      );
      final runtime = await _bootstrap(server.transport(auth), configSyncStore: store);
      _disposeAfterTest(tester, runtime);

      await _openSignedInApp(tester, runtime);
      await _waitFor(
        tester,
        () => runtime.configSyncState.pendingConflict != null,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('config-sync-conflict')), findsOneWidget);
      expect(
        find.text(
          'Another device changed this configuration (for example, you '
          'edited settings on another device).',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('config-sync-conflict-take-server')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('config-sync-conflict-replace-server')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('config-sync-conflict-take-server')),
      );
      await tester.pumpAndSettle();
      await _waitFor(
        tester,
        () => runtime.appConfig.values.uiThemeMode == 'dark',
      );

      expect(find.byKey(const Key('config-sync-conflict')), findsNothing);
      expect(runtime.configSyncState.pendingConflict, isNull);
      expect(runtime.configSyncState.configStored, isTrue);
      final metadata = await store.load();
      expect(metadata.savedRevision, server.revision);
      expect(metadata.savedUpdatedAt, server.updatedAt);
    },
  );

  testWidgets(
    'closing the conflict popup with X takes the server copy',
    (tester) async {
      final auth = _signInServer();
      final server = _FileServer(
        text: '{ schema_version: 1, ui: { theme_mode: "dark" } }',
      );
      final store = ConfigSyncStore(InMemoryConfigSyncBackend());
      await store.save(
        ConfigSyncMetadata(
          savedRevision: 'old-revision',
          savedUpdatedAt: 500,
          savedLocalHash: configSyncHash('an older local config'),
        ),
      );
      final runtime = await _bootstrap(server.transport(auth), configSyncStore: store);
      _disposeAfterTest(tester, runtime);

      await _openSignedInApp(tester, runtime);
      await _waitFor(
        tester,
        () => runtime.configSyncState.pendingConflict != null,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('config-sync-conflict-close')));
      await tester.pumpAndSettle();
      await _waitFor(
        tester,
        () => runtime.appConfig.values.uiThemeMode == 'dark',
      );

      expect(find.byKey(const Key('config-sync-conflict')), findsNothing);
      expect(runtime.configSyncState.pendingConflict, isNull);
      expect(server.puts, isEmpty);
    },
  );

  testWidgets('replace the server copy uploads the local config', (
    tester,
  ) async {
    final auth = _signInServer();
    final server = _FileServer(
      text: '{ schema_version: 1, ui: { theme_mode: "dark" } }',
    );
    final store = ConfigSyncStore(InMemoryConfigSyncBackend());
    await store.save(
      ConfigSyncMetadata(
        savedRevision: 'old-revision',
        savedUpdatedAt: 500,
        savedLocalHash: configSyncHash('an older local config'),
      ),
    );
    final runtime = await _bootstrap(server.transport(auth), configSyncStore: store);
    _disposeAfterTest(tester, runtime);

    await _openSignedInApp(tester, runtime);
    await _waitFor(
      tester,
      () => runtime.configSyncState.pendingConflict != null,
    );
    await tester.pumpAndSettle();
    final localText =
        (await runtime.appConfig.controller!.export()).sourceText!;

    await tester.tap(
      find.byKey(const Key('config-sync-conflict-replace-server')),
    );
    await tester.pumpAndSettle();
    await _waitFor(
      tester,
      () => runtime.configSyncState.pendingConflict == null,
    );

    expect(server.puts, hasLength(1));
    expect(server.puts.single['expected_revision'], 'rev-1');
    expect(
      utf8.decode(base64Decode(server.puts.single['source']! as String)),
      localText,
    );
    expect(runtime.appConfig.values.uiThemeMode, isNot('dark'));
    expect(runtime.configSyncState.configStored, isTrue);
  });
}
