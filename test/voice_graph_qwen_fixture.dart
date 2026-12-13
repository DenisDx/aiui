/// The direct-Qwen voice graph used by tests that need a local model node.
///
/// The shipped default is now the server-full graph; these tests exercise the
/// Qwen WebSocket path, so they provide the previous local graph inline.
library;

const String directQwenVoiceGraphJson5 = '''
{
  nodes: {
    sound_device: {
      outputs: ["qwen_live_sound_llm"],
    },
    qwen_live_sound_llm: {
      outputs: ["sound_device", "screen_chat", "tool_caller1"],
    },
    screen_chat: {
      outputs: ["qwen_live_sound_llm", "context_builder"],
    },
    context_builder: {
      outputs: ["qwen_live_sound_llm"],
    },
    tool_caller1: {
      type: "tool_caller",
      outputs: ["context_builder"],
    },
  },
}
''';
