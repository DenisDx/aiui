// Widget tests for the recovery-key QR display (proposal T19).

import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/account/recovery_key_display_dialog.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../auth/auth_fakes.dart';
import 'account_test_utils.dart';

void main() {
  testWidgets('shows the QR button and opens the QR dialog', (tester) async {
    final store = RecoveryKeyStore(FakeRecoveryKeyBackend());
    await store.save(referenceWords);

    await pumpAccountWidget(
      tester,
      RecoveryKeyDisplayDialog(store: store, onClose: () {}),
    );

    expect(find.byKey(const Key('recovery-key-display-copy')), findsOneWidget);
    final qrButton = find.byKey(const Key('recovery-key-display-qr'));
    expect(qrButton, findsOneWidget);

    await tester.tap(qrButton);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recovery-key-qr-dialog')), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(
      find.text('Scan this code on another device to enter the recovery key.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('recovery-key-qr-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recovery-key-qr-dialog')), findsNothing);
    expect(find.byKey(const Key('recovery-key-display')), findsOneWidget);
  });
}
