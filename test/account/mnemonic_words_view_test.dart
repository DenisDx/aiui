// Semantics-order tests for the recovery-phrase word grid (T5c F3).

import 'package:aiui/presentation/account/mnemonic_words_view.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account_test_utils.dart';

void main() {
  for (final width in <double>[1280, 400]) {
    testWidgets('reads the twelve words in order at width $width', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: MnemonicWordsView(words: referenceWords),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final labels = tester.semantics
          .simulatedAccessibilityTraversal()
          .map((node) => node.label)
          .where((label) => RegExp(r'^\d+\. ').hasMatch(label))
          .toList();

      expect(labels, <String>[
        for (var i = 0; i < referenceWords.length; i++)
          '${i + 1}. ${referenceWords[i]}',
      ]);
      handle.dispose();
    });
  }
}
