// Store/restore the whole client configuration through the server file store.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

Future<AiuiRuntime> _bootstrap({String? initialText}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: initialText == null
      ? const AppConfigBootstrapOptions.memory()
      : AppConfigBootstrapOptions.memory(
          memoryStorage: AisetMemoryStorage(initialText: initialText),
        ),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pump(
  WidgetTester tester,
  AiuiRuntime runtime, {
  HttpClientPort? httpClient,
  String? token = 'test-token',
}) async {
  tester.view.physicalSize = const Size(1000, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        appConfig: runtime.appConfig,
        registry: runtime.registry,
        filePicker: runtime.configFilePicker,
        resolveServerOrigin: () => Uri.parse('https://server.test'),
        resolveApiToken: () => token,
        httpClient: httpClient,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('store serializes the config and PUTs the base64 source', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    Map<String, Object?>? putBody;
    final http = FakeHttpClient((request) {
      if (request.method == 'PUT' &&
          request.url.path == '/api/v1/files/app_settings') {
        putBody = jsonDecode(request.body!) as Map<String, Object?>;
        return jsonResponse(<String, Object?>{'ok': true, 'revision': 'rev-1'});
      }
      return errorResponse('NOT_FOUND', 'no route', status: 404);
    });

    await _pump(tester, runtime, httpClient: http);

    final store = find.byKey(const Key('settings-store-server'));
    await tester.ensureVisible(store);
    await tester.pumpAndSettle();
    await tester.tap(store);
    await tester.pumpAndSettle();

    expect(putBody, isNotNull);
    expect(putBody!['expected_revision'], isNull);
    final source = base64Decode(putBody!['source']! as String);
    final text = utf8.decode(source);
    expect(text, contains('"tools"'));
    expect(find.text('Settings stored on the server.'), findsOneWidget);
  });

  testWidgets('a second store overwrites the existing revision', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    String? revision;
    final revisions = <Object?>[];
    final http = FakeHttpClient((request) {
      final path = request.url.path;
      if (path != '/api/v1/files/app_settings') {
        return errorResponse('NOT_FOUND', 'no route', status: 404);
      }
      if (request.method == 'GET') {
        final current = revision;
        if (current == null) {
          return errorResponse('FILE_EMPTY', 'no file', status: 404);
        }
        return jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'file',
          'key': 'app_settings',
          'source': 'c291cmNl',
          'revision': current,
        });
      }
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      revisions.add(body['expected_revision']);
      revision = revision == null ? 'rev-1' : 'rev-2';
      return jsonResponse(<String, Object?>{'ok': true, 'revision': revision});
    });

    await _pump(tester, runtime, httpClient: http);

    final store = find.byKey(const Key('settings-store-server'));
    await tester.ensureVisible(store);
    await tester.pumpAndSettle();
    await tester.tap(store);
    await tester.pumpAndSettle();

    // Let the success snackbar clear the action.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.ensureVisible(store);
    await tester.pumpAndSettle();
    await tester.tap(store);
    await tester.pumpAndSettle();

    expect(revisions, <Object?>[null, 'rev-1']);
    expect(find.text('Settings stored on the server.'), findsOneWidget);
  });

  testWidgets('store bumps revision and timestamp locally and in the stored '
      'file', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    Map<String, Object?>? putBody;
    final http = FakeHttpClient((request) {
      if (request.method == 'PUT' &&
          request.url.path == '/api/v1/files/app_settings') {
        putBody = jsonDecode(request.body!) as Map<String, Object?>;
        return jsonResponse(<String, Object?>{'ok': true, 'revision': 'rev-1'});
      }
      return errorResponse('FILE_EMPTY', 'no file', status: 404);
    });

    await _pump(tester, runtime, httpClient: http);

    final store = find.byKey(const Key('settings-store-server'));
    await tester.ensureVisible(store);
    await tester.pumpAndSettle();
    await tester.tap(store);
    await tester.pumpAndSettle();

    expect(putBody, isNotNull);
    expect(runtime.appConfig.values.configRevision, 1);
    final timestamp = runtime.appConfig.values.configTimestamp;
    expect(timestamp, greaterThan(0));
    final text = utf8.decode(base64Decode(putBody!['source']! as String));
    final root = parse(text).storedValue() as Map;
    expect(root['revision'], 1);
    expect(root['timestamp'], timestamp);
  });

  testWidgets('store warns and cancel aborts when the server revision is not '
      'older', (tester) async {
    final runtime = await _bootstrap(
      initialText: '{ schema_version: 1, revision: 1, timestamp: 5 }',
    );
    _disposeAfterTest(tester, runtime);
    final serverSource = base64Encode(
      utf8.encode('{ schema_version: 1, revision: 2, timestamp: 10 }'),
    );
    var puts = 0;
    final http = FakeHttpClient((request) {
      if (request.url.path != '/api/v1/files/app_settings') {
        return errorResponse('NOT_FOUND', 'no route', status: 404);
      }
      if (request.method == 'GET') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'file',
          'key': 'app_settings',
          'source': serverSource,
          'revision': 'rev-1',
        });
      }
      if (request.method == 'PUT') {
        puts++;
        return jsonResponse(<String, Object?>{'ok': true, 'revision': 'rev-2'});
      }
      return errorResponse('NOT_FOUND', 'no route', status: 404);
    });

    await _pump(tester, runtime, httpClient: http);

    final store = find.byKey(const Key('settings-store-server'));
    await tester.ensureVisible(store);
    await tester.pumpAndSettle();
    await tester.tap(store);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('settings-store-overwrite-confirm')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('settings-store-overwrite-cancel')));
    await tester.pumpAndSettle();

    expect(puts, 0);
    expect(runtime.appConfig.values.configRevision, 1);
    expect(find.text('Settings stored on the server.'), findsNothing);

    await tester.ensureVisible(store);
    await tester.pumpAndSettle();
    await tester.tap(store);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-store-overwrite-proceed')));
    await tester.pumpAndSettle();

    expect(puts, 1);
    expect(runtime.appConfig.values.configRevision, 2);
    expect(find.text('Settings stored on the server.'), findsOneWidget);
  });

  testWidgets('restore confirms and loads the server copy', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final stored = base64Encode(
      utf8.encode('{ schema_version: 1, ui: { theme_mode: "dark" } }'),
    );
    final http = FakeHttpClient((request) {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/files/app_settings') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'file',
          'key': 'app_settings',
          'source': stored,
          'revision': 'rev-1',
        });
      }
      return errorResponse('NOT_FOUND', 'no route', status: 404);
    });

    await _pump(tester, runtime, httpClient: http);

    final restore = find.byKey(const Key('settings-restore-server'));
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-restore-confirm')), findsOneWidget);
    expect(
      find.text(
        'The server copy is not newer than the settings on this '
        'device.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-restore-apply')));
    await tester.pumpAndSettle();

    expect(runtime.appConfig.values.uiThemeMode, 'dark');
    expect(find.text('Settings restored from the server.'), findsOneWidget);
  });

  testWidgets('opening Settings offers a newer server copy', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final stored = base64Encode(
      utf8.encode(
        '{ schema_version: 1, revision: 1, timestamp: 10, '
        'ui: { theme_mode: "dark" } }',
      ),
    );
    final http = FakeHttpClient((request) {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/files/app_settings') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'document': 'file',
          'key': 'app_settings',
          'source': stored,
          'revision': 'rev-1',
        });
      }
      return errorResponse('NOT_FOUND', 'no route', status: 404);
    });

    await _pump(tester, runtime, httpClient: http);

    expect(find.byKey(const Key('settings-restore-offer')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-restore-offer-apply')));
    await tester.pumpAndSettle();

    expect(runtime.appConfig.values.uiThemeMode, 'dark');
    expect(runtime.appConfig.values.configRevision, 1);
  });

  testWidgets('both actions are disabled without an account token', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, token: null);

    final store = tester.widget<FilledButton>(
      find.byKey(const Key('settings-store-server')),
    );
    expect(store.onPressed, isNull);
    final restore = tester.widget<OutlinedButton>(
      find.byKey(const Key('settings-restore-server')),
    );
    expect(restore.onPressed, isNull);
  });
}
