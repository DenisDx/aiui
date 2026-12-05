/// Per-tool call/time/volume budgets and their runtime limiter (SPEC 7.10).
///
/// The settings layer resolves effective values (`tools.budgets.defaults`
/// merged with `tools.budgets.per_tool.<name>`) and supplies them to
/// [ToolRuntime] through a [ToolBudgetResolver]. [ToolBudgetLimiter] owns the
/// mutable usage state:
///
/// * a sliding window of call timestamps per tool (`maxCallsPerMinute`);
/// * per-session call, execution-duration and argument/result volume counters
///   (`maxCallsPerSession`, `maxDurationMs`, `maxVolumeBytes`);
/// * per-tool in-flight calls (`maxConcurrentCalls`).
///
/// The limiter is deliberately state-only and synchronous: callers decide how
/// a violation is reported. [ToolRuntime] turns it into a correlated
/// `tool.result` error plus a diagnostic and never retries the call.
///
/// A zero call/duration/volume limit means "not configured" (unlimited). The
/// concurrency and per-call caps are always effective once a resolver returns a
/// [ToolBudget].
library;

/// Clock used by [ToolBudgetLimiter], in milliseconds.
typedef ToolBudgetClock = int Function();

/// One tool's effective call/time/volume budget (SPEC 7.10).
final class ToolBudget {
  const ToolBudget._({
    required this.maxCallsPerMinute,
    required this.maxCallsPerSession,
    required this.maxDurationMs,
    required this.maxVolumeBytes,
    required this.maxConcurrentCalls,
    required this.callTimeout,
    required this.maxResultBytes,
  });

  /// Creates a budget.
  ///
  /// Throws [ArgumentError] for a negative call/duration/volume limit, a
  /// non-positive concurrency limit, timeout or result-size limit.
  factory ToolBudget({
    int maxCallsPerMinute = 0,
    int maxCallsPerSession = 0,
    int maxDurationMs = 0,
    int maxVolumeBytes = 0,
    int? maxConcurrentCalls,
    Duration? callTimeout,
    int? maxResultBytes,
  }) {
    if (maxCallsPerMinute < 0) {
      throw ArgumentError.value(
        maxCallsPerMinute,
        'maxCallsPerMinute',
        'the per-minute call limit cannot be negative',
      );
    }
    if (maxCallsPerSession < 0) {
      throw ArgumentError.value(
        maxCallsPerSession,
        'maxCallsPerSession',
        'the per-session call limit cannot be negative',
      );
    }
    if (maxDurationMs < 0) {
      throw ArgumentError.value(
        maxDurationMs,
        'maxDurationMs',
        'the session duration limit cannot be negative',
      );
    }
    if (maxVolumeBytes < 0) {
      throw ArgumentError.value(
        maxVolumeBytes,
        'maxVolumeBytes',
        'the session volume limit cannot be negative',
      );
    }
    if (maxConcurrentCalls != null && maxConcurrentCalls <= 0) {
      throw ArgumentError.value(
        maxConcurrentCalls,
        'maxConcurrentCalls',
        'the concurrent call limit must be positive when set',
      );
    }
    if (callTimeout != null && callTimeout <= Duration.zero) {
      throw ArgumentError.value(
        callTimeout,
        'callTimeout',
        'the per-call timeout must be positive when set',
      );
    }
    if (maxResultBytes != null && maxResultBytes <= 0) {
      throw ArgumentError.value(
        maxResultBytes,
        'maxResultBytes',
        'the result size limit must be positive when set',
      );
    }
    return ToolBudget._(
      maxCallsPerMinute: maxCallsPerMinute,
      maxCallsPerSession: maxCallsPerSession,
      maxDurationMs: maxDurationMs,
      maxVolumeBytes: maxVolumeBytes,
      maxConcurrentCalls: maxConcurrentCalls,
      callTimeout: callTimeout,
      maxResultBytes: maxResultBytes,
    );
  }

  /// A budget without call/duration/volume/concurrency limits that keeps the
  /// runtime defaults for timeout and result size.
  static const ToolBudget unlimited = ToolBudget._(
    maxCallsPerMinute: 0,
    maxCallsPerSession: 0,
    maxDurationMs: 0,
    maxVolumeBytes: 0,
    maxConcurrentCalls: null,
    callTimeout: null,
    maxResultBytes: null,
  );

  /// Calls allowed in any rolling minute; `0` means unlimited.
  final int maxCallsPerMinute;

  /// Calls allowed in one session; `0` means unlimited.
  final int maxCallsPerSession;

  /// Total execution time allowed in one session; `0` means unlimited.
  final int maxDurationMs;

  /// Total argument/result bytes allowed in one session; `0` means unlimited.
  final int maxVolumeBytes;

  /// Concurrent calls allowed for this tool; `null` means no per-tool limit.
  final int? maxConcurrentCalls;

  /// Timeout of one call; `null` keeps the runtime default.
  final Duration? callTimeout;

  /// Maximum serialized result size; `null` keeps the runtime default.
  final int? maxResultBytes;
}

/// The budget dimension a [ToolBudgetViolation] refers to.
enum ToolBudgetLimit {
  /// `maxCallsPerMinute` was reached.
  callsPerMinute,

  /// `maxCallsPerSession` was reached.
  callsPerSession,

  /// `maxDurationMs` was reached.
  duration,

  /// `maxVolumeBytes` was reached.
  volume,

  /// `maxConcurrentCalls` was reached.
  concurrency,
}

/// A refused budget check; the call was not executed.
final class ToolBudgetViolation {
  /// Creates a violation with a secret-free model-visible [message].
  const ToolBudgetViolation({required this.limit, required this.message});

  /// Which budget dimension refused the call.
  final ToolBudgetLimit limit;

  /// Secret-free explanation placed in the `tool.result` error.
  final String message;

  @override
  String toString() => 'tool budget violation (${limit.name}): $message';
}

/// Resolves the effective budget of a tool (SPEC 7.10).
abstract interface class ToolBudgetResolver {
  /// Returns the budget for [tool], or `null` when budgeting is disabled for
  /// that tool.
  ToolBudget? budgetFor(String tool);
}

/// Immutable resolver over a per-tool map and an optional fallback budget.
final class MapToolBudgetResolver implements ToolBudgetResolver {
  /// Creates a resolver.
  ///
  /// [budgets] entries take precedence over [fallback].
  MapToolBudgetResolver({
    Map<String, ToolBudget> budgets = const <String, ToolBudget>{},
    this.fallback,
  }) : _budgets = Map<String, ToolBudget>.unmodifiable(budgets);

  final Map<String, ToolBudget> _budgets;

  /// Budget used for tools absent from the map; `null` disables budgeting.
  final ToolBudget? fallback;

  @override
  ToolBudget? budgetFor(String tool) => _budgets[tool] ?? fallback;
}

/// Observable usage counters of one tool and session.
final class ToolBudgetUsage {
  /// Creates a usage snapshot.
  const ToolBudgetUsage({
    this.callsInWindow = 0,
    this.callsInSession = 0,
    this.durationMs = 0,
    this.volumeBytes = 0,
    this.activeCalls = 0,
  });

  /// No recorded usage.
  static const ToolBudgetUsage empty = ToolBudgetUsage();

  /// Call timestamps still inside the rolling rate window.
  final int callsInWindow;

  /// Calls started in this session.
  final int callsInSession;

  /// Execution time charged to this session.
  final int durationMs;

  /// Argument plus result bytes charged to this session.
  final int volumeBytes;

  /// Calls currently in flight for this tool.
  final int activeCalls;

  /// Whether every counter is zero.
  bool get isUnused =>
      callsInWindow == 0 &&
      callsInSession == 0 &&
      durationMs == 0 &&
      volumeBytes == 0 &&
      activeCalls == 0;
}

/// Mutable budget state shared by the runtime's tool calls.
///
/// All methods are synchronous, so a check followed by its reservation cannot
/// interleave with another call on the same isolate.
final class ToolBudgetLimiter {
  /// Creates a limiter.
  ///
  /// [rateWindow] must be positive; it is the rolling window of
  /// `maxCallsPerMinute`.
  ToolBudgetLimiter({
    ToolBudgetClock? clock,
    Duration rateWindow = const Duration(minutes: 1),
  }) : _clock = clock ?? _systemClock,
       _rateWindow = rateWindow {
    if (rateWindow <= Duration.zero) {
      throw ArgumentError.value(
        rateWindow,
        'rateWindow',
        'the rate window must be positive',
      );
    }
  }

  final ToolBudgetClock _clock;
  final Duration _rateWindow;
  final Map<String, List<int>> _callTimes = <String, List<int>>{};
  final Map<(String, String), _SessionUsage> _sessions =
      <(String, String), _SessionUsage>{};
  final Map<String, int> _active = <String, int>{};

  /// Checks every budget and, when allowed, reserves one in-flight slot.
  ///
  /// Returns `null` on success. A violation leaves all counters unchanged.
  ToolBudgetViolation? tryAcquire({
    required ToolBudget budget,
    required String tool,
    required String sessionId,
    required int argumentBytes,
  }) {
    final violation = _check(
      budget: budget,
      tool: tool,
      sessionId: sessionId,
      argumentBytes: argumentBytes,
      checkConcurrency: true,
    );
    if (violation != null) return violation;
    _active[tool] = (_active[tool] ?? 0) + 1;
    return null;
  }

  /// Releases one in-flight slot reserved by [tryAcquire].
  void releaseConcurrency(String tool) {
    final current = _active[tool] ?? 0;
    if (current <= 1) {
      _active.remove(tool);
    } else {
      _active[tool] = current - 1;
    }
  }

  /// Charges one execution start after the authoritative rate/session checks.
  ///
  /// Returns `null` when the call may execute. On success the call timestamp,
  /// session call count and argument volume are recorded; a violation leaves
  /// the counters unchanged.
  ToolBudgetViolation? beginExecution({
    required ToolBudget budget,
    required String tool,
    required String sessionId,
    required int argumentBytes,
  }) {
    final violation = _check(
      budget: budget,
      tool: tool,
      sessionId: sessionId,
      argumentBytes: argumentBytes,
      checkConcurrency: false,
    );
    if (violation != null) return violation;

    final now = _clock();
    (_callTimes[tool] ??= <int>[]).add(now);
    final usage = _usageFor(tool, sessionId);
    usage.calls++;
    usage.volumeBytes += _nonNegative(argumentBytes);
    return null;
  }

  /// Records execution duration and result volume.
  ///
  /// Returns a volume violation when the result pushes the session over
  /// `maxVolumeBytes`; the caller must then discard the result. The charge is
  /// still recorded so later calls stay blocked.
  ToolBudgetViolation? endExecution({
    required ToolBudget budget,
    required String tool,
    required String sessionId,
    required int durationMs,
    required int resultBytes,
  }) {
    final usage = _usageFor(tool, sessionId);
    usage.durationMs += _nonNegative(durationMs);
    usage.volumeBytes += _nonNegative(resultBytes);
    if (budget.maxVolumeBytes > 0 &&
        usage.volumeBytes > budget.maxVolumeBytes) {
      return ToolBudgetViolation(
        limit: ToolBudgetLimit.volume,
        message:
            'tool "$tool" exceeded its session volume budget '
            '(${budget.maxVolumeBytes} bytes); the result was not delivered',
      );
    }
    return null;
  }

  /// Drops the per-session counters of a closed session.
  ///
  /// Rate timestamps are per tool, not per session, and are kept for the
  /// rolling window. A late task completion after its session closed may
  /// recreate its entry; that is harmless.
  void releaseSession(String sessionId) {
    _sessions.removeWhere((key, _) => key.$2 == sessionId);
  }

  /// Returns the current usage snapshot for [tool] in [sessionId].
  ToolBudgetUsage usageFor(String tool, String sessionId) {
    final now = _clock();
    final times = _callTimes[tool];
    if (times != null) _prune(times, now);
    final usage = _sessions[(tool, sessionId)];
    return ToolBudgetUsage(
      callsInWindow: times?.length ?? 0,
      callsInSession: usage?.calls ?? 0,
      durationMs: usage?.durationMs ?? 0,
      volumeBytes: usage?.volumeBytes ?? 0,
      activeCalls: _active[tool] ?? 0,
    );
  }

  ToolBudgetViolation? _check({
    required ToolBudget budget,
    required String tool,
    required String sessionId,
    required int argumentBytes,
    required bool checkConcurrency,
  }) {
    final times = _callTimes[tool];
    if (times != null) _prune(times, _clock());
    final inWindow = times?.length ?? 0;
    if (budget.maxCallsPerMinute > 0 && inWindow >= budget.maxCallsPerMinute) {
      return ToolBudgetViolation(
        limit: ToolBudgetLimit.callsPerMinute,
        message:
            'tool "$tool" reached its rate limit '
            '(${budget.maxCallsPerMinute} calls per minute); the call was not '
            'executed',
      );
    }

    final usage = _sessions[(tool, sessionId)];
    if (budget.maxCallsPerSession > 0 &&
        (usage?.calls ?? 0) >= budget.maxCallsPerSession) {
      return ToolBudgetViolation(
        limit: ToolBudgetLimit.callsPerSession,
        message:
            'tool "$tool" reached its session call budget '
            '(${budget.maxCallsPerSession} calls); the call was not executed',
      );
    }
    if (budget.maxDurationMs > 0 &&
        (usage?.durationMs ?? 0) >= budget.maxDurationMs) {
      return ToolBudgetViolation(
        limit: ToolBudgetLimit.duration,
        message:
            'tool "$tool" exhausted its session duration budget '
            '(${budget.maxDurationMs} ms); the call was not executed',
      );
    }
    if (budget.maxVolumeBytes > 0 &&
        (usage?.volumeBytes ?? 0) + _nonNegative(argumentBytes) >
            budget.maxVolumeBytes) {
      return ToolBudgetViolation(
        limit: ToolBudgetLimit.volume,
        message:
            'tool "$tool" would exceed its session volume budget '
            '(${budget.maxVolumeBytes} bytes); the call was not executed',
      );
    }
    if (checkConcurrency &&
        budget.maxConcurrentCalls != null &&
        (_active[tool] ?? 0) >= budget.maxConcurrentCalls!) {
      return ToolBudgetViolation(
        limit: ToolBudgetLimit.concurrency,
        message:
            'tool "$tool" reached its concurrent call limit '
            '(${budget.maxConcurrentCalls}); the call was not executed',
      );
    }
    return null;
  }

  _SessionUsage _usageFor(String tool, String sessionId) =>
      _sessions.putIfAbsent((tool, sessionId), () => _SessionUsage());

  void _prune(List<int> times, int now) {
    final threshold = now - _rateWindow.inMilliseconds;
    times.removeWhere((timestamp) => timestamp <= threshold);
  }

  static int _nonNegative(int value) => value < 0 ? 0 : value;
}

final class _SessionUsage {
  int calls = 0;
  int durationMs = 0;
  int volumeBytes = 0;
}

int _systemClock() => DateTime.now().millisecondsSinceEpoch;
