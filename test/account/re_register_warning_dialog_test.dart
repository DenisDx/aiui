// Widget tests for the re-registration warning dialog (T29).

import 'package:aiui/presentation/account/re_register_warning_dialog.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account_test_utils.dart';

/// The tappable span of [key]'s rich sentence, or `null` when it has none.
TextSpan? _linkSpan(WidgetTester tester, Key key) {
  final richText = tester.widget<RichText>(
    find.descendant(of: find.byKey(key), matching: find.byType(RichText)),
  );
  TextSpan? findLink(InlineSpan span) {
    if (span is! TextSpan) return null;
    if (span.recognizer != null) return span;
    for (final child in span.children ?? const <InlineSpan>[]) {
      final match = findLink(child);
      if (match != null) return match;
    }
    return null;
  }

  return findLink(richText.text);
}

void main() {
  group('ReRegisterWarningDialog', () {
    testWidgets('shows the warning and offers both actions', (tester) async {
      var continued = 0;
      var newKey = 0;
      var closed = 0;
      await pumpAccountWidget(
        tester,
        ReRegisterWarningDialog(
          onContinue: () => continued++,
          onCreateNewKey: () => newKey++,
          onClose: () => closed++,
        ),
      );

      expect(
        find.byKey(const Key('re-register-warning-dialog')),
        findsOneWidget,
      );
      expect(find.text('Re-register with another e-mail'), findsOneWidget);
      expect(
        find.textContaining('You are already registered', findRichText: true),
        findsOneWidget,
      );

      final link = _linkSpan(tester, const Key('re-register-warning-body'));
      expect(link, isNotNull);
      expect(link!.text, 'create a new recovery key');
      (link.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pumpAndSettle();
      expect(newKey, 1);

      await tester.tap(find.byKey(const Key('re-register-warning-continue')));
      await tester.pumpAndSettle();
      expect(continued, 1);

      await tester.tap(find.byKey(const Key('re-register-warning-cancel')));
      await tester.pumpAndSettle();
      expect(closed, 1);

      await tester.tap(
        find.byKey(const Key('re-register-warning-close-icon')),
      );
      await tester.pumpAndSettle();
      expect(closed, 2);
    });

    testWidgets('is localized', (tester) async {
      await pumpAccountWidget(
        tester,
        ReRegisterWarningDialog(
          onContinue: () {},
          onCreateNewKey: () {},
          onClose: () {},
        ),
        locale: const Locale('ru'),
      );

      expect(find.text('Перерегистрация с другим e-mail'), findsOneWidget);
      expect(find.text('Я понимаю, продолжить'), findsOneWidget);
      final link = _linkSpan(tester, const Key('re-register-warning-body'));
      expect(link?.text, 'создать новый ключ восстановления');
    });
  });
}
