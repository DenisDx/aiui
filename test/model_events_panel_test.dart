// The debug large panel content: the model-event log, its filter and toggles,
// and the usage readout.

import 'dart:async';

import 'package:aiui/nodes/qwen/qwen_adapter.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/presentation/model_events_panel.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('renders events, filters live and copies all', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(ModelEventsPanel(modelEvents: events.stream)),
    );

    expect(find.byKey(const Key('model-event-log-empty')), findsOneWidget);
    events
      ..add(
        const QwenServerEvent(
          type: 'session.output_transcript.delta',
          summary: '{"delta":"Hello World"}',
        ),
      )
      ..add(
        const QwenServerEvent(
          type: 'session.usage.updated',
          summary: '{"seconds":5}',
        ),
      )
      ..add(
        const QwenServerEvent(
          type: 'session.output_audio.delta',
          summary: '{"delta":"<audio 1280 base64 chars>"}',
        ),
      );
    await tester.pump();

    expect(find.byKey(const Key('model-event-log')), findsOneWidget);
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('model-event-log')),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('model-event-filter')),
      'hello',
    );
    await tester.pump();
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsOneWidget,
    );
    expect(find.textContaining('session.usage.updated'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('model-event-filter')),
      '-audio',
    );
    await tester.pump();
    expect(find.textContaining('session.output_audio.delta'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('model-event-filter')),
      '"hello world"',
    );
    await tester.pump();
    expect(
      find.textContaining('session.output_transcript.delta'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('model-event-filter')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('model-event-copy-all')));
    await tester.pump();

    expect(calls, hasLength(1));
    final arguments = calls.single.arguments as Map<Object?, Object?>;
    expect(
      arguments['text'],
      'session.output_transcript.delta {"delta":"Hello World"}\n'
      'session.usage.updated {"seconds":5}\n'
      'session.output_audio.delta {"delta":"<audio 1280 base64 chars>"}',
    );
  });

  testWidgets('wrap and truncate toggles change the rendered rows', (
    tester,
  ) async {
    final events = StreamController<QwenServerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      _host(ModelEventsPanel(modelEvents: events.stream)),
    );
    events
      ..add(
        const QwenServerEvent(
          type: 'session.output_transcript.delta',
          summary: '{"delta":"trimmed…"}',
          fullSummary: '{"delta":"the complete untruncated body"}',
        ),
      )
      ..add(
        const QwenServerEvent(
          type: 'session.output_audio.delta',
          summary: '{"delta":"<audio 1280 base64 chars>"}',
        ),
      );
    await tester.pump();

    Text entry() => tester.widget<Text>(find.byKey(const Key('model-event-0')));
    expect(entry().maxLines, isNull);
    expect(entry().softWrap, isTrue);

    await tester.tap(find.byKey(const Key('model-event-word-wrap')));
    await tester.pump();
    expect(entry().maxLines, 1);
    expect(entry().softWrap, isFalse);

    expect(find.textContaining('the complete untruncated body'), findsNothing);
    await tester.tap(find.byKey(const Key('model-event-truncate')));
    await tester.pump();
    expect(
      find.textContaining('the complete untruncated body'),
      findsOneWidget,
    );
    // Audio markers stay elided and no raw base64 can appear.
    expect(find.textContaining('<audio 1280 base64 chars>'), findsOneWidget);
  });

  testWidgets('usage readout follows the stream and exposes a tooltip', (
    tester,
  ) async {
    final usage = StreamController<QwenUsageTotals>.broadcast(sync: true);
    addTearDown(usage.close);
    await tester.pumpWidget(
      _host(ModelEventsPanel(usageChanges: usage.stream)),
    );

    expect(find.byKey(const Key('voice-usage')), findsNothing);
    usage.add(const QwenUsageTotals(<String, num>{'seconds': 12}));
    await tester.pump();

    expect(find.byKey(const Key('voice-usage')), findsOneWidget);
    expect(find.text('Model usage: 12 s'), findsOneWidget);
    expect(
      find.byTooltip('Cumulative model usage for this session'),
      findsOneWidget,
    );
    expect(
      find.byTooltip('Wrap long log lines inside the row'),
      findsOneWidget,
    );
    expect(
      find.byTooltip(
        'Shorten long payloads in the log. Audio is always elided.',
      ),
      findsOneWidget,
    );
  });

  test('filter parser keeps quoted spaces and applies prefixes', () {
    expect(ModelEventFilter.parse('').isEmpty, isTrue);
    final parsed = ModelEventFilter.parse(
      'alpha +beta -gamma "two words" -\'three words\'',
    );
    expect(parsed.includes, <String>['alpha', 'beta', 'two words']);
    expect(parsed.excludes, <String>['gamma', 'three words']);
    // A quoted leading sign is part of the token, not a prefix.
    final quotedSign = ModelEventFilter.parse('"-gamma"');
    expect(quotedSign.includes, <String>['-gamma']);
    expect(quotedSign.excludes, isEmpty);
    expect(ModelEventFilter.parse('- "" +').isEmpty, isTrue);

    final filter = ModelEventFilter.parse('Hello -world');
    expect(filter.matches('session.output_transcript HELLO'), isTrue);
    expect(filter.matches('hello world'), isFalse);
    expect(ModelEventFilter.empty.matches('anything'), isTrue);
  });
}
