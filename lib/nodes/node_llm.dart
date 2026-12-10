/// The `NodeLLM` base of model-wrapper nodes (spec_graph §4.7).
///
/// The rest of the graph, especially `context_builder`, talks to a model only
/// through this interface and never through model-specific knowledge, so a new
/// model type adds a wrapper subclass without changing the builder or router.
///
/// Only the capability queries are in place so far. The self-description
/// methods (`buildCodex`/`buildTools`) are a later Phase-4 step; the interface
/// in §4.7 is still a draft.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Media kinds a model wrapper can consume as input.
enum NodeLLMMedia {
  /// Typed text.
  text,

  /// Microphone or recorded audio.
  audio,

  /// Still images or video frames.
  image,
}

/// Base of every model-wrapper node (spec_graph §4.0, §4.7).
///
/// A model wrapper extends [Node] and describes itself: the wrapper answers
/// what it accepts instead of the graph enumerating model types.
abstract interface class NodeLLM implements Node {
  /// Media kinds the wrapped model accepts as input.
  Set<NodeLLMMedia> get acceptedMedia;

  /// Whether the wrapped model accepts [kind] as input.
  ///
  /// Convenience for `acceptedMedia.contains(kind)` ("can you accept an
  /// image?").
  bool accepts(NodeLLMMedia kind);
}
