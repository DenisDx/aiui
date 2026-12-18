// The panel host: standard grid sizing, drag reorder, hide/reopen and the
// pinned, height-resizable large slots.

import 'package:aiui/presentation/panel_host.dart';
import 'package:aiui/presentation/panel_model.dart';
import 'package:aiui/presentation/theme/aiui_tokens.dart';
import 'package:aiui_sdk/aiui_sdk.dart' show ThemeBrightness;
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

AiuiPanelDescriptor _large(String id, AiuiPanelAnchor anchor) =>
    AiuiPanelDescriptor(
      id: id,
      kind: AiuiPanelKind.large,
      anchor: anchor,
      title: (_) => 'Panel $id',
      icon: Icons.rectangle_outlined,
      builder: (_) => ColoredBox(
        key: Key('body-$id'),
        color: Colors.transparent,
        child: Text('Body $id'),
      ),
    );

class _Harness extends StatefulWidget {
  const _Harness({
    super.key,
    required this.panels,
    required this.order,
    this.theme,
    this.initialTopHeight,
    this.initialBottomHeight,
    this.onHeightsChanged,
  });

  final List<AiuiPanelDescriptor> panels;
  final List<String> order;
  final ThemeData? theme;
  final double? initialTopHeight;
  final double? initialBottomHeight;
  final void Function(double? top, double? bottom)? onHeightsChanged;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late List<String> order = List<String>.of(widget.order);
  List<String> hidden = <String>[];
  int reorderCalls = 0;
  int hiddenCalls = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: widget.theme,
      home: Scaffold(
        body: PanelHost(
          panels: widget.panels,
          order: order,
          hidden: hidden,
          onReorder: (next) {
            reorderCalls++;
            setState(() => order = next);
          },
          onHiddenChange: (next) {
            hiddenCalls++;
            setState(() => hidden = next);
          },
          initialTopHeight: widget.initialTopHeight,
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

void main() {
  testWidgets('standard panels are H tall and 1.5H–2H wide, in a flow', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    final key = GlobalKey<_HarnessState>();
    await tester.pumpWidget(
      _Harness(
        key: key,
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _standard('c'),
          _standard('d'),
        ],
        order: const <String>['a', 'b', 'c', 'd'],
      ),
    );
    await tester.pumpAndSettle();

    // The grid keeps a uniform outer margin of gap / 2 (gap 8).
    expect(
      tester.getTopLeft(find.byKey(const Key('panel-a'))),
      const Offset(4, 4),
    );
    for (final id in <String>['a', 'b', 'c', 'd']) {
      final size = tester.getSize(find.byKey(Key('panel-$id')));
      expect(size.height, aiuiStandardPanelHeight);
      expect(size.width, inInclusiveRange(270, 360));
    }
    // 1000 px holds three panels; the fourth wraps to the next row.
    final first = tester.getTopLeft(find.byKey(const Key('panel-a')));
    final second = tester.getTopLeft(find.byKey(const Key('panel-b')));
    final third = tester.getTopLeft(find.byKey(const Key('panel-c')));
    final fourth = tester.getTopLeft(find.byKey(const Key('panel-d')));
    expect(second.dy, first.dy);
    expect(third.dy, first.dy);
    expect(second.dx, greaterThan(first.dx));
    expect(fourth.dy, greaterThan(first.dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('spacing.panel_gap controls the gap and the half-gap margin', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    final base = AiuiTokens.builtIn(ThemeBrightness.light);
    final themed = base.copyWith(spacing: base.spacing.copyWith(panelGap: 20));
    await tester.pumpWidget(
      _Harness(
        theme: themed.toThemeData(Brightness.light),
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _standard('c'),
        ],
        order: const <String>['a', 'b', 'c'],
      ),
    );
    await tester.pumpAndSettle();

    final a = tester.getRect(find.byKey(const Key('panel-a')));
    final b = tester.getRect(find.byKey(const Key('panel-b')));
    final c = tester.getRect(find.byKey(const Key('panel-c')));
    // Outer margin = gap / 2; the panel-to-panel distance is the full gap.
    expect(a.left, 10);
    expect(a.top, 10);
    expect(b.left - a.right, closeTo(20, 0.01));
    expect(1000 - c.right, closeTo(10, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('below 720 px the flow is a single full-width column', (
    tester,
  ) async {
    await _setSize(tester, const Size(600, 900));
    await tester.pumpWidget(
      _Harness(
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _standard('c'),
        ],
        order: const <String>['a', 'b', 'c'],
      ),
    );
    await tester.pumpAndSettle();

    final a = tester.getRect(find.byKey(const Key('panel-a')));
    final b = tester.getRect(find.byKey(const Key('panel-b')));
    final c = tester.getRect(find.byKey(const Key('panel-c')));
    // A uniform outer margin of gap / 2 (gap 8) insets the single column.
    expect(a.width, 600 - 8);
    expect(b.width, 600 - 8);
    expect(c.width, 600 - 8);
    expect(b.top, greaterThan(a.bottom));
    expect(c.top, greaterThan(b.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('hide shows a reopen chip; reopen restores the position', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    final key = GlobalKey<_HarnessState>();
    await tester.pumpWidget(
      _Harness(
        key: key,
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _standard('c'),
        ],
        order: const <String>['a', 'b', 'c'],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('panel-hide-a')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-a')), findsNothing);
    expect(find.byKey(const Key('panel-show-a')), findsOneWidget);
    expect(find.text('Hidden panels'), findsNothing);
    expect(key.currentState!.hidden, <String>['a']);
    // The persisted order is unchanged, so reopening restores the position.
    expect(key.currentState!.order, <String>['a', 'b', 'c']);

    await tester.tap(find.byKey(const Key('panel-show-a')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-show-a')), findsNothing);
    expect(find.byKey(const Key('panel-a')), findsOneWidget);
    expect(key.currentState!.order, <String>['a', 'b', 'c']);
    expect(
      tester.getTopLeft(find.byKey(const Key('panel-a'))).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('panel-b'))).dx),
    );
  });

  testWidgets('dragging a hidden chip reorders hidden panels and reports it', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    final key = GlobalKey<_HarnessState>();
    await tester.pumpWidget(
      _Harness(
        key: key,
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _standard('c'),
        ],
        order: const <String>['a', 'b', 'c'],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('panel-hide-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panel-hide-b')));
    await tester.pumpAndSettle();
    expect(key.currentState!.hidden, <String>['a', 'b']);
    expect(key.currentState!.hiddenCalls, 2);

    final start = tester.getCenter(
      find.byKey(const Key('panel-hidden-drag-b')),
    );
    final end = tester.getCenter(find.byKey(const Key('panel-show-a')));
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(key.currentState!.hidden, <String>['b', 'a']);
    expect(key.currentState!.hiddenCalls, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a header handle reorders the grid and reports it', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    final key = GlobalKey<_HarnessState>();
    await tester.pumpWidget(
      _Harness(
        key: key,
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _standard('c'),
        ],
        order: const <String>['a', 'b', 'c'],
      ),
    );
    await tester.pumpAndSettle();

    final start = tester.getCenter(find.byKey(const Key('panel-drag-a')));
    final end = tester.getCenter(find.byKey(const Key('panel-c')));
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(key.currentState!.order, <String>['b', 'a', 'c']);
    expect(key.currentState!.reorderCalls, 1);
    expect(
      tester.getTopLeft(find.byKey(const Key('panel-b'))).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('panel-a'))).dx),
    );
  });

  testWidgets('large panels are pinned, full width and height-resizable', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    double? savedTop;
    double? savedBottom;
    await tester.pumpWidget(
      _Harness(
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _standard('b'),
          _large('debug', AiuiPanelAnchor.top),
          _large('chat', AiuiPanelAnchor.bottom),
        ],
        order: const <String>['a', 'b'],
        onHeightsChanged: (top, bottom) {
          savedTop = top;
          savedBottom = bottom;
        },
      ),
    );
    await tester.pumpAndSettle();

    final debug = tester.getRect(find.byKey(const Key('panel-debug')));
    final chat = tester.getRect(find.byKey(const Key('panel-chat')));
    expect(debug.width, 1000 - 8);
    expect(chat.width, 1000 - 8);
    // Large panels share the uniform gap / 2 outer margin of the grid.
    expect(debug.left, 4);
    expect(chat.left, 4);
    // Debug is above the grid, chat is pinned to the bottom.
    expect(
      debug.bottom,
      lessThanOrEqualTo(tester.getTopLeft(find.byKey(const Key('panel-a'))).dy),
    );
    expect(chat.bottom, closeTo(800 - 4, 0.5));

    final before = debug.height;
    await tester.drag(
      find.byKey(const Key('panel-resize-debug')),
      const Offset(0, 40),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('panel-debug'))).height,
      greaterThan(before),
    );
    expect(savedTop, greaterThan(before));

    final chatBefore = tester
        .getSize(find.byKey(const Key('panel-chat')))
        .height;
    await tester.drag(
      find.byKey(const Key('panel-resize-chat')),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('panel-chat'))).height,
      greaterThan(chatBefore),
    );
    expect(savedBottom, greaterThan(chatBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('persisted large-panel heights are restored', (tester) async {
    await _setSize(tester, const Size(1000, 800));
    await tester.pumpWidget(
      _Harness(
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _large('debug', AiuiPanelAnchor.top),
          _large('chat', AiuiPanelAnchor.bottom),
        ],
        order: const <String>['a'],
        initialTopHeight: 260,
        initialBottomHeight: 220,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const Key('panel-debug'))).height,
      closeTo(260, 1),
    );
    expect(
      tester.getSize(find.byKey(const Key('panel-chat'))).height,
      closeTo(220, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('large panels can be hidden and reopened from the header', (
    tester,
  ) async {
    await _setSize(tester, const Size(1000, 800));
    await tester.pumpWidget(
      _Harness(
        panels: <AiuiPanelDescriptor>[
          _standard('a'),
          _large('debug', AiuiPanelAnchor.top),
          _large('chat', AiuiPanelAnchor.bottom),
        ],
        order: const <String>['a'],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('panel-hide-chat')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-chat')), findsNothing);
    expect(find.byKey(const Key('panel-show-chat')), findsOneWidget);

    await tester.tap(find.byKey(const Key('panel-show-chat')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-chat')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
