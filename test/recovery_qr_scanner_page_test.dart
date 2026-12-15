// Widget tests for the recovery-key QR scanner page file-image path.

import 'dart:async';
import 'dart:typed_data';

import 'package:aiui/l10n/aiui_localizations_delegates.dart';
import 'package:aiui/l10n/generated/app_localizations.dart';
import 'package:aiui/presentation/account/recovery_qr_scanner_page.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';

/// Opens the scanner page through the navigator and captures its pop result.
Future<Completer<List<String>?>> _openScanner(
  WidgetTester tester, {
  required RecoveryQrPickImage pickImage,
  required RecoveryQrDecodeImage decodeImage,
}) async {
  final result = Completer<List<String>?>();
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: aiuiLocalizationsDelegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const Key('open-scanner'),
            onPressed: () async {
              final words = await Navigator.of(context).push<List<String>>(
                MaterialPageRoute<List<String>>(
                  builder: (_) => RecoveryQrScannerPage(
                    pickImage: pickImage,
                    decodeImage: decodeImage,
                  ),
                ),
              );
              if (!result.isCompleted) result.complete(words);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open-scanner')));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('a picked QR image closes the page with the words', (
    tester,
  ) async {
    final result = await _openScanner(
      tester,
      pickImage: () async => Uint8List.fromList(const <int>[1, 2, 3]),
      decodeImage: (_) => referencePhrase,
    );
    expect(find.byKey(const Key('recovery-qr-scanner')), findsOneWidget);
    expect(
      find.byKey(const Key('recovery-qr-scanner-pick-file')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('recovery-qr-scanner-pick-file')));
    await tester.pumpAndSettle();

    expect(await result.future, referenceWords);
    expect(find.byKey(const Key('recovery-qr-scanner')), findsNothing);
  });

  testWidgets('an undecodable picked image keeps the page open', (
    tester,
  ) async {
    final result = await _openScanner(
      tester,
      pickImage: () async => Uint8List.fromList(const <int>[1, 2, 3]),
      decodeImage: (_) => null,
    );

    await tester.tap(find.byKey(const Key('recovery-qr-scanner-pick-file')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recovery-qr-scanner')), findsOneWidget);
    expect(
      find.text('This QR code is not a valid recovery key.'),
      findsOneWidget,
    );
    expect(result.isCompleted, isFalse);
    // Let the repeat-guard timer expire so no pending timer outlives the test.
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a picked image with a non-key QR reports it invalid', (
    tester,
  ) async {
    final result = await _openScanner(
      tester,
      pickImage: () async => Uint8List.fromList(const <int>[1, 2, 3]),
      decodeImage: (_) => 'https://example.test/not-a-key',
    );

    await tester.tap(find.byKey(const Key('recovery-qr-scanner-pick-file')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recovery-qr-scanner')), findsOneWidget);
    expect(
      find.text('This QR code is not a valid recovery key.'),
      findsOneWidget,
    );
    expect(result.isCompleted, isFalse);
    await tester.pump(const Duration(seconds: 3));
  });
}
