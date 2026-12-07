// The adaptive central working-area width (SPEC §16.4).

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui/presentation/aiui_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiuiContentWidth.effectiveWidth', () {
    test('a share of 100 uses the full viewport width', () {
      expect(
        AiuiContentWidth.effectiveWidth(
          viewportWidth: 2000,
          maxWidthPx: 600,
          widthPercent: 100,
        ),
        2000,
      );
      expect(
        AiuiContentWidth.effectiveWidth(
          viewportWidth: 320,
          maxWidthPx: 600,
          widthPercent: 100,
        ),
        320,
      );
    });

    test('below the pixel threshold the full viewport is used', () {
      expect(
        AiuiContentWidth.effectiveWidth(
          viewportWidth: 500,
          maxWidthPx: 600,
          widthPercent: 50,
        ),
        500,
      );
    });

    test('above the threshold the share wins but the pixel floor applies', () {
      // 1000 * 50% = 500, floored to the 600 px threshold.
      expect(
        AiuiContentWidth.effectiveWidth(
          viewportWidth: 1000,
          maxWidthPx: 600,
          widthPercent: 50,
        ),
        600,
      );
      // 1600 * 50% = 800, above the 600 px threshold.
      expect(
        AiuiContentWidth.effectiveWidth(
          viewportWidth: 1600,
          maxWidthPx: 600,
          widthPercent: 50,
        ),
        800,
      );
    });
  });

  group('AiuiContentWidth widget', () {
    Future<double> widthFor(
      WidgetTester tester, {
      required double viewportWidth,
      required int maxWidthPx,
      required int widthPercent,
    }) async {
      tester.view.physicalSize = Size(viewportWidth, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: AiuiContentWidth(
            maxWidthPx: maxWidthPx,
            widthPercent: widthPercent,
            child: const SizedBox(
              key: Key('content'),
              width: double.infinity,
              height: 10,
            ),
          ),
        ),
      );
      return tester.getSize(find.byKey(const Key('content'))).width;
    }

    testWidgets('wires the pixel threshold and share to the constraints', (
      tester,
    ) async {
      expect(
        await widthFor(
          tester,
          viewportWidth: 1000,
          maxWidthPx: 600,
          widthPercent: 50,
        ),
        600,
      );
      expect(
        await widthFor(
          tester,
          viewportWidth: 1000,
          maxWidthPx: 600,
          widthPercent: 100,
        ),
        1000,
      );
      expect(
        await widthFor(
          tester,
          viewportWidth: 320,
          maxWidthPx: 600,
          widthPercent: 50,
        ),
        320,
      );
    });
  });

  group('AiuiConversationWidth', () {
    Future<double> widthFor(
      WidgetTester tester, {
      required int widthPercent,
      double viewportWidth = 2000,
    }) async {
      tester.view.physicalSize = Size(viewportWidth, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: AiuiConversationWidth(
            widthPercent: widthPercent,
            child: const SizedBox(
              key: Key('conversation'),
              width: double.infinity,
              height: 10,
            ),
          ),
        ),
      );
      return tester.getSize(find.byKey(const Key('conversation'))).width;
    }

    testWidgets('a share of 100 spans the full working area', (tester) async {
      // The content wrapper is already uncapped at 100%; the conversation
      // must not reintroduce the 800 px cap and its side margins.
      expect(await widthFor(tester, widthPercent: 100), 2000);
    });

    testWidgets('a share below 100 keeps the conversation cap', (tester) async {
      expect(await widthFor(tester, widthPercent: 50), 800);
    });
  });

  group('AiuiContentWidth resize handle', () {
    Future<void> pumpArea(
      WidgetTester tester, {
      required double viewportWidth,
      required int maxWidthPx,
      required int widthPercent,
    }) async {
      tester.view.physicalSize = Size(viewportWidth, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: AiuiContentWidth(
            maxWidthPx: maxWidthPx,
            widthPercent: widthPercent,
            child: const SizedBox(
              key: Key('content'),
              width: double.infinity,
              height: 600,
            ),
          ),
        ),
      );
    }

    double contentWidth(WidgetTester tester) =>
        tester.getSize(find.byKey(const Key('content'))).width;

    testWidgets('is absent when the share is not capping the area', (
      tester,
    ) async {
      await pumpArea(
        tester,
        viewportWidth: 1000,
        maxWidthPx: 600,
        widthPercent: 100,
      );
      expect(find.byKey(AiuiContentWidth.handleKey), findsNothing);

      await pumpArea(
        tester,
        viewportWidth: 500,
        maxWidthPx: 600,
        widthPercent: 50,
      );
      expect(find.byKey(AiuiContentWidth.handleKey), findsNothing);
    });

    testWidgets('drags within [maxWidthPx, viewport] in the percent branch', (
      tester,
    ) async {
      await pumpArea(
        tester,
        viewportWidth: 1000,
        maxWidthPx: 600,
        widthPercent: 50,
      );
      final handle = find.byKey(AiuiContentWidth.handleKey);
      expect(handle, findsOneWidget);
      expect(contentWidth(tester), 600);

      // Right grows toward the viewport.
      await tester.drag(handle, const Offset(150, 0));
      await tester.pump();
      expect(contentWidth(tester), 750);

      // Left shrinks to the pixel floor, not below it.
      await tester.drag(handle, const Offset(-1000, 0));
      await tester.pump();
      expect(contentWidth(tester), 600);

      // Right clamps at the viewport.
      await tester.drag(handle, const Offset(1000, 0));
      await tester.pump();
      expect(contentWidth(tester), 1000);
    });
  });
}
