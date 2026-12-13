// Responsive account dialog header: one row when wide, title above actions when
// narrow.

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aiui/presentation/account/dialog_header.dart';

import 'account_test_utils.dart';

Future<void> _pump(
  WidgetTester tester,
  double width, {
  ValueChanged<String>? onSelectLocale,
}) => pumpAccountWidget(
  tester,
  SizedBox(
    width: width,
    child: DialogHeader(
      title: 'Dialog title',
      onSelectLocale: onSelectLocale ?? (_) {},
      helpTitle: 'Help title',
      helpBody: 'Help body',
      languageKey: const Key('header-language'),
      helpKey: const Key('header-help'),
      closeKey: const Key('header-close'),
      onClose: () {},
    ),
  ),
);

void main() {
  testWidgets('a narrow header puts the title above the actions', (
    tester,
  ) async {
    await _pump(tester, 320);

    final titleTop = tester.getTopLeft(find.text('Dialog title')).dy;
    final closeTop = tester.getCenter(find.byKey(const Key('header-close'))).dy;
    expect(closeTop, greaterThan(titleTop));
    // All actions share the second row.
    expect(
      tester.getCenter(find.byKey(const Key('header-language'))).dy,
      closeTop,
    );
    expect(tester.getCenter(find.byKey(const Key('header-help'))).dy, closeTop);
    // The title takes the full width.
    expect(tester.getSize(find.text('Dialog title')).width, closeTo(320, 1));
  });

  testWidgets('a wide header keeps one row', (tester) async {
    await _pump(tester, 600);

    final titleCenter = tester.getCenter(find.text('Dialog title')).dy;
    expect(
      tester.getCenter(find.byKey(const Key('header-close'))).dy,
      titleCenter,
    );
    expect(
      tester.getCenter(find.byKey(const Key('header-language'))).dy,
      titleCenter,
    );
    expect(
      tester.getCenter(find.byKey(const Key('header-help'))).dy,
      titleCenter,
    );
  });

  testWidgets('the help button opens the help dialog', (tester) async {
    await _pump(tester, 600);

    await tester.tap(find.byKey(const Key('header-help')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('help-dialog')), findsOneWidget);
    expect(find.text('Help title'), findsOneWidget);
    expect(find.text('Help body'), findsOneWidget);
  });
}
