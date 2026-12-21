// The advanced/full "Xiaozhi detection" section: mode checkboxes write
// `voice_recognition.mode` and the wake-word field writes this account's
// `voice_recognition.wake_words` entry through ServerConfigSync.save.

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

import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

String _storedDocument(Map<String, Object?> voiceRecognition) =>
    '''
{
  schema_version: 1,
  server_config: {
    revision: 'rev-1',
    saved_at: 1,
    dirty: false,
    voice_recognition: ${jsonEncode(voiceRecognition)},
  },
}
''';

Future<AiuiRuntime> _bootstrap(Map<String, Object?> voiceRecognition) =>
    bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      voiceGraphJson5: 'not a graph',
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(
          initialText: _storedDocument(voiceRecognition),
        ),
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
  tester.view.physicalSize = const Size(1000, 2000);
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
  final panel = find.byKey(const Key('settings-xiaozhi-detection'));
  await tester.ensureVisible(panel);
  await tester.pumpAndSettle();
  await tester.tap(panel);
  await tester.pumpAndSettle();
}

/// A fake account/config endpoint with revision CAS.
final class _Remote {
  _Remote({
    this.config = const <String, Object?>{},
    this.accountId = 'acct-1',
  });

  Map<String, Object?> config;
  String revision = 'rev-1';
  String? accountId;
  final List<Map<String, Object?>> puts = <Map<String, Object?>>[];

  late final FakeHttpClient http = FakeHttpClient(_handle);

  HttpTransportResponse _handle(HttpTransportRequest request) {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/api/v1/account') {
      final id = accountId;
      if (id == null) {
        return errorResponse('UNAUTHORIZED', 'no account', status: 401);
      }
      return jsonResponse(<String, Object?>{
        'ok': true,
        'account_id': id,
        'status': 'active',
        'balance': '1.5',
        'balance_micro': '1500000',
      });
    }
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
      config = (body['config'] as Map).cast<String, Object?>();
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

Map<String, Object?> _branch(_Remote remote, int putIndex) {
  final body = remote.puts[putIndex];
  final config = body['config'] as Map<String, Object?>;
  return (config['voice_recognition'] as Map).cast<String, Object?>();
}

void main() {
  testWidgets('the section is hidden in the basic mode', (tester) async {
    final runtime = await _bootstrap(<String, Object?>{});
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime, mode: SettingsMode.basic);

    expect(find.byKey(const Key('settings-xiaozhi-detection')), findsNothing);
    expect(find.text('Xiaozhi detection'), findsNothing);
  });

  testWidgets('the section is present in the advanced and full modes', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{});
    _disposeAfterTest(tester, runtime);
    for (final mode in const <SettingsMode>[
      SettingsMode.advanced,
      SettingsMode.full,
    ]) {
      await _pumpSettings(tester, runtime, mode: mode);
      expect(
        find.byKey(const Key('settings-xiaozhi-detection')),
        findsOneWidget,
        reason: '$mode',
      );
      expect(find.text('Xiaozhi detection'), findsOneWidget, reason: '$mode');
    }
  });

  testWidgets('the checkboxes write the combined mode value', (tester) async {
    final runtime = await _bootstrap(<String, Object?>{
      'threshold': 0.7,
      'wake_words': <String, Object?>{'other-acct': 'Hey other'},
    });
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{
          'threshold': 0.7,
          'wake_words': <String, Object?>{'other-acct': 'Hey other'},
        },
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final voice = find.byKey(const Key('settings-xiaozhi-by-voice'));
    final wake = find.byKey(const Key('settings-xiaozhi-by-wake-word'));
    final field = find.byKey(const Key('settings-xiaozhi-wake-word'));
    expect(tester.widget<CheckboxListTile>(voice).value, isFalse);
    expect(tester.widget<CheckboxListTile>(wake).value, isFalse);
    expect(tester.widget<TextField>(field).enabled, isFalse);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);

    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));
    var branch = _branch(remote, 0);
    expect(branch['mode'], 'voice');
    expect(branch['threshold'], 0.7);
    expect(branch['wake_words'], <String, Object?>{'other-acct': 'Hey other'});
    expect(tester.widget<CheckboxListTile>(voice).value, isTrue);
    expect(tester.widget<TextField>(field).enabled, isFalse);

    await tester.tap(wake);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(2));
    branch = _branch(remote, 1);
    expect(branch['mode'], 'voice_then_wake_word');
    expect(tester.widget<CheckboxListTile>(wake).value, isTrue);
    expect(tester.widget<TextField>(field).enabled, isTrue);

    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(3));
    branch = _branch(remote, 2);
    expect(branch['mode'], 'wake_word');
    expect(tester.widget<CheckboxListTile>(voice).value, isFalse);

    await tester.tap(wake);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(4));
    branch = _branch(remote, 3);
    expect(branch.containsKey('mode'), isFalse);
    expect(branch['threshold'], 0.7);
    expect(branch['wake_words'], <String, Object?>{'other-acct': 'Hey other'});
    expect(tester.widget<TextField>(field).enabled, isFalse);
  });

  testWidgets('the drop-unrecognized switch writes its own key', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{
      'mode': 'wake_word',
      'wake_words': <String, Object?>{'other-acct': 'Hey other'},
    });
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{
          'mode': 'wake_word',
          'wake_words': <String, Object?>{'other-acct': 'Hey other'},
        },
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final toggle = find.byKey(const Key('settings-xiaozhi-drop-unrecognized'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).onChanged, isNotNull);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));
    var branch = _branch(remote, 0);
    expect(branch['drop_unrecognized'], isTrue);
    expect(branch['mode'], 'wake_word');
    expect(branch['wake_words'], <String, Object?>{'other-acct': 'Hey other'});
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(2));
    branch = _branch(remote, 1);
    expect(branch['drop_unrecognized'], isFalse);
    expect(branch['mode'], 'wake_word');
    expect(branch['wake_words'], <String, Object?>{'other-acct': 'Hey other'});
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets('legacy enabled true reads as voice and can be cleared', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{'enabled': true});
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{'enabled': true},
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final voice = find.byKey(const Key('settings-xiaozhi-by-voice'));
    final wake = find.byKey(const Key('settings-xiaozhi-by-wake-word'));
    expect(tester.widget<CheckboxListTile>(voice).value, isTrue);
    expect(tester.widget<CheckboxListTile>(wake).value, isFalse);

    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));
    final branch = _branch(remote, 0);
    expect(branch.containsKey('mode'), isFalse);
    expect(branch['enabled'], isFalse);
    expect(tester.widget<CheckboxListTile>(voice).value, isFalse);
  });

  testWidgets('the wake word field edits this account key only', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{
      'mode': 'wake_word',
      'wake_words': <String, Object?>{'other-acct': 'Hey other'},
    });
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{
          'mode': 'wake_word',
          'wake_words': <String, Object?>{'other-acct': 'Hey other'},
        },
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final field = find.byKey(const Key('settings-xiaozhi-wake-word'));
    expect(tester.widget<TextField>(field).enabled, isTrue);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);

    await tester.enterText(field, 'Hey Xiaozhi');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));
    var branch = _branch(remote, 0);
    expect(branch['mode'], 'wake_word');
    expect(branch['wake_words'], <String, Object?>{
      'other-acct': 'Hey other',
      'acct-1': 'Hey Xiaozhi',
    });

    await tester.enterText(field, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(2));
    branch = _branch(remote, 1);
    expect(branch['wake_words'], <String, Object?>{'other-acct': 'Hey other'});
    expect(
      (branch['wake_words'] as Map).containsKey('acct-1'),
      isFalse,
    );
  });

  testWidgets('the wake word field saves on focus loss without erasing', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{
      'mode': 'wake_word',
      'wake_words': <String, Object?>{'other-acct': 'Hey other'},
    });
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{
          'mode': 'wake_word',
          'wake_words': <String, Object?>{'other-acct': 'Hey other'},
        },
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final field = find.byKey(const Key('settings-xiaozhi-wake-word'));
    await tester.enterText(field, 'Hey Xiaozhi');
    expect(tester.widget<TextField>(field).controller!.text, 'Hey Xiaozhi');

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(field).controller!.text, 'Hey Xiaozhi');
    expect(remote.puts, hasLength(1));
    final branch = _branch(remote, 0);
    expect(branch['mode'], 'wake_word');
    expect(branch['wake_words'], <String, Object?>{
      'other-acct': 'Hey other',
      'acct-1': 'Hey Xiaozhi',
    });
  });

  testWidgets('Enter followed by focus loss does not submit twice', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{
      'mode': 'wake_word',
    });
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{'mode': 'wake_word'},
      },
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final field = find.byKey(const Key('settings-xiaozhi-wake-word'));
    await tester.enterText(field, 'Hey Xiaozhi');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(remote.puts, hasLength(1));
    expect(tester.widget<TextField>(field).controller!.text, 'Hey Xiaozhi');
  });

  testWidgets('the wake word field is disabled when the account fetch fails', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{
      'mode': 'wake_word',
    });
    _disposeAfterTest(tester, runtime);
    final session = _connectedSession();
    addTearDown(session.dispose);
    final remote = _Remote(
      config: <String, Object?>{
        'voice_recognition': <String, Object?>{'mode': 'wake_word'},
      },
      accountId: null,
    );
    final sync = _syncFor(runtime, remote);
    addTearDown(sync.dispose);

    await _pumpSettings(tester, runtime, session: session, sync: sync);
    await _openPanel(tester);

    final field = find.byKey(const Key('settings-xiaozhi-wake-word'));
    expect(tester.widget<TextField>(field).enabled, isFalse);
    final wake = find.byKey(const Key('settings-xiaozhi-by-wake-word'));
    expect(tester.widget<CheckboxListTile>(wake).onChanged, isNotNull);
  });

  testWidgets('the controls are disabled with a hint without a server', (
    tester,
  ) async {
    final runtime = await _bootstrap(<String, Object?>{});
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);
    await _openPanel(tester);

    expect(
      find.text('Connect to an AIUI server to change these settings.'),
      findsOneWidget,
    );
    for (final key in const <Key>[
      Key('settings-xiaozhi-by-voice'),
      Key('settings-xiaozhi-by-wake-word'),
    ]) {
      expect(tester.widget<CheckboxListTile>(find.byKey(key)).onChanged, isNull);
    }
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('settings-xiaozhi-drop-unrecognized')),
          )
          .onChanged,
      isNull,
    );
    final field = find.byKey(const Key('settings-xiaozhi-wake-word'));
    expect(tester.widget<TextField>(field).enabled, isFalse);
  });
}
