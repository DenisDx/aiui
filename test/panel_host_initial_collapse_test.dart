// Panel host one-time initial small-layout collapse and chat height floor.

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aiui/presentation/panel_host.dart';
import 'package:aiui/presentation/panel_model.dart';

AiuiPanelDescriptor _standard(String id) => AiuiPanelDescriptor(
  id: id,
  kind: AiuiPanelKind.standard,
  title: (_) => 'Panel $id',
  icon: Icons.circle_outlined,
  builder: (_) => ColoredBox(
    key: Key('body-$id'),
    color: Colors.transparent,
    child: Text('Body $id'),
  ),
);

AiuiPanelDescriptor get _chatPanel => AiuiPanelDescriptor(
  id: 'chat',
  kind: AiuiPanelKind.large,
  anchor: AiuiPanelAnchor.bottom,
  title: (_) => 'Panel chat',
  icon: Icons.rectangle_outlined,
  builder: (_) => const ColoredBox(
    key: Key('body-chat'),
    color: Colors.transparent,
    child: Text('Body chat'),
  ),
);

class _Harness extends StatefulWidget {
  const _Harness({
    super.key,
    required this.panels,
    required this.order,
  });

  final List<AiuiPanelDescriptor> panels;
  final List<String> order;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  List<String> hidden = const <String>[];
  int hiddenCalls = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: PanelHost(
          panels: widget.panels,
          order: widget.order,
          hidden: hidden,
          onReorder: (_) {},
          onHiddenChange: (next) {
            hiddenCalls++;
            setState(() => hidden = next);
          },
          initialCollapse: true,
        ),
      ),
    );
  }
}

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'initial collapse hides collapsible panels in order and keeps the rest',
    (tester) async {
      await _setSize(tester, const Size(1000, 700));
      const standardIds = <String>[
        'tokens_turn',
        'tokens_total',
        'mcp',
        'record',
        'server',
        'finish_setup',
      ];
      final key = GlobalKey<_HarnessState>();
      await tester.pumpWidget(
        _Harness(
          key: key,
          panels: <AiuiPanelDescriptor>[
            for (final id in standardIds) _standard(id),
            _chatPanel,
          ],
          order: standardIds,
        ),
      );
      await tester.pumpAndSettle();

      // Available height 692, half 346. Three rows (556) exceed it; hiding
      // tokens_turn/tokens_total/mcp leaves one row (180) + hidden header (44).
      expect(key.currentState!.hidden, <String>[
        'tokens_turn',
        'tokens_total',
        'mcp',
      ]);
      expect(key.currentState!.hiddenCalls, 1);
      for (final id in const <String>['tokens_turn', 'tokens_total', 'mcp']) {
        expect(find.byKey(Key('panel-$id')), findsNothing);
        expect(find.byKey(Key('panel-show-$id')), findsOneWidget);
      }
      // Non-collapsible panels and the remaining collapsible ones stay shown.
      for (final id in const <String>['record', 'server', 'finish_setup']) {
        expect(find.byKey(Key('panel-$id')), findsOneWidget);
      }
      expect(find.byKey(const Key('panel-chat')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'chat keeps the 25% floor when the grid still exceeds half after collapse',
    (tester) async {
      await _setSize(tester, const Size(1000, 600));
      final standardIds = <String>[
        'record',
        for (var index = 0; index < 7; index++) 'plugin$index',
      ];
      final key = GlobalKey<_HarnessState>();
      await tester.pumpWidget(
        _Harness(
          key: key,
          panels: <AiuiPanelDescriptor>[
            for (final id in standardIds) _standard(id),
            _chatPanel,
          ],
          order: standardIds,
        ),
      );
      await tester.pumpAndSettle();

      // Only `record` is collapsible; seven non-collapsible panels remain in
      // three rows (556) plus the hidden header, well above half of 592.
      expect(key.currentState!.hidden, <String>['record']);
      expect(key.currentState!.hiddenCalls, 1);
      final chat = tester.getSize(find.byKey(const Key('panel-chat')));
      expect(chat.height, closeTo((600 - 8) * 0.25, 0.5));
      expect(tester.takeException(), isNull);
    },
  );
}
