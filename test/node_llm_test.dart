/// Tests of the `NodeLLM` model-wrapper base (spec_graph §4.7).
library;

import 'package:aiui/nodes/node_aiui_graph.dart';
import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui/nodes/node_llm.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

NodeQwenLiveSoundLLM _qwen() => NodeQwenLiveSoundLLM(
  id: 'qwen_live_sound_llm',
  config: QwenConfig(workspaceId: 'ws-123'),
  secrets: MapSecretsProvider(),
  contextProvider: (_) async => const QwenInitialContextSnapshot(),
);

void _expectTextAndAudio(NodeLLM llm) {
  expect(llm.acceptedMedia, <NodeLLMMedia>{
    NodeLLMMedia.text,
    NodeLLMMedia.audio,
  });
  expect(llm.accepts(NodeLLMMedia.text), isTrue);
  expect(llm.accepts(NodeLLMMedia.audio), isTrue);
  expect(llm.accepts(NodeLLMMedia.image), isFalse);
}

void main() {
  test('the direct Qwen wrapper is a NodeLLM accepting text and audio', () {
    final node = _qwen();
    expect(node, isA<NodeLLM>());
    expect(node, isA<HostedNode>());
    _expectTextAndAudio(node);
  });

  test('the aiui server wrapper is a NodeLLM accepting text and audio', () {
    final node = NodeAIUILiveSoundLLM(id: 'aiui_live_sound_llm');
    expect(node, isA<NodeLLM>());
    expect(node, isA<HostedNode>());
    _expectTextAndAudio(node);
  });

  test('acceptedMedia is read-only', () {
    final node = NodeAIUILiveSoundLLM(id: 'aiui_live_sound_llm');
    expect(
      () => node.acceptedMedia.add(NodeLLMMedia.image),
      throwsUnsupportedError,
    );
  });

  test('aiui_graph is a plain Node, not a model wrapper', () {
    final node = NodeAIUIGraph(id: 'aiui_graph');
    expect(node, isA<Node>());
    expect(node, isNot(isA<NodeLLM>()));
  });

  test('the aiui wrapper returns the base codex and no client tools', () {
    final node = NodeAIUILiveSoundLLM(id: 'aiui_live_sound_llm');
    const codex = CodexSpec(id: 'base', systemInstructions: 'Base');
    final context = NodeLLMContext(
      baseCodex: codex,
      availableTools: const <ToolSpec>[
        ToolSpec(name: 'web_search', description: 'Search'),
      ],
    );
    expect(node.buildCodex(context), same(codex));
    expect(node.buildTools(context), isEmpty);
  });
}
