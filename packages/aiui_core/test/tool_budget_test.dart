import 'package:aiui_core/aiui_core.dart';
import 'package:test/test.dart';

void main() {
  group('ToolBudget validation', () {
    test('rejects negative limits', () {
      expect(() => ToolBudget(maxCallsPerMinute: -1), throwsArgumentError);
      expect(() => ToolBudget(maxDurationMs: -1), throwsArgumentError);
      expect(() => ToolBudget(maxVolumeBytes: -1), throwsArgumentError);
    });

    test('rejects non-positive effective limits', () {
      expect(() => ToolBudget(maxConcurrentCalls: 0), throwsArgumentError);
      expect(() => ToolBudget(callTimeout: Duration.zero), throwsArgumentError);
      expect(() => ToolBudget(maxResultBytes: 0), throwsArgumentError);
    });
  });

  group('ToolBudgetLimiter', () {
    late int now;
    late ToolBudgetLimiter limiter;

    setUp(() {
      now = 1000;
      limiter = ToolBudgetLimiter(clock: () => now);
    });

    test('the rate window slides and does not mutate on violation', () {
      final budget = ToolBudget(maxCallsPerMinute: 2);
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
      now += 1000;
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
      final violation = limiter.beginExecution(
        budget: budget,
        tool: 't',
        sessionId: 's1',
        argumentBytes: 0,
      );
      expect(violation?.limit, ToolBudgetLimit.callsPerMinute);
      expect(limiter.usageFor('t', 's1').callsInWindow, 2);

      now += 60000;
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
      expect(limiter.usageFor('t', 's1').callsInWindow, 1);
      expect(limiter.usageFor('t', 's1').callsInSession, 3);
    });

    test('session counters are isolated per tool and per session', () {
      final budget = ToolBudget(maxCallsPerSession: 1);
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 'a',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 'a',
          sessionId: 's2',
          argumentBytes: 0,
        ),
        isNull,
      );
      expect(
        limiter
            .beginExecution(
              budget: budget,
              tool: 'a',
              sessionId: 's1',
              argumentBytes: 0,
            )
            ?.limit,
        ToolBudgetLimit.callsPerSession,
      );
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 'b',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
    });

    test('concurrency is reserved and released', () {
      final budget = ToolBudget(maxConcurrentCalls: 1);
      expect(
        limiter.tryAcquire(
          budget: budget,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
      expect(
        limiter
            .tryAcquire(
              budget: budget,
              tool: 't',
              sessionId: 's1',
              argumentBytes: 0,
            )
            ?.limit,
        ToolBudgetLimit.concurrency,
      );
      expect(limiter.usageFor('t', 's1').activeCalls, 1);
      limiter.releaseConcurrency('t');
      expect(limiter.usageFor('t', 's1').activeCalls, 0);
      expect(
        limiter.tryAcquire(
          budget: budget,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 0,
        ),
        isNull,
      );
    });

    test('duration and volume totals are charged per execution', () {
      final budget = ToolBudget(maxDurationMs: 100, maxVolumeBytes: 20);
      expect(
        limiter.beginExecution(
          budget: budget,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 4,
        ),
        isNull,
      );
      final volume = limiter.endExecution(
        budget: budget,
        tool: 't',
        sessionId: 's1',
        durationMs: 100,
        resultBytes: 30,
      );
      expect(volume?.limit, ToolBudgetLimit.volume);

      final usage = limiter.usageFor('t', 's1');
      expect(usage.durationMs, 100);
      expect(usage.volumeBytes, 34);

      expect(
        limiter
            .beginExecution(
              budget: budget,
              tool: 't',
              sessionId: 's1',
              argumentBytes: 0,
            )
            ?.limit,
        ToolBudgetLimit.duration,
      );
    });

    test('argument volume overflow is refused before execution', () {
      final budget = ToolBudget(maxVolumeBytes: 10);
      expect(
        limiter
            .beginExecution(
              budget: budget,
              tool: 't',
              sessionId: 's1',
              argumentBytes: 11,
            )
            ?.limit,
        ToolBudgetLimit.volume,
      );
      expect(limiter.usageFor('t', 's1').volumeBytes, 0);
      expect(limiter.usageFor('t', 's1').callsInSession, 0);
    });

    test('releaseSession drops only that session counters', () {
      final budget = ToolBudget(maxCallsPerSession: 2);
      limiter.beginExecution(
        budget: budget,
        tool: 't',
        sessionId: 's1',
        argumentBytes: 1,
      );
      limiter.beginExecution(
        budget: budget,
        tool: 't',
        sessionId: 's2',
        argumentBytes: 1,
      );

      limiter.releaseSession('s1');
      expect(limiter.usageFor('t', 's1').callsInSession, 0);
      expect(limiter.usageFor('t', 's2').callsInSession, 1);
      expect(limiter.usageFor('t', 's1').callsInWindow, 2);
    });

    test('an unlimited budget records usage without refusing', () {
      expect(
        limiter.beginExecution(
          budget: ToolBudget.unlimited,
          tool: 't',
          sessionId: 's1',
          argumentBytes: 1000,
        ),
        isNull,
      );
      expect(
        limiter.endExecution(
          budget: ToolBudget.unlimited,
          tool: 't',
          sessionId: 's1',
          durationMs: 5000,
          resultBytes: 5000,
        ),
        isNull,
      );
      expect(limiter.usageFor('t', 's1').callsInSession, 1);
    });
  });

  test('MapToolBudgetResolver prefers per-tool entries over the fallback', () {
    final fallback = ToolBudget(maxCallsPerMinute: 1);
    final resolver = MapToolBudgetResolver(
      budgets: <String, ToolBudget>{
        'specific': ToolBudget(maxCallsPerMinute: 2),
      },
      fallback: fallback,
    );
    expect(resolver.budgetFor('specific')!.maxCallsPerMinute, 2);
    expect(resolver.budgetFor('other'), same(fallback));
  });
}
