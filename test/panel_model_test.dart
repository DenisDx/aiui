// The panel model: order/hidden resolution and the responsive width model.

import 'package:aiui/presentation/panel_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolvePanelOrder', () {
    test('drops unknown ids, dedupes and appends new panels', () {
      final order = resolvePanelOrder(
        storedOrder: <String>['tokens_total', 'gone', 'record', 'record'],
        standardIds: <String>['record', 'tokens_turn', 'tokens_total', 'new'],
      );
      // Known stored order first, then every registered panel not stored.
      expect(order, <String>['tokens_total', 'record', 'tokens_turn', 'new']);
    });

    test('an empty stored order resolves to the registration order', () {
      expect(
        resolvePanelOrder(
          storedOrder: const <String>[],
          standardIds: AiuiPanelIds.standard,
        ),
        AiuiPanelIds.defaultOrder,
      );
    });
  });

  group('resolveHiddenPanels', () {
    test('keeps known ids, drops unknown ones and dedupes', () {
      expect(
        resolveHiddenPanels(
          storedHidden: <String>['server', 'missing', 'server', 'chat'],
          knownIds: <String>['record', 'server', 'chat'],
        ),
        <String>['server', 'chat'],
      );
    });
  });

  group('aiuiPanelGridMetrics', () {
    test('a wide row holds as many panels as fit, between 1.5H and 2H', () {
      final metrics = aiuiPanelGridMetrics(
        availableWidth: 1000,
        mediumMinWidth: 720,
      );
      expect(metrics.columns, 3);
      expect(metrics.panelWidth, greaterThanOrEqualTo(270));
      expect(metrics.panelWidth, lessThanOrEqualTo(360));
    });

    test('lots of space still caps the width at 2H', () {
      final metrics = aiuiPanelGridMetrics(
        availableWidth: 800,
        mediumMinWidth: 720,
      );
      expect(metrics.columns, 2);
      expect(metrics.panelWidth, 360);
    });

    test('below the medium breakpoint it is one full-width column', () {
      for (final width in <double>[320, 600, 719]) {
        final metrics = aiuiPanelGridMetrics(
          availableWidth: width,
          mediumMinWidth: 720,
        );
        expect(metrics.columns, 1);
        expect(metrics.panelWidth, width);
      }
    });

    test('very wide screens keep the panel width bounded', () {
      final metrics = aiuiPanelGridMetrics(
        availableWidth: 3000,
        mediumMinWidth: 720,
      );
      expect(metrics.panelWidth, inInclusiveRange(270, 360));
      expect(metrics.panelWidth * metrics.columns, lessThanOrEqualTo(3000));
    });

    test('grid height adds the inter-row gaps only', () {
      expect(aiuiPanelGridHeight(rows: 0), 0);
      expect(aiuiPanelGridHeight(rows: 1), 180);
      expect(aiuiPanelGridHeight(rows: 3), 3 * 180 + 2 * 8);
    });
  });
}
