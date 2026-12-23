// "Server" menu screen, authorize dialog normalization/404 mapping, and the
// connected-device list with removal.

import 'dart:convert';

import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/server/server_functions_screen.dart';
import 'package:aiui/presentation/server/voice_recognition_prompt.dart';
import 'package:aiui/presentation/server/xiaozhi_authorize_dialog.dart';
import 'package:aiui/presentation/server/xiaozhi_devices_screen.dart';
import 'package:aiui/server/server_config_sync.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

final Uri _origin = Uri.parse('https://server.test');
const String _token = 'server-secret-token';

const Map<String, Object?> _bindSample = <String, Object?>{
  'ok': true,
  'device_id': 'dev-1',
  'mac': '02:00:00:00:00:01',
};

const Map<String, Object?> _devicesSample = <String, Object?>{
  'ok': true,
  'devices': <Object?>[
    <String, Object?>{
      'mac': '02:00:00:00:00:01',
      'client_id': 'client-1',
      'last_seen_at': '2026-12-11T10:00:00Z',
      'tokens_used': 42,
    },
    <String, Object?>{'mac': '02:00:00:00:00:02', 'last_seen_at': null},
  ],
};

/// In-memory `server_config` store for the enable-recognition prompt tests.
final class _MemoryServerConfigStore implements ServerConfigStore {
  _MemoryServerConfigStore(this.state);

  ServerConfigLocalState state;

  @override
  ServerConfigLocalState read() => state;

  @override
  Future<bool> write(ServerConfigLocalState value) async {
    state = value;
    return true;
  }
}

ServerConfigSync _sync(
  _MemoryServerConfigStore store,
  FakeHttpClient http,
) => ServerConfigSync(
  store: store,
  resolveOrigin: () => _origin,
  resolveApiToken: () => _token,
  httpClient: http,
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: aiuiLocalizationsDelegates,
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

ServerFunctionsScreen _functions(
  FakeHttpClient http, {
  String? token = _token,
}) => ServerFunctionsScreen(
  origin: _origin,
  tokenProvider: () => token,
  httpClient: http,
);

void main() {
  testWidgets('the server screen shows the two Xiaozhi entries', (
    tester,
  ) async {
    final http = FakeHttpClient((_) => jsonResponse(_devicesSample));

    await _pump(tester, _functions(http));

    expect(find.text('Connected Xiaozhi devices'), findsOneWidget);
    expect(find.text('Authorize Xiaozhi device…'), findsOneWidget);
    expect(http.requests, isEmpty);
  });

  testWidgets('authorize by MAC normalizes the MAC and maps 404 to no request', (
    tester,
  ) async {
    final http = FakeHttpClient(
      (_) => errorResponse(
        'DEVICE_NOT_FOUND',
        'The device has not contacted the server.',
        status: 404,
      ),
    );
    await _pump(tester, _functions(http));

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('xiaozhi-mac')),
      '  02:00:00:00:00:0A  ',
    );
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-mac')));
    await tester.pumpAndSettle();

    expect(find.text('No request from this device'), findsOneWidget);
    final request = http.requests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/api/v1/xiaozhi/bind');
    expect(
      jsonDecode(request.body!) as Map<String, Object?>,
      <String, Object?>{'mac': '02:00:00:00:00:0a'},
    );
  });

  testWidgets('authorize by code sends only the code field', (tester) async {
    final http = FakeHttpClient((_) => jsonResponse(_bindSample));
    await _pump(tester, _functions(http));

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('xiaozhi-code')),
      ' 123456 ',
    );
    // The MAC field is ignored even when filled.
    await tester.enterText(
      find.byKey(const Key('xiaozhi-mac')),
      '02:00:00:00:00:01',
    );
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-code')));
    await tester.pumpAndSettle();

    expect(find.text('Device authorized.'), findsOneWidget);
    expect(
      jsonDecode(http.requests.single.body!) as Map<String, Object?>,
      <String, Object?>{'code': '123456'},
    );
  });

  testWidgets('authorize by MAC sends only the MAC field', (tester) async {
    final http = FakeHttpClient((_) => jsonResponse(_bindSample));
    await _pump(tester, _functions(http));

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('xiaozhi-mac')),
      '02:00:00:00:00:0A',
    );
    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '123456');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-mac')));
    await tester.pumpAndSettle();

    expect(find.text('Device authorized.'), findsOneWidget);
    expect(
      jsonDecode(http.requests.single.body!) as Map<String, Object?>,
      <String, Object?>{'mac': '02:00:00:00:00:0a'},
    );
  });

  testWidgets('an invalid code is rejected locally without a request', (
    tester,
  ) async {
    final http = FakeHttpClient((_) => jsonResponse(_bindSample));
    await _pump(tester, _functions(http));

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '12345');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-code')));
    await tester.pumpAndSettle();

    expect(find.text('Enter a six-digit code.'), findsOneWidget);
    expect(http.requests, isEmpty);
  });

  testWidgets('422 VALIDATION_ERROR shows the invalid-input message', (
    tester,
  ) async {
    final http = FakeHttpClient(
      (_) => errorResponse(
        'VALIDATION_ERROR',
        'Neither credential is valid.',
        status: 422,
      ),
    );
    await _pump(tester, _functions(http));

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '123456');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-code')));
    await tester.pumpAndSettle();

    expect(find.text('Invalid code or MAC'), findsOneWidget);
  });

  testWidgets('devices list shows tokens used and removes a row', (
    tester,
  ) async {
    var devicesRequests = 0;
    final http = FakeHttpClient((request) {
      if (request.method == 'DELETE') {
        return jsonResponse(<String, Object?>{'ok': true});
      }
      devicesRequests++;
      return jsonResponse(_devicesSample);
    });

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    expect(find.text('02:00:00:00:00:01'), findsOneWidget);
    expect(find.text('02:00:00:00:00:02'), findsOneWidget);
    expect(find.text('Last seen: never'), findsOneWidget);
    expect(find.text('tokens used: 42'), findsOneWidget);
    expect(find.text('tokens used: 0'), findsOneWidget);
    expect(devicesRequests, 1);

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-remove-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('xiaozhi-remove-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('xiaozhi-remove-confirm')));
    await tester.pumpAndSettle();

    final delete = http.requests.singleWhere(
      (request) => request.method == 'DELETE',
    );
    expect(delete.method, 'DELETE');
    expect(delete.url.pathSegments.last, '02:00:00:00:00:01');
    expect(devicesRequests, 2);
  });

  testWidgets('shared devices are badged and offer detach instead of share', (
    tester,
  ) async {
    var devicesRequests = 0;
    final http = FakeHttpClient((request) {
      if (request.method == 'DELETE') {
        return jsonResponse(<String, Object?>{'ok': true});
      }
      devicesRequests++;
      return jsonResponse(<String, Object?>{
        'ok': true,
        'devices': <Object?>[
          <String, Object?>{
            'mac': '02:00:00:00:00:01',
            'shared': false,
            'multi_account': false,
          },
          <String, Object?>{
            'mac': '02:00:00:00:00:02',
            'shared': true,
            'multi_account': false,
          },
        ],
      });
    });

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    expect(
      find.byKey(const Key('xiaozhi-device-shared-02:00:00:00:00:01')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('xiaozhi-device-shared-02:00:00:00:00:02')),
      findsOneWidget,
    );
    expect(find.text('Shared with you'), findsOneWidget);
    expect(
      find.byKey(const Key('xiaozhi-device-shared-hint-02:00:00:00:00:02')),
      findsOneWidget,
    );
    expect(
      find.text('Not your device — shared by another account.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('xiaozhi-device-shared-hint-02:00:00:00:00:01')),
      findsNothing,
    );

    // Own device keeps the share, remove, and multi-account controls.
    expect(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('xiaozhi-device-remove-02:00:00:00:00:01')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('xiaozhi-device-multi-account-02:00:00:00:00:01')),
      findsOneWidget,
    );

    // Shared device hides share and multi-account and shows only detach.
    expect(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:02')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('xiaozhi-device-remove-02:00:00:00:00:02')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('xiaozhi-device-multi-account-02:00:00:00:00:02')),
      findsNothing,
    );
    final detach = find.byKey(
      const Key('xiaozhi-device-detach-02:00:00:00:00:02'),
    );
    expect(detach, findsOneWidget);

    await tester.tap(detach);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('xiaozhi-detach-dialog')), findsOneWidget);
    expect(find.text('Detach shared device?'), findsOneWidget);
    expect(
      find.text('This removes the device from your account.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('xiaozhi-detach-confirm')));
    await tester.pumpAndSettle();

    final delete = http.requests.singleWhere(
      (request) => request.method == 'DELETE',
    );
    expect(delete.url.pathSegments, <String>[
      'api',
      'v1',
      'xiaozhi',
      'devices',
      '02:00:00:00:00:02',
    ]);
    expect(devicesRequests, 2);
  });

  testWidgets('sharing a device shows the returned six-digit code', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/xiaozhi/share') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'share_code': '654321',
        });
      }
      return jsonResponse(_devicesSample);
    });

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('xiaozhi-share-dialog')), findsOneWidget);
    expect(find.text('654321'), findsOneWidget);
    final share = http.requests.singleWhere(
      (request) => request.url.path == '/api/v1/xiaozhi/share',
    );
    expect(
      jsonDecode(share.body!) as Map<String, Object?>,
      <String, Object?>{'mac': '02:00:00:00:00:01'},
    );
  });

  testWidgets('the multi-account checkbox seeds from the published flag', (
    tester,
  ) async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{
        'ok': true,
        'devices': <Object?>[
          <String, Object?>{
            'mac': '02:00:00:00:00:01',
            'multi_account': true,
          },
          <String, Object?>{
            'mac': '02:00:00:00:00:02',
            'multi_account': false,
          },
        ],
      }),
    );

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    final enabled = find.byKey(
      const Key('xiaozhi-device-multi-account-02:00:00:00:00:01'),
    );
    final disabled = find.byKey(
      const Key('xiaozhi-device-multi-account-02:00:00:00:00:02'),
    );
    expect(tester.widget<Checkbox>(enabled).value, isTrue);
    expect(tester.widget<Checkbox>(disabled).value, isFalse);
  });

  testWidgets('the multi-account checkbox sends the toggle and updates state', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      if (request.method == 'PUT') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'mac': '02:00:00:00:00:01',
          'multi_account': true,
        });
      }
      return jsonResponse(_devicesSample);
    });

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    final checkbox = find.byKey(
      const Key('xiaozhi-device-multi-account-02:00:00:00:00:01'),
    );
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);

    await tester.tap(checkbox);
    await tester.pumpAndSettle();

    expect(tester.widget<Checkbox>(checkbox).value, isTrue);
    final put = http.requests.singleWhere(
      (request) => request.method == 'PUT',
    );
    expect(put.url.pathSegments, <String>[
      'api',
      'v1',
      'xiaozhi',
      'devices',
      '02:00:00:00:00:01',
      'multi-account',
    ]);
    expect(
      jsonDecode(put.body!) as Map<String, Object?>,
      <String, Object?>{'enabled': true},
    );
  });

  testWidgets('authorize by share code sends share_code', (tester) async {
    final http = FakeHttpClient(
      (request) => jsonResponse(<String, Object?>{
        ..._bindSample,
        'shared': true,
      }),
    );
    await _pump(tester, _functions(http));

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('xiaozhi-code')), ' 654321 ');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-share')));
    await tester.pumpAndSettle();

    expect(find.text('Device authorized.'), findsOneWidget);
    expect(
      jsonDecode(http.requests.single.body!) as Map<String, Object?>,
      <String, Object?>{'share_code': '654321'},
    );
  });

  testWidgets('the share prompt appears when recognition is off and its link '
      'writes the toggle', (tester) async {
    resetRecognitionPromptSessionForTesting();
    final store = _MemoryServerConfigStore(
      const ServerConfigLocalState(
        content: <String, Object?>{
          'voice_recognition': <String, Object?>{
            'enabled': false,
            'drop_unrecognized': true,
          },
          'keep': 'value',
        },
        revision: 'rev-1',
        savedAt: 1,
      ),
    );
    Map<String, Object?>? putConfig;
    final http = FakeHttpClient((request) {
      if (request.method == 'PUT' &&
          request.url.path == '/api/v1/config') {
        final body = jsonDecode(request.body!) as Map<String, Object?>;
        putConfig = (body['config'] as Map).cast<String, Object?>();
        return jsonResponse(<String, Object?>{
          'ok': true,
          'revision': 'rev-2',
          'updated_at': 2,
        });
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/xiaozhi/share') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'share_code': '654321',
        });
      }
      return jsonResponse(_devicesSample);
    });
    final sync = _sync(store, http);

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
        serverConfigSync: sync,
        serverConfigContent: () => store.read().content,
      ),
    );

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsOneWidget);
    expect(find.byKey(const Key('enable-recognition-ok')), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    // The share request waits for the prompt.
    expect(
      http.requests.where((r) => r.url.path == '/api/v1/xiaozhi/share'),
      isEmpty,
    );

    await tester.tap(find.byKey(const Key('enable-recognition-enable')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    expect(find.byKey(const Key('xiaozhi-share-dialog')), findsOneWidget);
    expect(putConfig?['voice_recognition'], <String, Object?>{
      'enabled': true,
      'drop_unrecognized': true,
    });
    expect(putConfig?['keep'], 'value');
    expect(
      (store.state.content['voice_recognition'] as Map)['enabled'],
      isTrue,
    );
    expect(store.state.revision, 'rev-2');
    expect(store.state.dirty, isFalse);
    sync.dispose();
  });

  testWidgets('dismissing the share prompt does not write and still shares', (
    tester,
  ) async {
    resetRecognitionPromptSessionForTesting();
    final store = _MemoryServerConfigStore(
      const ServerConfigLocalState(
        content: <String, Object?>{
          'voice_recognition': <String, Object?>{'enabled': false},
        },
        revision: 'rev-1',
        savedAt: 1,
      ),
    );
    final http = FakeHttpClient((request) {
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/xiaozhi/share') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'share_code': '654321',
        });
      }
      return jsonResponse(_devicesSample);
    });
    final sync = _sync(store, http);

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
        serverConfigSync: sync,
        serverConfigContent: () => store.read().content,
      ),
    );

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('enable-recognition-ok')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    expect(find.byKey(const Key('xiaozhi-share-dialog')), findsOneWidget);
    expect(http.requests.where((r) => r.url.path == '/api/v1/config'), isEmpty);
    expect(store.read().content['voice_recognition'], <String, Object?>{
      'enabled': false,
    });
    sync.dispose();
  });

  testWidgets('no prompt is shown when recognition is already enabled', (
    tester,
  ) async {
    resetRecognitionPromptSessionForTesting();
    final store = _MemoryServerConfigStore(
      const ServerConfigLocalState(
        content: <String, Object?>{
          'voice_recognition': <String, Object?>{'enabled': true},
        },
      ),
    );
    final http = FakeHttpClient((request) {
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/xiaozhi/share') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'share_code': '654321',
        });
      }
      return jsonResponse(_devicesSample);
    });
    final sync = _sync(store, http);

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
        serverConfigSync: sync,
        serverConfigContent: () => store.read().content,
      ),
    );

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    expect(find.byKey(const Key('xiaozhi-share-dialog')), findsOneWidget);
    sync.dispose();
  });

  testWidgets('adding a shared device prompts and OK dismisses', (tester) async {
    resetRecognitionPromptSessionForTesting();
    final store = _MemoryServerConfigStore(
      const ServerConfigLocalState(
        content: <String, Object?>{
          'voice_recognition': <String, Object?>{'enabled': false},
        },
        revision: 'rev-1',
        savedAt: 1,
      ),
    );
    final http = FakeHttpClient((request) {
      if (request.method == 'PUT' &&
          request.url.path == '/api/v1/config') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'revision': 'rev-2',
          'updated_at': 2,
        });
      }
      return jsonResponse(<String, Object?>{..._bindSample, 'shared': true});
    });
    final sync = _sync(store, http);

    await _pump(
      tester,
      ServerFunctionsScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        serverConfigSync: sync,
        serverConfigContent: () => store.read().content,
      ),
    );

    await tester.tap(find.byKey(const Key('server-menu-authorize')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '654321');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsOneWidget);
    expect(
      find.text(
        'To be recognized on this device, enable voice detection and add '
        'voices, and/or add wake words for detection.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('enable-recognition-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    expect(find.text('Device authorized.'), findsOneWidget);
    expect(http.requests.where((r) => r.url.path == '/api/v1/config'), isEmpty);
    sync.dispose();
  });

  testWidgets('the share prompt shows only once per session', (tester) async {
    resetRecognitionPromptSessionForTesting();
    final store = _MemoryServerConfigStore(
      const ServerConfigLocalState(
        content: <String, Object?>{
          'voice_recognition': <String, Object?>{'enabled': false},
        },
      ),
    );
    final http = FakeHttpClient((request) {
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/xiaozhi/share') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'share_code': '654321',
        });
      }
      return jsonResponse(_devicesSample);
    });
    final sync = _sync(store, http);

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
        serverConfigSync: sync,
        serverConfigContent: () => store.read().content,
      ),
    );

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('enable-recognition-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('enable-recognition-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    await tester.tap(find.byKey(const Key('xiaozhi-share-close')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-share-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    expect(find.byKey(const Key('xiaozhi-share-dialog')), findsOneWidget);
    sync.dispose();
  });

  testWidgets('the recipient prompt is skipped for voice or wake-word modes', (
    tester,
  ) async {
    for (final content in <Map<String, Object?>>[
      <String, Object?>{
        'voice_recognition': <String, Object?>{'mode': 'voice'},
      },
      <String, Object?>{
        'voice_recognition': <String, Object?>{
          'mode': 'wake_word',
          'wake_words': <String, Object?>{'acc-1': 'hey'},
        },
      },
    ]) {
      resetRecognitionPromptSessionForTesting();
      final http = FakeHttpClient(
        (_) => jsonResponse(<String, Object?>{..._bindSample, 'shared': true}),
      );
      await _pump(
        tester,
        XiaozhiAuthorizeDialog(
          key: ValueKey(content.toString()),
          origin: _origin,
          tokenProvider: () => _token,
          httpClient: http,
          serverConfigContent: () => content,
        ),
      );

      await tester.enterText(find.byKey(const Key('xiaozhi-code')), '654321');
      await tester.tap(find.byKey(const Key('xiaozhi-authorize-share')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('enable-recognition-dialog')),
        findsNothing,
      );
      expect(find.text('Device authorized.'), findsOneWidget);
    }
  });

  testWidgets('the recipient prompt shows for wake_word without wake words', (
    tester,
  ) async {
    resetRecognitionPromptSessionForTesting();
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{..._bindSample, 'shared': true}),
    );
    await _pump(
      tester,
      XiaozhiAuthorizeDialog(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        serverConfigContent: () => const <String, Object?>{
          'voice_recognition': <String, Object?>{
            'mode': 'wake_word',
            'wake_words': <String, Object?>{},
          },
        },
      ),
    );

    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '654321');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsOneWidget);
  });

  testWidgets('recipient links close the prompt and invoke their callbacks', (
    tester,
  ) async {
    resetRecognitionPromptSessionForTesting();
    var openedSpeakers = 0;
    var openedSettings = 0;
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{..._bindSample, 'shared': true}),
    );
    await _pump(
      tester,
      XiaozhiAuthorizeDialog(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        serverConfigContent: () => const <String, Object?>{
          'voice_recognition': <String, Object?>{'enabled': false},
        },
        onOpenSpeakers: () => openedSpeakers++,
        onOpenRecognitionSettings: () => openedSettings++,
      ),
    );

    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '654321');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-share')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('enable-recognition-add-voices')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-recognition-dialog')), findsNothing);
    expect(openedSpeakers, 1);
    expect(openedSettings, 0);
  });

  testWidgets('recipient links are disabled without callbacks', (
    tester,
  ) async {
    resetRecognitionPromptSessionForTesting();
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{..._bindSample, 'shared': true}),
    );
    await _pump(
      tester,
      XiaozhiAuthorizeDialog(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        serverConfigContent: () => const <String, Object?>{
          'voice_recognition': <String, Object?>{'enabled': false},
        },
      ),
    );

    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '654321');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-share')));
    await tester.pumpAndSettle();

    final voices = tester.widget<TextButton>(
      find.byKey(const Key('enable-recognition-add-voices')),
    );
    final wakeWords = tester.widget<TextButton>(
      find.byKey(const Key('enable-recognition-add-wake-words')),
    );
    expect(voices.onPressed, isNull);
    expect(wakeWords.onPressed, isNull);
  });

  testWidgets('without origin or token the list shows a notice', (
    tester,
  ) async {
    final http = FakeHttpClient((_) => jsonResponse(_devicesSample));

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: null,
        tokenProvider: () => null,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    expect(find.byKey(const Key('xiaozhi-devices-no-server')), findsOneWidget);
    expect(find.text('Server is not connected'), findsOneWidget);
    expect(http.requests, isEmpty);
  });

  testWidgets('an unauthorized bind refreshes the token and retries once', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      if (request.headers['Authorization'] == 'Bearer fresh-token') {
        return jsonResponse(_bindSample);
      }
      return errorResponse('UNAUTHORIZED', 'expired token', status: 401);
    });
    await _pump(
      tester,
      XiaozhiAuthorizeDialog(
        origin: _origin,
        tokenProvider: () => 'stale-token',
        httpClient: http,
        tokenRefresher: () async => 'fresh-token',
      ),
    );

    await tester.enterText(find.byKey(const Key('xiaozhi-code')), '123456');
    await tester.tap(find.byKey(const Key('xiaozhi-authorize-code')));
    await tester.pumpAndSettle();

    expect(find.text('Device authorized.'), findsOneWidget);
    expect(http.requests, hasLength(2));
    expect(http.requests.first.headers['Authorization'], 'Bearer stale-token');
    expect(http.requests.last.headers['Authorization'], 'Bearer fresh-token');
  });

  testWidgets('an unauthorized device list refreshes the token and retries', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      if (request.headers['Authorization'] == 'Bearer fresh-token') {
        return jsonResponse(_devicesSample);
      }
      return errorResponse('UNAUTHORIZED', 'expired token', status: 401);
    });
    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => 'stale-token',
        httpClient: http,
        tokenRefresher: () async => 'fresh-token',
      ),
    );

    expect(find.text('02:00:00:00:00:01'), findsOneWidget);
    expect(http.requests, hasLength(2));
    expect(http.requests.first.headers['Authorization'], 'Bearer stale-token');
    expect(http.requests.last.headers['Authorization'], 'Bearer fresh-token');
  });

  testWidgets('copying a device MAC copies it and confirms with a snackbar', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final http = FakeHttpClient((_) => jsonResponse(_devicesSample));

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    await tester.tap(
      find.byKey(const Key('xiaozhi-device-copy-02:00:00:00:00:01')),
    );
    await tester.pumpAndSettle();

    final call = calls.singleWhere((call) => call.method == 'Clipboard.setData');
    expect(
      (call.arguments as Map<Object?, Object?>)['text'],
      '02:00:00:00:00:01',
    );
    expect(find.text('Copied to the clipboard.'), findsOneWidget);
  });

  testWidgets('the devices screen opens the connection log dialog', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      if (request.url.path == '/api/v1/xiaozhi/connect-log') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'entries': <Object?>[
            <String, Object?>{
              'device_id': '02:00:00:00:00:09',
              'checked_account_ids': <Object?>['acctA', 'acctB'],
              'stt_transcript': 'turn on the light',
              'voices': <Object?>['voice-1'],
              'routed_account_id': null,
              'attempted_at': '2026-12-11T10:00:00Z',
            },
          ],
        });
      }
      return jsonResponse(_devicesSample);
    });

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    final button = find.byKey(const Key('xiaozhi-devices-connect-log'));
    expect(button, findsOneWidget);
    expect(find.text('View connection log'), findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('xiaozhi-connect-log-dialog')), findsOneWidget);
    expect(find.text('Connection log'), findsOneWidget);
    expect(find.text('02:00:00:00:00:09'), findsOneWidget);
    expect(find.text('Dropped'), findsOneWidget);
    expect(find.text('Voice recognized: voice-1'), findsOneWidget);
    expect(find.text('Transcript: turn on the light'), findsOneWidget);
    expect(find.text('Checked accounts: acctA, acctB'), findsOneWidget);
    final request = http.requests.singleWhere(
      (request) => request.url.path == '/api/v1/xiaozhi/connect-log',
    );
    expect(request.method, 'GET');
    expect(request.headers['Authorization'], 'Bearer $_token');
  });

  testWidgets('an empty connection log shows the empty message', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      if (request.url.path == '/api/v1/xiaozhi/connect-log') {
        return jsonResponse(<String, Object?>{
          'ok': true,
          'entries': <Object?>[],
        });
      }
      return jsonResponse(_devicesSample);
    });

    await _pump(
      tester,
      XiaozhiDevicesScreen(
        origin: _origin,
        tokenProvider: () => _token,
        httpClient: http,
        tokenRefresher: null,
      ),
    );

    await tester.tap(find.byKey(const Key('xiaozhi-devices-connect-log')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('xiaozhi-connect-log-empty')), findsOneWidget);
    expect(find.text('No connection attempts yet.'), findsOneWidget);
  });

  testWidgets(
    'an empty-voice connection log entry renders its reason instead of a voice label',
    (tester) async {
      final http = FakeHttpClient((request) {
        if (request.url.path == '/api/v1/xiaozhi/connect-log') {
          return jsonResponse(<String, Object?>{
            'ok': true,
            'entries': <Object?>[
              <String, Object?>{
                'device_id': '02:00:00:00:00:01',
                'voices': <Object?>[],
                'routed_account_id': null,
                'reason': 'stt_not_configured',
              },
              <String, Object?>{
                'device_id': '02:00:00:00:00:02',
                'voices': <Object?>[],
                'routed_account_id': null,
                'reason': 'voice_unrecognized',
              },
              <String, Object?>{
                'device_id': '02:00:00:00:00:03',
                'voices': <Object?>[],
                'routed_account_id': null,
                'reason': null,
              },
              <String, Object?>{
                'device_id': '02:00:00:00:00:04',
                'voices': <Object?>['voice-1'],
                'routed_account_id': null,
                'reason': null,
              },
            ],
          });
        }
        return jsonResponse(_devicesSample);
      });

      await _pump(
        tester,
        XiaozhiDevicesScreen(
          origin: _origin,
          tokenProvider: () => _token,
          httpClient: http,
          tokenRefresher: null,
        ),
      );

      await tester.tap(find.byKey(const Key('xiaozhi-devices-connect-log')));
      await tester.pumpAndSettle();

      Text lineOf(String deviceId) => tester.widget<Text>(
        find.byKey(Key('xiaozhi-connect-log-voices-$deviceId')),
      );
      expect(lineOf('02:00:00:00:00:01').data, 'Recognition disabled');
      expect(lineOf('02:00:00:00:00:02').data, 'No voice recognized');
      expect(lineOf('02:00:00:00:00:03').data, 'Wake word recognized');
      expect(lineOf('02:00:00:00:00:04').data, 'Voice recognized: voice-1');
      expect(find.text('Recognition disabled'), findsOneWidget);
      expect(find.text('No voice recognized'), findsOneWidget);
      expect(find.text('Wake word recognized'), findsOneWidget);
      expect(find.text('Voice recognized: voice-1'), findsOneWidget);
    },
  );
}
