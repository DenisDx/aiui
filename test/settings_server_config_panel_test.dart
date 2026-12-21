// The merged "Server configuration" panel (server address + account actions +
// external MCP editor + upload/reset) and the conflict dialog.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/server/server_models.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

const String _storedDocument = '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    mcp: {
      servers: [
        {
          name: 'search',
          address: 'https://search.example.com/mcp',
          key: '...',
          enabled: false,
          functions: ['find'],
        },
      ],
    },
  },
}
''';

Future<AiuiRuntime> _bootstrap({String document = _storedDocument}) =>
    bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(initialText: document),
      ),
    );

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

/// A session that holds an API token, i.e. the connected server state.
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
  AccountSession? session,
  ServerConfigSync? sync,
  Size size = const Size(1000, 1800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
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

/// Expands the merged server card when the narrow adaptive default collapsed it.
Future<void> _openServer(WidgetTester tester) async {
  if (find.byKey(const Key('settings-server-address')).evaluate().isNotEmpty) {
    return;
  }
  await tester.tap(find.byKey(const Key('settings-server')));
  await tester.pumpAndSettle();
}

/// Expands the nested "External MCP servers" subsection.
Future<void> _openMcp(WidgetTester tester) async {
  await _openServer(tester);
  final mcp = find.byKey(const Key('settings-server-config-mcp'));
  await tester.ensureVisible(mcp);
  await tester.pumpAndSettle();
  await tester.tap(mcp);
  await tester.pumpAndSettle();
}

/// Expands the nested "Model settings" subsection.
Future<void> _openTemplates(WidgetTester tester) async {
  await _openServer(tester);
  final templates = find.byKey(const Key('settings-server-config-templates'));
  await tester.ensureVisible(templates);
  await tester.pumpAndSettle();
  await tester.tap(templates);
  await tester.pumpAndSettle();
}

/// Taps the upload action after scrolling it into view.
Future<void> _tapUpload(WidgetTester tester) async {
  final upload = find.byKey(const Key('settings-server-config-upload'));
  await tester.ensureVisible(upload);
  await tester.pumpAndSettle();
  await tester.tap(upload);
  await tester.pumpAndSettle();
}

/// The `mcp.servers` list captured in a recorded PUT body.
List<Object?> _putServers(Map<String, Object?> put) {
  final config = put['config'] as Map<String, Object?>;
  final mcp = config['mcp'] as Map<String, Object?>;
  return mcp['servers'] as List<Object?>;
}

/// A fake `/api/v1/config` endpoint with revision CAS.
final class _Remote {
  _Remote({
    this.config = const <String, Object?>{},
    this.nextRevision = 'rev-2',
    this.normalizedConfig,
    this.templates = const <Map<String, Object?>>[],
    this.appliedConfig,
    this.applyRevision = 'rev-applied',
  });

  Map<String, Object?> config;
  String revision = 'rev-1';
  String nextRevision;
  int updatedAt = 900001;

  /// Config returned by the GET after a successful PUT, when set.
  Map<String, Object?>? normalizedConfig;
  final List<Map<String, Object?>> puts = <Map<String, Object?>>[];
  int deletes = 0;

  /// Templates returned by `GET /api/v1/graph/templates`.
  final List<Map<String, Object?>> templates;

  /// Config reported after a template apply; the current config when absent.
  Map<String, Object?>? appliedConfig;

  /// Revision reported after a template apply.
  String applyRevision;

  /// Template ids received by the apply endpoint, in call order.
  final List<String> appliedIds = <String>[];

  late final FakeHttpClient http = FakeHttpClient(_handle);

  HttpTransportResponse _handle(HttpTransportRequest request) {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/api/v1/graph/templates') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'templates': templates,
      });
    }
    if (request.method == 'POST' &&
        path.startsWith('/api/v1/graph/templates/')) {
      final segments = request.url.pathSegments;
      appliedIds.add(segments[segments.length - 2]);
      config = appliedConfig ?? config;
      revision = applyRevision;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'config': config,
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
    if (request.method == 'GET') {
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'config': config,
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
    if (request.method == 'PUT') {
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
          normalizedConfig ?? (body['config'] as Map).cast<String, Object?>();
      revision = nextRevision;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
      });
    }
    if (request.method == 'DELETE') {
      deletes++;
      config = const <String, Object?>{};
      revision = nextRevision;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'document': 'shared',
        'revision': revision,
        'etag': revision,
        'updated_at': updatedAt,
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

const Map<String, Object?> _storedServers = <String, Object?>{
  'mcp': <String, Object?>{
    'servers': <Object?>[
      <String, Object?>{
        'name': 'search',
        'address': 'https://search.example.com/mcp',
        'key': '...',
        'enabled': false,
        'functions': <String>['find'],
      },
    ],
  },
};

ServerConfigSyncConflict _conflict() => const ServerConfigSyncConflict(
  server: ServerConfigDocument(
    config: <String, Object?>{
      'nodes': <String, Object?>{'server': <String, Object?>{}},
    },
    revision: 'server-rev',
  ),
  local: ServerConfigLocalState(
    content: <String, Object?>{
      'nodes': <String, Object?>{'device': <String, Object?>{}},
    },
    revision: 'device-rev',
    dirty: true,
  ),
);

void main() {
  testWidgets('basic mode shows the merged server configuration', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);

    expect(find.byKey(const Key('settings-server')), findsOneWidget);
    expect(find.text('Server configuration'), findsOneWidget);
    await _openServer(tester);
    expect(find.byKey(const Key('settings-server-address')), findsOneWidget);
    // The old placeholder panel is gone.
    expect(find.byKey(const Key('settings-server-config')), findsNothing);

    await _openMcp(tester);
    expect(find.text('External MCP servers'), findsOneWidget);
    expect(
      find.byKey(const Key('settings-server-config-mcp-add')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settings-server-config-mcp-address-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settings-server-config-mcp-remove-0')),
      findsOneWidget,
    );
  });

  testWidgets('adding and removing an MCP row edits the drafts', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    await tester.tap(find.byKey(const Key('settings-server-config-mcp-add')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('settings-server-config-mcp-address-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('settings-server-config-mcp-remove-1')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-server-config-mcp-remove-0')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('settings-server-config-mcp-remove-1')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('settings-server-config-mcp-address-0')),
      findsOneWidget,
    );
    final remaining = tester.widget<TextFormField>(
      find.byKey(const Key('settings-server-config-mcp-address-0')),
    );
    expect(remaining.initialValue, isEmpty);
  });

  testWidgets('a wide MCP row keeps all controls on one line', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    final address = find.byKey(
      const Key('settings-server-config-mcp-address-0'),
    );
    final token = find.byKey(const Key('settings-server-config-mcp-token-0'));
    final timeout = find.byKey(
      const Key('settings-server-config-mcp-timeout-0'),
    );
    final remove = find.byKey(
      const Key('settings-server-config-mcp-remove-0'),
    );

    final top = tester.getTopLeft(address).dy;
    expect(tester.getTopLeft(token).dy, top);
    expect(tester.getTopLeft(timeout).dy, top);
    expect(tester.getTopLeft(remove).dy, top);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow MCP row stacks the address above the rest', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(
      tester,
      runtime,
      session: session,
      sync: sync,
      size: const Size(360, 1600),
    );
    await _openServer(tester);
    await _openMcp(tester);

    final address = find.byKey(
      const Key('settings-server-config-mcp-address-0'),
    );
    final token = find.byKey(const Key('settings-server-config-mcp-token-0'));
    final timeout = find.byKey(
      const Key('settings-server-config-mcp-timeout-0'),
    );

    final addressTop = tester.getTopLeft(address).dy;
    final timeoutTop = tester.getTopLeft(timeout).dy;
    expect(timeoutTop, greaterThan(addressTop));
    expect(tester.getTopLeft(token).dy, timeoutTop);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the MCP editor and actions are disabled without a connection', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);
    await _openMcp(tester);

    expect(find.text('Connect to a server to configure it.'), findsWidgets);

    final add = tester.widget<OutlinedButton>(
      find.byKey(const Key('settings-server-config-mcp-add')),
    );
    expect(add.onPressed, isNull);
    final remove = tester.widget<IconButton>(
      find.byKey(const Key('settings-server-config-mcp-remove-0')),
    );
    expect(remove.onPressed, isNull);
    final upload = tester.widget<FilledButton>(
      find.byKey(const Key('settings-server-config-upload')),
    );
    expect(upload.onPressed, isNull);
    final reset = tester.widget<OutlinedButton>(
      find.byKey(const Key('settings-server-config-reset')),
    );
    expect(reset.onPressed, isNull);

    // The address field and account actions stay usable.
    final address = tester.widget<TextField>(
      find.byKey(const Key('settings-server-address')),
    );
    expect(address.enabled, isTrue);
  });

  testWidgets('upload sends the full URL and adopts the server response', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final normalized = <String, Object?>{
      'mcp': <String, Object?>{
        'servers': <Object?>[
          <String, Object?>{
            'name': 'search',
            'address': 'https://normalized.example.com/mcp',
            'key': '...',
            'enabled': false,
            'functions': <String>['find'],
          },
        ],
      },
    };
    final remote = _Remote(
      config: _storedServers,
      normalizedConfig: normalized,
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    await tester.enterText(
      find.byKey(const Key('settings-server-config-mcp-address-0')),
      'https://search.example.com:8443/mcp',
    );
    await tester.pumpAndSettle();

    final upload = find.byKey(const Key('settings-server-config-upload'));
    await tester.ensureVisible(upload);
    await tester.pumpAndSettle();
    await tester.tap(upload);
    await tester.pumpAndSettle();

    final put = remote.http.requests.lastWhere(
      (request) => request.method == 'PUT',
    );
    final body = jsonDecode(put.body!) as Map<String, Object?>;
    final config = body['config'] as Map<String, Object?>;
    final mcp = config['mcp'] as Map<String, Object?>;
    expect(mcp['servers'], <Object?>[
      <String, Object?>{
        'name': 'search',
        'address': 'https://search.example.com:8443/mcp',
        'key': '...',
        'enabled': false,
        'functions': <String>['find'],
      },
    ]);
    expect(body['expected_revision'], 'rev-1');

    // The re-read replaces the local draft (the normalized address is shown).
    expect(find.text('https://normalized.example.com/mcp'), findsOneWidget);
    expect(find.text('Server configuration saved.'), findsOneWidget);
  });

  testWidgets('upload stays disabled until the MCP drafts change', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    FilledButton uploadButton() => tester.widget<FilledButton>(
      find.byKey(const Key('settings-server-config-upload')),
    );
    expect(uploadButton().onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('settings-server-config-mcp-address-0')),
      'https://search.example.com:8443/mcp',
    );
    await tester.pumpAndSettle();
    expect(uploadButton().onPressed, isNotNull);

    await _tapUpload(tester);
    expect(remote.puts, hasLength(1));
    expect(uploadButton().onPressed, isNull);
  });

  testWidgets('an invalid address shows an error and a valid URL clears it', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    final address = find.byKey(
      const Key('settings-server-config-mcp-address-0'),
    );
    await tester.enterText(address, 'search.example.com');
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid http(s) URL'), findsOneWidget);

    await tester.enterText(address, 'https://search.example.com/mcp');
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid http(s) URL'), findsNothing);
  });

  testWidgets('the timeout field accepts seconds and rejects other text', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    final timeout = find.byKey(
      const Key('settings-server-config-mcp-timeout-0'),
    );
    expect(timeout, findsOneWidget);

    const invalidTimeout = 'Enter a whole number of seconds (1–3600)';

    await tester.enterText(timeout, '30');
    await tester.pumpAndSettle();
    expect(find.text('30'), findsOneWidget);
    expect(find.text(invalidTimeout), findsNothing);

    // The server caps the timeout at 3600 seconds.
    await tester.enterText(timeout, '5000');
    await tester.pumpAndSettle();
    expect(find.text(invalidTimeout), findsOneWidget);

    // An out-of-range timeout blocks the upload.
    await _tapUpload(tester);
    expect(remote.puts, isEmpty);
    expect(find.text(invalidTimeout), findsWidgets);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.enterText(timeout, 'soon');
    await tester.pumpAndSettle();
    expect(find.text(invalidTimeout), findsOneWidget);
  });

  testWidgets('upload sends a set timeout and omits an empty one', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    final timeout = find.byKey(
      const Key('settings-server-config-mcp-timeout-0'),
    );
    await tester.enterText(timeout, '45');
    await tester.pumpAndSettle();
    await _tapUpload(tester);

    expect(remote.puts, hasLength(1));
    final withTimeout = _putServers(remote.puts.single).single;
    expect((withTimeout as Map<String, Object?>)['timeout'], 45);

    // Dismiss the success snackbar so it does not cover the next tap.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Whitespace clears the field: the key must be omitted, not set to null.
    await tester.enterText(timeout, '   ');
    await tester.pumpAndSettle();
    await _tapUpload(tester);

    expect(remote.puts, hasLength(2));
    final withoutTimeout = _putServers(remote.puts.last).single;
    expect(
      (withoutTimeout as Map<String, Object?>).containsKey('timeout'),
      isFalse,
    );
  });

  testWidgets(
    'the model settings voice edits selection.voice and preserves model_id',
    (tester) async {
      const document = '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    selection: {
      model_id: 'qwen-omni',
      voice: 'Tina',
    },
  },
}
''';
      final runtime = await _bootstrap(document: document);
      _disposeAfterTest(tester, runtime);
      final session = _connectedSession();
      addTearDown(session.dispose);
      final remote = _Remote(
        config: const <String, Object?>{
          'selection': <String, Object?>{
            'model_id': 'qwen-omni',
            'voice': 'Tina',
          },
        },
      );
      final sync = _syncFor(runtime, remote);
      addTearDown(sync.dispose);

      await _pumpSettings(tester, runtime, session: session, sync: sync);
      await _openTemplates(tester);

      expect(find.text('Model settings'), findsOneWidget);
      final field = find.byKey(const Key('settings-server-config-voice'));
      expect(field, findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, 'Tina');

      await tester.enterText(field, '  Mei  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(remote.puts, hasLength(1));
      var selection =
          ((remote.puts.last['config'] as Map)['selection'] as Map)
              .cast<String, Object?>();
      expect(selection['voice'], 'Mei');
      expect(selection['model_id'], 'qwen-omni');

      await tester.enterText(field, '   ');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      expect(remote.puts, hasLength(2));
      selection =
          ((remote.puts.last['config'] as Map)['selection'] as Map)
              .cast<String, Object?>();
      expect(selection.containsKey('voice'), isFalse);
      expect(selection['model_id'], 'qwen-omni');
    },
  );

  testWidgets(
    'the model settings voice saves on focus loss without erasing',
    (tester) async {
      const document = '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    selection: {
      model_id: 'qwen-omni',
      voice: 'Tina',
    },
  },
}
''';
      final runtime = await _bootstrap(document: document);
      _disposeAfterTest(tester, runtime);
      final session = _connectedSession();
      addTearDown(session.dispose);
      final remote = _Remote(
        config: const <String, Object?>{
          'selection': <String, Object?>{
            'model_id': 'qwen-omni',
            'voice': 'Tina',
          },
        },
      );
      final sync = _syncFor(runtime, remote);
      addTearDown(sync.dispose);

      await _pumpSettings(tester, runtime, session: session, sync: sync);
      await _openTemplates(tester);

      final field = find.byKey(const Key('settings-server-config-voice'));
      await tester.enterText(field, 'Mei');
      expect(tester.widget<TextField>(field).controller!.text, 'Mei');

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(field).controller!.text, 'Mei');
      expect(remote.puts, hasLength(1));
      final selection =
          ((remote.puts.single['config'] as Map)['selection'] as Map)
              .cast<String, Object?>();
      expect(selection['voice'], 'Mei');
      expect(selection['model_id'], 'qwen-omni');
    },
  );

  testWidgets('voice Enter followed by focus loss does not submit twice', (
    tester,
  ) async {
    const document = '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    selection: {
      model_id: 'qwen-omni',
      voice: 'Tina',
    },
  },
}
''';
    final runtime = await _bootstrap(document: document);
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: const <String, Object?>{
        'selection': <String, Object?>{
          'model_id': 'qwen-omni',
          'voice': 'Tina',
        },
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openTemplates(tester);

    final field = find.byKey(const Key('settings-server-config-voice'));
    await tester.enterText(field, 'Mei');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));
    expect(tester.widget<TextField>(field).controller!.text, 'Mei');
  });

  testWidgets('an empty or invalid address blocks the upload', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers);
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    final address = find.byKey(
      const Key('settings-server-config-mcp-address-0'),
    );
    await tester.enterText(address, '');
    await tester.pumpAndSettle();
    // An empty address is not pre-marked before an upload is attempted.
    expect(find.text('Enter a valid http(s) URL'), findsNothing);

    await _tapUpload(tester);
    expect(remote.puts, isEmpty);
    expect(find.text('Enter a valid http(s) URL'), findsWidgets);

    // Let the snackbar disappear before the next attempt.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.enterText(address, 'search.example.com');
    await tester.pumpAndSettle();
    await _tapUpload(tester);
    expect(remote.puts, isEmpty);
    expect(find.text('Enter a valid http(s) URL'), findsWidgets);
  });

  testWidgets('reset confirms, deletes the user layer and adopts the default', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(config: _storedServers, nextRevision: 'rev-9');
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openMcp(tester);

    final reset = find.byKey(const Key('settings-server-config-reset'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();

    expect(find.text('Reset server config?'), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('settings-server-config-reset-apply')),
    );
    await tester.pumpAndSettle();

    expect(remote.deletes, 1);
    expect(remote.puts, isEmpty);
    expect(find.text('Server configuration reset to default.'), findsOneWidget);
    expect(find.text('No external MCP servers.'), findsOneWidget);
    expect(
      find.byKey(const Key('settings-server-config-mcp-remove-0')),
      findsNothing,
    );
  });

  testWidgets(
    'the graph templates picker loads, describes and confirms an apply',
    (tester) async {
      final runtime = await _bootstrap();
      _disposeAfterTest(tester, runtime);
      final session = _connectedSession();
      addTearDown(session.dispose);
      final remote = _Remote(
        config: _storedServers,
        templates: const <Map<String, Object?>>[
          <String, Object?>{
            'id': 'assistant_omni',
            'description': 'Default assistant on qwen omni-realtime',
          },
          <String, Object?>{
            'id': 'fast_voice',
            'description': 'Voice-first preset',
          },
        ],
        appliedConfig: <String, Object?>{
          'nodes': <String, Object?>{'voice': <String, Object?>{}},
        },
        applyRevision: 'rev-7',
      );
      final sync = _syncFor(runtime, remote);
      addTearDown(sync.dispose);

      await _pumpSettings(tester, runtime, session: session, sync: sync);
      await _openTemplates(tester);

      expect(find.text('assistant_omni'), findsOneWidget);
      expect(
        find.text('Default assistant on qwen omni-realtime'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('settings-server-config-template-description')),
        findsOneWidget,
      );

      // Selecting another template shows its description.
      final select = find.byKey(
        const Key('settings-server-config-template-select'),
      );
      await tester.ensureVisible(select);
      await tester.pumpAndSettle();
      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.text('fast_voice').last);
      await tester.pumpAndSettle();
      expect(find.text('Voice-first preset'), findsOneWidget);
      expect(
        find.text('Default assistant on qwen omni-realtime'),
        findsNothing,
      );

      // The apply action asks for confirmation before the POST.
      final apply = find.byKey(
        const Key('settings-server-config-template-apply'),
      );
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('settings-server-config-template-confirm')),
        findsOneWidget,
      );
      expect(find.text('Apply this graph template?'), findsOneWidget);
      expect(remote.appliedIds, isEmpty);

      await tester.tap(
        find.byKey(
          const Key('settings-server-config-template-confirm-apply'),
        ),
      );
      await tester.pumpAndSettle();

      expect(remote.appliedIds, <String>['fast_voice']);
      final post = remote.http.requests.singleWhere(
        (request) => request.method == 'POST',
      );
      expect(post.url.path, '/api/v1/graph/templates/fast_voice/apply');
      expect(find.text('Graph template applied.'), findsOneWidget);
    },
  );

  testWidgets(
    'the conflict dialog explains both revisions and returns the choice',
    (tester) async {
      ServerConfigConflictChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              key: const Key('open-conflict'),
              onPressed: () => showServerConfigConflictDialog(
                context,
                _conflict(),
              ).then((value) => choice = value),
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-conflict')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('server-config-conflict')), findsOneWidget);
      expect(find.text('Settings changed in both places'), findsOneWidget);
      expect(find.text('Use this device\'s settings'), findsOneWidget);
      expect(find.text('Use the server\'s settings'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('server-config-conflict')),
          matching: find.byIcon(Icons.help_outline),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help-dialog')), findsOneWidget);
      final helpBody = tester.widget<Text>(
        find.byKey(const Key('help-dialog-body')),
      );
      expect(helpBody.data, contains('device-rev'));
      expect(helpBody.data, contains('server-rev'));
      expect(helpBody.data, contains('revision'));

      await tester.tap(find.byKey(const Key('help-dialog-close')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('server-config-conflict-use-device')),
      );
      await tester.pumpAndSettle();

      expect(choice, ServerConfigConflictChoice.useDevice);
    },
  );
}
