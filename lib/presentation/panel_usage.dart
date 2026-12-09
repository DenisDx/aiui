/// Token-usage accounting for the workspace panels.
library;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../nodes/node_qwen_live_sound_llm.dart';

/// Splits cumulative model usage into a session total and a current-turn delta.
///
/// The provider reports cumulative totals. This controller keeps the last
/// snapshot as the baseline, adds each positive difference to the turn total,
/// and clears the turn on [beginTurn]. A counter that decreases (a new session)
/// resets the turn instead of producing a negative value.
final class PanelUsageController extends ChangeNotifier {
  QwenUsageTotals _total = const QwenUsageTotals(<String, num>{});
  Map<String, num> _previous = const <String, num>{};
  Map<String, num> _turn = const <String, num>{};

  /// Cumulative usage of the current model session.
  QwenUsageTotals get total => _total;

  /// Usage accumulated during the current conversation turn.
  Map<String, num> get turnValues => _turn;

  /// Records a cumulative usage snapshot and updates the turn delta.
  void update(QwenUsageTotals next) {
    var reset = _total.values.isNotEmpty && next.values.isEmpty;
    for (final entry in next.values.entries) {
      if ((_previous[entry.key] ?? 0) > entry.value) reset = true;
    }
    if (reset) {
      _turn = const <String, num>{};
      _previous = const <String, num>{};
    }
    if (next.values.isNotEmpty) {
      final turn = Map<String, num>.of(_turn);
      for (final entry in next.values.entries) {
        final delta = entry.value - (_previous[entry.key] ?? 0);
        if (delta > 0) turn[entry.key] = (turn[entry.key] ?? 0) + delta;
      }
      _turn = Map<String, num>.unmodifiable(turn);
    }
    _previous = Map<String, num>.unmodifiable(next.values);
    _total = next;
    notifyListeners();
  }

  /// Starts a new conversation turn; the next reports accumulate from here.
  void beginTurn() {
    if (_turn.isEmpty) return;
    _turn = const <String, num>{};
    notifyListeners();
  }

  /// Clears the totals and the turn (forget the session).
  void reset() {
    if (_total.values.isEmpty && _turn.isEmpty) return;
    _total = const QwenUsageTotals(<String, num>{});
    _previous = const <String, num>{};
    _turn = const <String, num>{};
    notifyListeners();
  }
}
