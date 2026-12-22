import 'package:aiui/presentation/settings_sync_prompt.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<Future<ConfigSyncConflictChoice>> pumpDialog(
    WidgetTester tester,
  ) async {
    late Future<ConfigSyncConflictChoice> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const Key('open-conflict-dialog'),
                onPressed: () =>
                    result = showConfigSyncConflictDialog(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-conflict-dialog')));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets(
    'take from server is the primary filled action with equal width',
    (tester) async {
      final result = await pumpDialog(tester);
      final takeFinder = find.byKey(
        const Key('config-sync-conflict-take-server'),
      );
      final replaceFinder = find.byKey(
        const Key('config-sync-conflict-replace-server'),
      );

      expect(tester.widget(takeFinder), isA<FilledButton>());
      expect(
        tester.widget(replaceFinder),
        anyOf(isA<TextButton>(), isA<OutlinedButton>()),
      );

      final takeSize = tester.getSize(takeFinder);
      final replaceSize = tester.getSize(replaceFinder);
      expect(takeSize.width, greaterThan(0));
      expect(takeSize.width, replaceSize.width);

      await tester.tap(takeFinder);
      await tester.pumpAndSettle();
      expect(await result, ConfigSyncConflictChoice.takeServer);
    },
  );
}
