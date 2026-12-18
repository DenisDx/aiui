// Panel host bottom-slot auto-height on reflow (window resize / panel set).

import 'package:aiui/presentation/panel_host.dart';
import 'package:aiui/presentation/panel_model.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
    required this.panels,
    required this.order,
    this.initialBottomHeight,
    this.onHeightsChanged,
  });

  final List<AiuiPanelDescriptor> panels;
  final List<String> order;
  final double? initialBottomHeight;
  final void Function(double? top, double? bottom)? onHeightsChanged;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: PanelHost(
          panels: widget.panels,
          order: widget.order,
          hidden: const <String>[],
          onReorder: (_) {},
          onHiddenChange: (_) {},
          initialBottomHeight: widget.initialBottomHeight,
          onHeightsChanged: widget.onHeightsChanged,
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

double _chatHeight(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('panel-chat'))).height;

void main() {
  testWidgets('grid below half: a resize auto-fills the conversation', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    double? savedBottom;
    var heightCalls = 0;
    await tester.pumpWidget(
      _Harness(
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _chatPanel,
        ],
        order: const <String>['a', 'b'],
        initialBottomHeight: 200,
        onHeightsChanged: (_, bottom) {
          heightCalls++;
          savedBottom = bottom;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(_chatHeight(tester), closeTo(200, 0.5));

    // Height 1000: the available height is 992 (outer gap / 2 padding). One
    // grid row is 180 plus the 8 px grid/conversation gap, so the conversation
    // should fill 992 - 180 - 8 = 804.
    tester.view.physicalSize = const Size(1000, 1000);
    await tester.pumpAndSettle();

    expect(_chatHeight(tester), closeTo(804, 0.5));
    expect(heightCalls, 1);
    expect(savedBottom, isNull);
  });

  testWidgets(
    'grid above half without covering: a resize still auto-fills the conversation',
    (tester) async {
      await _setSize(tester, const Size(1000, 800));
      final panels = <AiuiPanelDescriptor>[
        for (final id in const <String>['a', 'b', 'c', 'd', 'e', 'f', 'g'])
          _standard(id),
        _chatPanel,
      ];
      await tester.pumpWidget(
        _Harness(
          panels: panels,
          order: const <String>['a', 'b', 'c', 'd', 'e', 'f', 'g'],
          initialBottomHeight: 200,
        ),
      );
      await tester.pumpAndSettle();
      expect(_chatHeight(tester), closeTo(200, 0.5));

      // Three rows = 3 * 180 + 2 * 8 = 556 (> half of 892 at height 900).
      // New fill height = 892 - 556 - 8 = 328.
      tester.view.physicalSize = const Size(1000, 900);
      await tester.pumpAndSettle();

      expect(_chatHeight(tester), closeTo(328, 0.5));
    },
  );

  testWidgets(
    'grid above half while covering: a resize keeps the sticky height',
    (tester) async {
      await _setSize(tester, const Size(1000, 800));
      var heightCalls = 0;
      final panels = <AiuiPanelDescriptor>[
        for (final id in const <String>['a', 'b', 'c', 'd', 'e', 'f', 'g'])
          _standard(id),
        _chatPanel,
      ];
      await tester.pumpWidget(
        _Harness(
          panels: panels,
          order: const <String>['a', 'b', 'c', 'd', 'e', 'f', 'g'],
          initialBottomHeight: 300,
          onHeightsChanged: (_, _) => heightCalls++,
        ),
      );
      await tester.pumpAndSettle();
      expect(_chatHeight(tester), closeTo(300, 0.5));

      // The previous fill height was 792 - 556 = 236, so 300 was covering.
      tester.view.physicalSize = const Size(1000, 900);
      await tester.pumpAndSettle();

      expect(_chatHeight(tester), closeTo(300, 0.5));
      expect(heightCalls, 0);
    },
  );
}
