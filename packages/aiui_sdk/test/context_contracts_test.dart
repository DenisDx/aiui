import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

void main() {
  group('CodexSpec SPEC 8 fields (H3-02)', () {
    test('carries every codex field and copyWith replaces selected ones', () {
      const codex = CodexSpec(
        id: 'assistant',
        systemInstructions: 'be helpful',
        version: '2',
        role: 'assistant',
        responseStyle: 'concise',
        languagePolicy: 'follow_user',
        toolPolicyRef: 'tools.default',
        contextPolicyRef: 'context.continuous',
        kind: CodexKind.analysis,
      );

      expect(codex.id, 'assistant');
      expect(codex.systemInstructions, 'be helpful');
      expect(codex.version, '2');
      expect(codex.role, 'assistant');
      expect(codex.responseStyle, 'concise');
      expect(codex.languagePolicy, 'follow_user');
      expect(codex.toolPolicyRef, 'tools.default');
      expect(codex.contextPolicyRef, 'context.continuous');
      expect(codex.kind, CodexKind.analysis);

      final changed = codex.copyWith(
        systemInstructions: 'new',
        toolPolicyRef: null,
        kind: CodexKind.assistant,
      );
      expect(changed.id, codex.id);
      expect(changed.systemInstructions, 'new');
      expect(changed.toolPolicyRef, isNull);
      expect(changed.contextPolicyRef, 'context.continuous');
      expect(changed.kind, CodexKind.assistant);
      expect(changed.version, '2');
    });

    test('kind spellings match the specification', () {
      expect(CodexKind.assistant.wireName, 'assistant_codex');
      expect(CodexKind.analysis.wireName, 'analysis_codex');
      expect(CodexKind.assistantCodex, CodexKind.assistant);
      expect(CodexKind.analysisCodex, CodexKind.analysis);
    });
  });

  group('context contracts', () {
    test('modes use the specification wire names', () {
      expect(ContextMode.turnBased.wireName, 'turn_based');
      expect(ContextMode.speculative.wireName, 'speculative');
      expect(ContextMode.continuousSession.wireName, 'continuous_session');
    });

    test('ContextInput and ContextResult expose separate model parts', () {
      const notification = ContextTaskNotification(
        taskId: 'task_1',
        tool: 'job',
        state: 'complete',
        epoch: 0,
        createdAt: 1,
        updatedAt: 2,
        result: 'ok',
      );
      final input = ContextInput(
        codex: const CodexSpec(id: 'c', systemInstructions: 's'),
        tools: const <ToolSpec>[ToolSpec(name: 't', description: 'd')],
        memory: const <Object>['memo'],
        notifications: const <ContextTaskNotification>[notification],
        sessionId: 's1',
        epoch: 3,
        mode: ContextMode.continuousSession,
      );

      expect(input.sessionId, 's1');
      expect(input.epoch, 3);
      expect(input.mode, ContextMode.continuousSession);
      expect(input.notifications.single.taskId, 'task_1');
      expect(input.notifications.single.isError, isFalse);

      final result = ContextResult(
        system: 'system',
        systemInstructions: 'instructions',
        tools: input.tools,
        memory: input.memory,
        notifications: input.notifications,
        userTranscript: 'hello',
        audioContext: 'audio',
        mode: ContextMode.turnBased,
      );
      expect(result.system, 'system');
      expect(result.systemInstructions, 'instructions');
      expect(result.userTranscript, 'hello');
      expect(result.audioContext, 'audio');
      expect(result.mode, ContextMode.turnBased);

      final cleared = result.copyWith(userTranscript: null, audioContext: null);
      expect(cleared.userTranscript, isNull);
      expect(cleared.audioContext, isNull);
      expect(cleared.systemInstructions, 'instructions');
      expect(cleared.notifications.single.taskId, 'task_1');
    });

    test('ContextResult carries the selected codex (C5-01)', () {
      const codex = CodexSpec(
        id: 'assistant',
        systemInstructions: 'instructions',
        version: '3',
        role: 'assistant',
        responseStyle: 'concise',
        languagePolicy: 'follow_user',
        toolPolicyRef: 'tools.default',
        contextPolicyRef: 'context.continuous',
        kind: CodexKind.assistant,
      );
      final result = ContextResult(
        system: 'system',
        systemInstructions: 'instructions',
        selectedCodex: codex,
      );

      expect(result.selectedCodex, same(codex));
      expect(result.selectedCodex!.role, 'assistant');
      expect(result.selectedCodex!.responseStyle, 'concise');
      expect(result.selectedCodex!.languagePolicy, 'follow_user');
      expect(result.selectedCodex!.toolPolicyRef, 'tools.default');
      expect(result.selectedCodex!.contextPolicyRef, 'context.continuous');
      expect(result.selectedCodex!.kind, CodexKind.assistant);

      final changed = result.copyWith(system: 'changed');
      expect(changed.selectedCodex, same(codex));
      expect(changed.copyWith(selectedCodex: null).selectedCodex, isNull);
    });
  });

  group('session-scoped standard services', () {
    test('a session factory receives its scope and is cached per session', () {
      final registry = AiuiRegistryImpl(logChains: false);
      final created = <String>[];
      registry.registerStandardSessionService<String>((session) {
        created.add(session.sid);
        return 'builder:${session.sid}';
      });
      registry.freeze();

      final first = AiuiSessionScope('s1');
      final second = AiuiSessionScope('s2');
      expect(registry.services.get<String>(session: first), 'builder:s1');
      expect(registry.services.get<String>(session: first), 'builder:s1');
      expect(registry.services.get<String>(session: second), 'builder:s2');
      expect(created, <String>['s1', 's2']);

      first.dispose();
      expect(
        () => registry.services.get<String>(session: first),
        throwsA(isA<StateError>()),
      );
    });

    test('an override wraps the session standard object (PLG-06)', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerStandardSessionService<String>((session) => session.sid);
      registry.overrideService<String>((base) => 'plugin($base)');
      registry.freeze();

      expect(
        registry.services.get<String>(session: AiuiSessionScope('s1')),
        'plugin(s1)',
      );
    });
  });
}
