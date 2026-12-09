// The no-voice panel workspace: non-voice panels, reactive prompts, actions.

import 'package:aiui/presentation/panel_workspace.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';

void main() {
  testWidgets('the workspace renders only the non-voice panels', (
    tester,
  ) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          accountSession: session,
          serverConfigured: false,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('panel-server')), findsOneWidget);
    expect(find.byKey(const Key('panel-server_config')), findsOneWidget);
    expect(find.byKey(const Key('panel-recovery_key')), findsOneWidget);
    // No voice panels and no conversation.
    expect(find.byKey(const Key('panel-chat')), findsNothing);
    expect(find.byKey(const Key('panel-record')), findsNothing);
  });

  testWidgets('the prompt panels follow the account and server state', (
    tester,
  ) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          accountSession: session,
          serverConfigured: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('panel-recovery_key')), findsOneWidget);
    expect(find.byKey(const Key('panel-server_config')), findsOneWidget);

    // A key created while the page is mounted removes the key prompt.
    session.useMnemonic(referencePhrase);
    await tester.pump();
    expect(find.byKey(const Key('panel-recovery_key')), findsNothing);
    expect(find.byKey(const Key('panel-server_config')), findsOneWidget);

    // A configured endpoint removes the setup prompt.
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          accountSession: session,
          serverConfigured: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('panel-server_config')), findsNothing);
    expect(find.byKey(const Key('panel-server')), findsOneWidget);
  });

  testWidgets('the prompt buttons invoke the shell callbacks', (tester) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    var setupCalls = 0;
    var createCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          accountSession: session,
          serverConfigured: false,
          onSetupServer: () => setupCalls++,
          onCreateKey: () => createCalls++,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('server-config-setup')));
    expect(setupCalls, 1);
    await tester.tap(find.byKey(const Key('recovery-key-create')));
    expect(createCalls, 1);
  });
}
