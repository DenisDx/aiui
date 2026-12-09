// The shared non-voice panel set: prompt visibility and panel actions.

import 'package:aiui/presentation/non_voice_panels.dart';
import 'package:aiui/presentation/panel_model.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds the non-voice set with the given state.
List<AiuiPanelDescriptor> _panels({
  bool serverConfigured = true,
  bool hasRecoveryKey = true,
  VoidCallback? onSetupServer,
  VoidCallback? onCreateKey,
}) => buildNonVoicePanels(
  serverStats: null,
  accountSession: null,
  recoveryKeyStore: null,
  serverConfigured: serverConfigured,
  hasRecoveryKey: hasRecoveryKey,
  onSetupServer: onSetupServer ?? () {},
  onCreateKey: onCreateKey ?? () {},
);

List<String> _ids(List<AiuiPanelDescriptor> panels) => <String>[
  for (final panel in panels) panel.id,
];

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 330, height: 146, child: child)),
  ),
);

void main() {
  group('buildNonVoicePanels', () {
    test(
      'a configured server and a stored key leave only the server panel',
      () {
        expect(_ids(_panels()), <String>[AiuiPanelIds.server]);
      },
    );

    test('the setup prompts register while their conditions hold', () {
      expect(
        _ids(_panels(serverConfigured: false, hasRecoveryKey: false)),
        <String>[
          AiuiPanelIds.server,
          AiuiPanelIds.serverConfig,
          AiuiPanelIds.recoveryKey,
        ],
      );
    });

    test('each prompt registers independently', () {
      expect(_ids(_panels(serverConfigured: false)), <String>[
        AiuiPanelIds.server,
        AiuiPanelIds.serverConfig,
      ]);
      expect(_ids(_panels(hasRecoveryKey: false)), <String>[
        AiuiPanelIds.server,
        AiuiPanelIds.recoveryKey,
      ]);
    });
  });

  testWidgets('the non-voice server panel omits the Qwen badge', (
    tester,
  ) async {
    final server = _panels().single;
    await tester.pumpWidget(_host(Builder(builder: server.builder)));

    expect(find.byKey(const Key('server-balance')), findsOneWidget);
    expect(find.text('Model disconnected'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the setup prompt runs the setup action', (tester) async {
    var setupCalls = 0;
    final panel = _panels(
      serverConfigured: false,
      onSetupServer: () => setupCalls++,
    ).singleWhere((panel) => panel.id == AiuiPanelIds.serverConfig);
    await tester.pumpWidget(_host(Builder(builder: panel.builder)));

    expect(find.text('Server not configured.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('server-config-setup')));
    expect(setupCalls, 1);
  });

  testWidgets('the recovery prompt shows the message and runs the action', (
    tester,
  ) async {
    var createCalls = 0;
    final panel = _panels(
      hasRecoveryKey: false,
      onCreateKey: () => createCalls++,
    ).singleWhere((panel) => panel.id == AiuiPanelIds.recoveryKey);
    await tester.pumpWidget(_host(Builder(builder: panel.builder)));

    expect(
      find.text(
        'Create a recovery key to save settings, register on the server and '
        'move your data.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('recovery-key-create')));
    expect(createCalls, 1);
    expect(tester.takeException(), isNull);
  });
}
