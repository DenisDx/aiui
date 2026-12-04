/// Small injectable timers for the Qwen node heuristics.
///
/// The Live dialect has no final transcript and no response-boundary event
/// (SPEC_.md). The node derives both boundaries with idle timers; making the
/// scheduler injectable keeps the tests deterministic without wall-clock
/// waits.
library;

import 'dart:async';

/// A scheduled callback.
abstract interface class QwenTimerHandle {
  /// Prevents the callback from running. Calling it twice is a no-op.
  void cancel();
}

/// Schedules one-shot callbacks.
abstract interface class QwenTimerScheduler {
  /// Runs [action] after [delay].
  QwenTimerHandle schedule(Duration delay, void Function() action);
}

/// Production scheduler backed by [Timer].
final class SystemQwenTimerScheduler implements QwenTimerScheduler {
  /// Creates a system scheduler.
  const SystemQwenTimerScheduler();

  @override
  QwenTimerHandle schedule(Duration delay, void Function() action) =>
      _SystemQwenTimerHandle(Timer(delay, action));
}

final class _SystemQwenTimerHandle implements QwenTimerHandle {
  _SystemQwenTimerHandle(this._timer);

  final Timer _timer;

  @override
  void cancel() => _timer.cancel();
}
