// Codex editor: schema/description migration, ids, local/server stores.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/presentation/codex/codex_screen.dart';
import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

Future<AiuiRuntime> _bootstrap({String? stored}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: stored == null
      ? const AppConfigBootstrapOptions.memory()
      : AppConfigBootstrapOptions.memory(
          memoryStorage: AisetMemoryStorage(initialText: stored),
        ),
);

void _dispose(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

/// Fake user config remote with revision CAS.
final class _Remote {
  _Remote({this.config = const <String, Object?>{}});

  Map<String, Object?> config;
  String revision = 'rev-1';
  int puts = 0;

  late final FakeHttpClient http = FakeHttpClient((request) {
    if (request.method == 'GET') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'config': config,
        'revision': revision,
      });
    }
    if (request.method == 'PUT') {
      puts++;
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      config = (body['config'] as Map).cast<String, Object?>();
      revision = 'rev-${puts + 1}';
      return jsonResponse(<String, Object?>{'ok': true, 'revision': revision});
    }
    return errorResponse('NOT_FOUND', 'no route', status: 404);
  });
}

ServerConfigSync _sync(AiuiRuntime runtime, _Remote remote) => ServerConfigSync(
  store: runtime.appConfig.serverConfigStore,
  resolveOrigin: () => Uri.parse('https://server.test'),
  resolveApiToken: () => 'token',
  httpClient: remote.http,
);

AccountSession _connectedSession() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
  apiToken: 'token',
);

Future<void> _pump(
  WidgetTester tester,
  AiuiRuntime runtime, {
  ServerConfigSync? sync,
  bool serverGraphMode = false,
}) async {
  final session = _connectedSession();
  addTearDown(session.dispose);
  tester.view.physicalSize = const Size(900, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: CodexScreen(
        appConfig: runtime.appConfig,
        serverConfigSync: sync,
        accountSession: session,
        serverGraphMode: serverGraphMode,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const String _serverConfig = '''
{ schema_version: 1,
  ui: { theme_mode: "system" },
  server_config: { revision: "rev-1", saved_at: 1, dirty: false } }
''';

void main() {
  test('numeric ids auto-number and sort numerically', () {
    expect(nextCodexId(const <String>[]), '1');
    expect(nextCodexId(const <String>['1', '3']), '4');
    expect(nextCodexId(const <String>['a', '2']), '3');
    final ids = <String>['10', '2', 'b', '1']..sort(compareCodexIds);
    expect(ids, <String>['1', '2', '10', 'b']);
  });

  testWidgets('local codexes read description and legacy title', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      stored: '''
{ schema_version: 1,
  codices: { default_id: "1", definitions: [
    { id: "1", title: "Legacy name", instructions: "Old body", enabled: true }
  ] } }
''',
    );
    _dispose(tester, runtime);

    await _pump(tester, runtime);

    expect(find.byKey(const Key('codex-row-1')), findsOneWidget);
    expect(find.text('Legacy name'), findsWidgets);
  });

  testWidgets('local add auto-numbers and rejects a duplicate id', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      stored: '''
{ schema_version: 1,
  codices: { default_id: "2", definitions: [
    { id: "1", description: "One", instructions: "A", enabled: true },
    { id: "2", description: "Two", instructions: "B", enabled: true }
  ] } }
''',
    );
    _dispose(tester, runtime);
    await _pump(tester, runtime);

    await tester.tap(find.byKey(const Key('codex-add')));
    await tester.pumpAndSettle();
    final id = tester.widget<TextField>(find.byKey(const Key('codex-edit-id')));
    expect(id.controller!.text, '3');

    await tester.enterText(find.byKey(const Key('codex-edit-id')), '1');
    await tester.tap(find.byKey(const Key('codex-edit-save')));
    await tester.pumpAndSettle();
    expect(find.text('This ID is already used.'), findsOneWidget);
    expect(find.byKey(const Key('codex-edit-dialog')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('codex-edit-id')), '3');
    await tester.enterText(
      find.byKey(const Key('codex-edit-description')),
      'Three',
    );
    await tester.tap(find.byKey(const Key('codex-edit-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('codex-edit-dialog')), findsNothing);
    expect(find.byKey(const Key('codex-row-3')), findsOneWidget);
    final definitions =
        (runtime.appConfig.values.root['codices']! as Map)['definitions'];
    expect((definitions! as List).length, 3);
  });

  testWidgets('local default writes codices.default_id', (tester) async {
    final runtime = await _bootstrap(
      stored: '''
{ schema_version: 1,
  codices: { default_id: "1", definitions: [
    { id: "1", description: "One", instructions: "A", enabled: true },
    { id: "2", description: "Two", instructions: "B", enabled: true }
  ] } }
''',
    );
    _dispose(tester, runtime);
    await _pump(tester, runtime);

    await tester.tap(find.byKey(const Key('codex-default')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2 — Two').last);
    await tester.pumpAndSettle();

    final codices = runtime.appConfig.values.root['codices']! as Map;
    expect(codices['default_id'], '2');
  });

  testWidgets('server mode is the default on a server graph and re-reads', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _serverConfig);
    _dispose(tester, runtime);
    final remote = _Remote(
      config: <String, Object?>{
        'codices': <String, Object?>{
          '1': <String, Object?>{
            'version': 1,
            'description': 'Server one',
            'system_instructions': 'S1',
          },
        },
        'selection': <String, Object?>{'codex_id': 'assistant_default'},
      },
    );
    final sync = _sync(runtime, remote);
    addTearDown(sync.dispose);

    await _pump(tester, runtime, sync: sync, serverGraphMode: true);

    final toggle = tester.widget<SegmentedButton<bool>>(
      find.byKey(const Key('codex-mode')),
    );
    expect(toggle.selected, <bool>{true});
    expect(find.byKey(const Key('codex-row-1')), findsOneWidget);
    expect(find.text('Server one'), findsWidgets);
    expect(remote.puts, 0);
  });

  testWidgets('server default writes selection.codex_id', (tester) async {
    final runtime = await _bootstrap(stored: _serverConfig);
    _dispose(tester, runtime);
    final remote = _Remote(
      config: <String, Object?>{
        'codices': <String, Object?>{
          '1': <String, Object?>{
            'version': 1,
            'description': 'Server one',
            'system_instructions': 'S1',
          },
        },
        'selection': <String, Object?>{'codex_id': 'assistant_default'},
      },
    );
    final sync = _sync(runtime, remote);
    addTearDown(sync.dispose);

    await _pump(tester, runtime, sync: sync, serverGraphMode: true);

    await tester.tap(find.byKey(const Key('codex-default')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('1 — Server one').last);
    await tester.pumpAndSettle();

    expect(remote.puts, 1);
    expect((remote.config['selection']! as Map)['codex_id'], '1');

    await tester.tap(find.byKey(const Key('codex-default')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining('Server default codex — assistant_default').last,
    );
    await tester.pumpAndSettle();

    expect(remote.puts, 2);
    expect(
      (remote.config['selection']! as Map)['codex_id'],
      'assistant_default',
    );
  });
}
