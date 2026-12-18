// Panel host settle-triggered initial collapse and chat height floor.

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
    this.initialSeen = const <String>[],
  });

  final List<AiuiPanelDescriptor> panels;
  final List<String> order;
  final List<String> initialSeen;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  List<String> hidden = const <String>[];
  int hiddenCalls = 0;
  List<String> seen = const <String>[];
  int seenCalls = 0;

  @override
  void initState() {
    super.initState();
    seen = widget.initialSeen;
  }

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
          seenPanels: seen,
          onSeenChange: (next) {
            seenCalls++;
            setState(() => seen = next);
          },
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

List<AiuiPanelDescriptor> _panelsFor(Iterable<String> ids) => <AiuiPanelDescriptor>[
  for (final id in ids) _standard(id),
  _chatPanel,
];

void main() {
  testWidgets(
    'no collapse on first build while more than one collapsible panel is unseen',
    (tester) async {
      await _setSize(tester, const Size(1000, 700));
      const standardIds = <String>[
        'tokens_turn',
        'tokens_total',
        'record',
        'server',
        'finish_setup',
      ];
      final key = GlobalKey<_HarnessState>();
      await tester.pumpWidget(
        _Harness(
          key: key,
          panels: _panelsFor(standardIds),
          order: standardIds,
        ),
      );
      await tester.pumpAndSettle();

      // Grid is above half, but both mcp and balance are still unseen (>1).
      expect(key.currentState!.hidden, isEmpty);
      expect(key.currentState!.hiddenCalls, 0);
      expect(key.currentState!.seenCalls, 1);
      expect(key.currentState!.seen, containsAll(standardIds));
      expect(find.byKey(const Key('panel-record')), findsOneWidget);
      expect(find.byKey(const Key('panel-tokens_turn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapse runs when a collapsible panel appears and unseen drops to <=1',
    (tester) async {
      await _setSize(tester, const Size(1000, 700));
      const initialIds = <String>[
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
          panels: _panelsFor(initialIds),
          order: initialIds,
          initialSeen: const <String>[
            'tokens_turn',
            'tokens_total',
            'mcp',
            'record',
            'server',
            'finish_setup',
          ],
        ),
      );
      await tester.pumpAndSettle();

      // No newly-seen panel on this build; balance is still unseen, so wait.
      expect(key.currentState!.hiddenCalls, 0);

      final withBalance = <String>[...initialIds, 'balance'];
      await tester.pumpWidget(
        _Harness(
          key: key,
          panels: _panelsFor(withBalance),
          order: withBalance,
        ),
      );
      await tester.pumpAndSettle();

      expect(key.currentState!.hidden, <String>[
        'tokens_turn',
        'tokens_total',
        'mcp',
        'record',
      ]);
      expect(key.currentState!.hiddenCalls, 1);
      for (final id in const <String>[
        'tokens_turn',
        'tokens_total',
        'mcp',
        'record',
      ]) {
        expect(find.byKey(Key('panel-$id')), findsNothing);
      }
      for (final id in const <String>['server', 'balance', 'finish_setup']) {
        expect(find.byKey(Key('panel-$id')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a single never-seen collapsible panel does not block the collapse',
    (tester) async {
      await _setSize(tester, const Size(1000, 700));
      const initialIds = <String>[
        'tokens_turn',
        'tokens_total',
        'record',
        'server',
        'finish_setup',
      ];
      final key = GlobalKey<_HarnessState>();
      await tester.pumpWidget(
        _Harness(
          key: key,
          panels: _panelsFor(initialIds),
          order: initialIds,
        ),
      );
      await tester.pumpAndSettle();

      // mcp and balance are both unseen on the first build, so no collapse.
      expect(key.currentState!.hiddenCalls, 0);

      // balance appears: only mcp remains unseen (<=1), so the collapse runs.
      final withBalance = <String>[...initialIds, 'balance'];
      await tester.pumpWidget(
        _Harness(
          key: key,
          panels: _panelsFor(withBalance),
          order: withBalance,
        ),
      );
      await tester.pumpAndSettle();

      expect(key.currentState!.hidden, <String>[
        'tokens_turn',
        'tokens_total',
        'record',
      ]);
      expect(key.currentState!.hiddenCalls, 1);
      expect(key.currentState!.seen, isNot(contains('mcp')));
      expect(find.byKey(const Key('panel-server')), findsOneWidget);
      expect(find.byKey(const Key('panel-balance')), findsOneWidget);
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
          panels: _panelsFor(standardIds),
          order: standardIds,
          // All other collapsible panels already seen; only `record` is newly
          // seen on this build, so the settle trigger fires immediately.
          initialSeen: const <String>[
            'tokens_turn',
            'tokens_total',
            'mcp',
            'server',
            'balance',
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(key.currentState!.hidden, <String>['record']);
      expect(key.currentState!.hiddenCalls, 1);
      final chat = tester.getSize(find.byKey(const Key('panel-chat')));
      // 592 px available → 25% is 148, so the 200 px conversation floor wins.
      expect(chat.height, closeTo(200, 0.5));
      expect(tester.takeException(), isNull);
    },
  );
}
