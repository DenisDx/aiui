/// Widget tests for [ElementGroup]: uniform width equal to the widest child.
library;

import 'package:aiui/presentation/element_group.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget group) => MaterialApp(
  home: Scaffold(
    body: Align(alignment: Alignment.topLeft, child: group),
  ),
);

/// Group of three buttons whose widest natural width is fixed by the third.
Widget _buttons(String signInLabel) => _host(
  ElementGroup(
    key: const Key('group'),
    spacing: 8,
    runSpacing: 8,
    children: <Widget>[
      FilledButton(
        key: const Key('register'),
        onPressed: () {},
        child: const Text('Create key'),
      ),
      FilledButton(
        key: const Key('sign-in'),
        onPressed: () {},
        child: Text(signInLabel),
      ),
      SizedBox(
        width: 360,
        child: TextButton(
          key: const Key('widest'),
          onPressed: () {},
          child: const Text('Show the recovery key'),
        ),
      ),
    ],
  ),
);

void main() {
  group('ElementGroup', () {
    testWidgets('renders every child at the widest child width', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const ElementGroup(
            key: Key('group'),
            spacing: 4,
            children: <Widget>[
              SizedBox(key: Key('narrow'), width: 40, height: 20),
              SizedBox(key: Key('widest'), width: 120, height: 24),
              SizedBox(key: Key('middle'), width: 80, height: 20),
            ],
          ),
        ),
      );

      expect(
        tester.getSize(find.byKey(const Key('narrow'))),
        const Size(120, 20),
      );
      expect(
        tester.getSize(find.byKey(const Key('widest'))),
        const Size(120, 24),
      );
      expect(
        tester.getSize(find.byKey(const Key('middle'))),
        const Size(120, 20),
      );
      // One run of three equal cells plus the two gaps.
      expect(
        tester.getSize(find.byKey(const Key('group'))),
        const Size(368, 24),
      );
    });

    testWidgets('a shorter label on a non-widest child keeps the group width', (
      tester,
    ) async {
      await tester.pumpWidget(_buttons('Sign in to server'));
      final before = tester.getSize(find.byKey(const Key('group')));
      final beforeSignIn = tester.getSize(find.byKey(const Key('sign-in')));
      final beforeWidest = tester.getSize(find.byKey(const Key('widest')));

      await tester.pumpWidget(_buttons('Working…'));
      final after = tester.getSize(find.byKey(const Key('group')));
      final afterSignIn = tester.getSize(find.byKey(const Key('sign-in')));
      final afterWidest = tester.getSize(find.byKey(const Key('widest')));

      expect(after, before);
      expect(afterSignIn, beforeSignIn);
      expect(afterWidest, beforeWidest);
      // The widest child sets the cell width for the whole group.
      expect(afterSignIn.width, afterWidest.width);
      expect(afterSignIn.width, 360);
    });
  });
}
