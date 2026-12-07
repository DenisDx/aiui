/// Shared helpers for the account widget tests (proposal T4).
library;

import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/l10n/generated/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';

/// The reference phrase used by every auth test (checksum-valid).
const List<String> referenceWords = <String>[
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'about',
];

/// The reference phrase as the canonical single-space string.
String get referencePhrase => referenceWords.join(' ');

/// A session that talks to [server] and starts with no key by default.
///
/// Set [withReferenceKey] when the test needs an installed recovery key (for
/// example to register it).
AccountSession sessionForServer(
  FakeAuthServer server, {
  bool withReferenceKey = false,
}) => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(server.handle),
  ),
  keys: withReferenceKey ? AuthKeySet.fromMnemonic(referencePhrase) : null,
);

/// A session with the reference key installed and no server transport.
AccountSession sessionWithReferenceKey() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
  keys: AuthKeySet.fromMnemonic(referencePhrase),
);

/// A session without any recovery key (the start-screen state).
AccountSession sessionWithoutKey() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
);

/// A server advertising both signing algorithms.
FakeAuthServer bothAlgorithmServer({Map<String, Object?>? proofOutcome}) =>
    FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384, authAlgMlDsa65],
      proofOutcome:
          proofOutcome ??
          const <String, Object?>{'ok': true, 'code': 'EMAIL_SENT'},
    );

/// Pumps [child] under a localized, themed [MaterialApp] with a [Scaffold].
Future<void> pumpAccountWidget(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: aiuiLocalizationsDelegates,
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}
