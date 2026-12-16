// The no-voice panel workspace: non-voice panels, reactive prompts, actions.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/panel_workspace.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'server/fake_server_http.dart';

final Uri _origin = Uri.parse('https://server.test');

void main() {
  testWidgets('the app bar reads application.name from the config', (
    tester,
  ) async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(runtime.dispose);
    });
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: session,
          appConfig: runtime.appConfig,
          serverConfigured: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text(runtime.appConfig.applicationName), findsOneWidget);
  });

  testWidgets('the workspace renders only the non-voice panels', (
    tester,
  ) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: session,
          serverConfigured: false,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('panel-server')), findsOneWidget);
    expect(find.byKey(const Key('panel-server_config')), findsOneWidget);
    expect(find.byKey(const Key('panel-recovery_key')), findsNothing);
    // No voice panels and no conversation.
    expect(find.byKey(const Key('panel-chat')), findsNothing);
    expect(find.byKey(const Key('panel-record')), findsNothing);
  });

  testWidgets('the setup prompt follows the server endpoint', (tester) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: session,
          serverConfigured: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('panel-server_config')), findsOneWidget);

    // A configured endpoint removes the setup prompt.
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: session,
          serverConfigured: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('panel-server_config')), findsNothing);
    expect(find.byKey(const Key('panel-server')), findsOneWidget);
  });

  testWidgets('the setup prompt button invokes the shell callback', (
    tester,
  ) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    var setupCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: session,
          serverConfigured: false,
          onSetupServer: () => setupCalls++,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('server-config-setup')));
    expect(setupCalls, 1);
  });

  testWidgets('the server prompt buttons invoke the shell callbacks', (
    tester,
  ) async {
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: null,
      httpClient: FakeHttpClient((_) => jsonResponse(sampleAccount)),
    );
    addTearDown(controller.dispose);
    final withoutKey = sessionWithoutKey();
    addTearDown(withoutKey.dispose);
    final registered = sessionWithReferenceKey();
    addTearDown(registered.dispose);
    var generateCalls = 0;
    var registerCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: withoutKey,
          serverStats: controller,
          serverConfigured: true,
          onGenerateKey: () => generateCalls++,
          onRegister: () => registerCalls++,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('server-create-key')));
    expect(generateCalls, 1);

    // A configured key switches the same panel to the registration action.
    await tester.pumpWidget(
      MaterialApp(
        home: PanelWorkspacePage(
          workingMode: AiuiWorkingMode.offline,
          accountSession: registered,
          serverStats: controller,
          serverConfigured: true,
          onGenerateKey: () => generateCalls++,
          onRegister: () => registerCalls++,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('server-register')), findsOneWidget);
    await tester.tap(find.byKey(const Key('server-register')));
    expect(registerCalls, 1);
  });
}
