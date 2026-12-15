// "Server" menu screen, authorize dialog normalization/404 mapping, and the
// connected-device list with removal.

import 'dart:convert';

import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/presentation/l10n/l10n.dart';
import 'package:aiui/presentation/server/server_functions_screen.dart';
import 'package:aiui/presentation/server/xiaozhi_authorize_dialog.dart';
import 'package:aiui/presentation/server/xiaozhi_devices_screen.dart';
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
}
