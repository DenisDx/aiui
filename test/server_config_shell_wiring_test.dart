// Shell wiring for `server_config` conflicts (T54, follow-up to T53-F1).
//
// A pending [ServerConfigSync.pendingConflict] must surface the conflict dialog
// once and the user's choice must resolve through the sync controller.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

const String _debugOrigin = 'http://localhost:8081';

const Map<String, Object?> _serverConfig = <String, Object?>{
  'nodes': <String, Object?>{
    'server': <String, Object?>{},
  },
};

/// An authenticated server whose `/api/v1/config` always reports
/// [_serverConfig] and rejects a write with `REVISION_CONFLICT`.
HttpClientPort _transport(FakeAuthServer auth) {
  return FakeAuthHttpClient((request) async {
    final path = request.url.path;
    if (path.contains('/auth/')) return auth.handle(request);
    switch (path) {
      case '/api/v1/config':
        if (request.method == 'GET') {
          return jsonResponse(<String, Object?>{
            'ok': true,
            'document': 'shared',
            'config': _serverConfig,
            'revision': 'srv-1',
            'etag': 'srv-1',
          });
        }
        return errorResponse(
          'REVISION_CONFLICT',
          'the config changed; re-read before saving',
          status: 409,
        );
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
}

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

/// Polls [condition] under real async until it holds or the budget is spent.
Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() async {
    for (var attempt = 0; attempt < 500; attempt++) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  });
  expect(condition(), isTrue);
}

void main() {
  testWidgets(
    'a pending server-config conflict shows one dialog and resolves on choice',
    (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final auth = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
      );
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfigOptions: AppConfigBootstrapOptions.memory(
          memoryStorage: AisetMemoryStorage(
            initialText:
                '{ schema_version: 1, '
                'debug: { server_base_url: "$_debugOrigin" } }',
          ),
        ),
        recoveryKeyStore: store,
        httpClient: _transport(auth),
      );
      _disposeAfterTest(tester, runtime);

      final sync = runtime.serverConfigSync;
      expect(sync, isNotNull);
      final session = runtime.accountSession!;

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();

      // The restored key logs in and the startup sync adopts the clean local
      // branch, so the later conflict below is the only pending one.
      await _waitFor(tester, () => session.state == AccountState.active);
      await _waitFor(
        tester,
        () => !sync!.busy && sync.store.read().revision == 'srv-1',
      );
      expect(sync!.pendingConflict, isNull);

      // Make the device dirty against a stale revision: the next upload is
      // rejected with a 409 and surfaces a conflict.
      await runtime.serverConfigSync!.store.write(
        const ServerConfigLocalState(
          content: <String, Object?>{
            'nodes': <String, Object?>{
              'device': <String, Object?>{},
            },
          },
          revision: 'stale-rev',
          dirty: true,
        ),
      );
      await tester.runAsync(() => runtime.serverConfigSync!.sync());
      await tester.pumpAndSettle();

      expect(sync.pendingConflict, isNotNull);
      expect(find.byKey(const Key('server-config-conflict')), findsOneWidget);
      // Only one dialog is presented for the pending conflict.
      await tester.pump();
      expect(find.byKey(const Key('server-config-conflict')), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('server-config-conflict-use-server')),
      );
      await _waitFor(tester, () => sync.pendingConflict == null);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('server-config-conflict')), findsNothing);
      expect(sync.pendingConflict, isNull);
      final local = sync.store.read();
      expect(local.content, _serverConfig);
      expect(local.revision, 'srv-1');
      expect(local.dirty, isFalse);
    },
  );
}
