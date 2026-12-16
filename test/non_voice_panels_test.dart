// The shared non-voice panel set: prompt visibility and panel actions.

import 'package:aiui/presentation/non_voice_panels.dart';
import 'package:aiui/presentation/panel_model.dart';
import 'package:aiui/settings/app_config_runtime.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds the non-voice set with the given state.
List<AiuiPanelDescriptor> _panels({
  bool serverConfigured = true,
  VoidCallback? onSetupServer,
  VoidCallback? onGenerateKey,
  VoidCallback? onRegister,
  AiuiWorkingMode workingMode = AiuiWorkingMode.offline,
}) => buildNonVoicePanels(
  serverStats: null,
  accountSession: null,
  serverConfigured: serverConfigured,
  onSetupServer: onSetupServer ?? () {},
  onGenerateKey: onGenerateKey ?? () {},
  onRegister: onRegister ?? () {},
  workingMode: workingMode,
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
    test('a configured server leaves only the server panel', () {
      expect(_ids(_panels()), <String>[AiuiPanelIds.server]);
    });

    test('the setup prompt registers while the endpoint is empty', () {
      expect(_ids(_panels(serverConfigured: false)), <String>[
        AiuiPanelIds.server,
        AiuiPanelIds.serverConfig,
      ]);
    });

    test('the removed recovery-key panel is never registered', () {
      expect(
        _ids(_panels(serverConfigured: false)),
        isNot(contains('recovery_key')),
      );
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
}
