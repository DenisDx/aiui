// The advanced-mode "Speaker recognition" settings section: local
// `diarization.enabled` via the shared apply pipeline, server
// `voice_recognition.enabled` via ServerConfigSync.save, and its disabled
// state without a connected server.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

/// A stored document with the local toggle off and a server branch carrying
/// an unrelated `voice_recognition` key that a toggle must preserve.
const String _storedDocument = '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    voice_recognition: {
      enabled: false,
      threshold: 0.7,
    },
  },
}
''';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(initialText: _storedDocument),
  ),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

AccountSession _connectedSession() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
  apiToken: 'test-token',
);

Future<void> _pumpSettings(
  WidgetTester tester,
  AiuiRuntime runtime, {
  SettingsMode mode = SettingsMode.advanced,
  AccountSession? session,
  ServerConfigSync? sync,
}) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        initialMode: mode,
        appConfig: runtime.appConfig,
        registry: runtime.registry,
        filePicker: runtime.configFilePicker,
        accountSession: session,
        serverConfigSync: sync,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openPanel(WidgetTester tester) async {
  final panel = find.byKey(const Key('settings-speaker-recognition'));
  await tester.ensureVisible(panel);
  await tester.pumpAndSettle();
  await tester.tap(panel);
  await tester.pumpAndSettle();
}

/// A fake `/api/v1/config` endpoint with revision CAS.
final class _Remote {
  _Remote({this.config = const <String, Object?>{}});

  Map<String, Object?> config;
  String revision = 'rev-1';
  final List<Map<String, Object?>> puts = <Map<String, Object?>>[];

  late final FakeHttpClient http = FakeHttpClient(_handle);

  HttpTransportResponse _handle(HttpTransportRequest request) {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/api/v1/config') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'config': config,
        'revision': revision,
        'etag': revision,
        'updated_at': 900001,
      });
    }
    if (request.method == 'PUT' && path == '/api/v1/config') {
      final body = jsonDecode(request.body!) as Map<String, Object?>;
      puts.add(<String, Object?>{...body});
      if (body['expected_revision'] != revision) {
        return errorResponse(
          'REVISION_CONFLICT',
          'The user config changed; re-read before saving',
          status: 409,
        );
      }
      config =
          (body['config'] as Map).cast<String, Object?>();
      revision = 'rev-2';
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'revision': revision,
        'etag': revision,
        'updated_at': 900001,
      });
    }
    return errorResponse('NOT_FOUND', 'no route', status: 404);
  }
}

ServerConfigSync _syncFor(AiuiRuntime runtime, _Remote remote) =>
    ServerConfigSync(
      store: runtime.appConfig.serverConfigStore,
      resolveOrigin: () => Uri.parse('https://server.test'),
      resolveApiToken: () => 'test-token',
      httpClient: remote.http,
    );

void main() {
  testWidgets('the section is hidden in the basic mode', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime, mode: SettingsMode.basic);

    expect(find.byKey(const Key('settings-speaker-recognition')), findsNothing);
    expect(find.text('Speaker recognition'), findsNothing);
  });

  testWidgets('the section is present in the advanced mode', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);

    final panel = find.byKey(const Key('settings-speaker-recognition'));
    expect(panel, findsOneWidget);
    expect(find.text('Speaker recognition'), findsOneWidget);

    await _openPanel(tester);
    expect(
      find.byKey(const Key('settings-speaker-recognition-local')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settings-speaker-recognition-server')),
      findsOneWidget,
    );
    expect(find.text('Local recognition'), findsOneWidget);
    expect(find.text('Server recognition'), findsOneWidget);
  });

  testWidgets('the local switch writes diarization.enabled', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);
    await _openPanel(tester);

    final local = find.byKey(const Key('settings-speaker-recognition-local'));
    expect(tester.widget<SwitchListTile>(local).value, isFalse);
    expect(runtime.appConfig.values.diarizationEnabled, isFalse);

    await tester.ensureVisible(local);
    await tester.pumpAndSettle();
    await tester.tap(local);
    await tester.pumpAndSettle();

    expect(runtime.appConfig.values.diarizationEnabled, isTrue);
    expect(runtime.appConfig.values.diarization['enabled'], isTrue);
    // The server toggle is independent and stays off.
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('settings-speaker-recognition-server')),
          )
          .value,
      isFalse,
    );
  });

  testWidgets('the server switch saves voice_recognition.enabled', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: const <String, Object?>{
        'voice_recognition': <String, Object?>{
          'enabled': false,
          'threshold': 0.7,
        },
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final server = find.byKey(const Key('settings-speaker-recognition-server'));
    final tile = tester.widget<SwitchListTile>(server);
    expect(tile.value, isFalse);
    expect(tile.onChanged, isNotNull);

    await tester.ensureVisible(server);
    await tester.pumpAndSettle();
    await tester.tap(server);
    await tester.pumpAndSettle();

    expect(remote.puts, hasLength(1));
    final body = remote.puts.single;
    final config = body['config'] as Map<String, Object?>;
    final branch = config['voice_recognition'] as Map<String, Object?>;
    expect(branch['enabled'], isTrue);
    expect(branch['threshold'], 0.7);
    expect(body['expected_revision'], 'rev-1');

    // The local synced branch reflects the saved value.
    expect(
      runtime.appConfig.serverConfigContent['voice_recognition'],
      <String, Object?>{'enabled': true, 'threshold': 0.7},
    );
    expect(tester.widget<SwitchListTile>(server).value, isTrue);
  });

  testWidgets('the server switch is disabled with a hint without a server', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);
    await _openPanel(tester);

    final server = find.byKey(const Key('settings-speaker-recognition-server'));
    expect(tester.widget<SwitchListTile>(server).onChanged, isNull);
    expect(
      find.text('Connect to an AIUI server to change this setting.'),
      findsOneWidget,
    );

    // The local switch stays usable offline.
    final local = find.byKey(const Key('settings-speaker-recognition-local'));
    expect(tester.widget<SwitchListTile>(local).onChanged, isNotNull);
  });

  testWidgets('the server switch is disabled without an active token', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    final remote = _Remote();
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    expect(session.apiToken, isNull);
    final server = find.byKey(const Key('settings-speaker-recognition-server'));
    expect(tester.widget<SwitchListTile>(server).onChanged, isNull);
    expect(
      find.text('Connect to an AIUI server to change this setting.'),
      findsOneWidget,
    );
  });
}
