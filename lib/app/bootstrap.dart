/// Application bootstrap: assemble build-time plugins and run their lifecycle
/// (SPEC 11.2, 11.3).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Widget;

import '../audio/platform_audio_backend.dart';
import '../audio/platform_audio_backend_factory.dart';
import '../audio/platform_audio_backend_stub.dart'
    show UnavailablePlatformAudioBackend;
import '../auth/account_session.dart';
import '../auth/auth_client.dart';
import '../auth/recovery_key_store.dart';
import '../diarization/speaker_recognizer.dart';
import '../diarization/speaker_embedding_service.dart';
import '../diarization/speaker_voice_embeddings.dart';
import '../generated/plugins.g.dart';
import '../nodes/aiui/aiui_ws_transport.dart';
import '../nodes/node_aiui_live_sound_llm.dart';
import '../nodes/node_context_builder.dart';
import '../nodes/node_screen_chat.dart';
import '../nodes/node_sound_device.dart';
import '../nodes/node_aiui_graph.dart';
import '../nodes/node_tool_caller.dart';
import '../nodes/qwen/qwen_adapter.dart';
import '../nodes/qwen/qwen_config.dart';
import '../nodes/qwen/qwen_initial_context.dart';
import '../nodes/qwen/qwen_ws_transport.dart';
import '../nodes/node_qwen_live_sound_llm.dart';
import '../presentation/chat_backend.dart';
import '../presentation/panel_model.dart';
import '../presentation/settings_page.dart';
import '../presentation/theme/aiui_builtin_themes.dart';
import '../presentation/theme/aiui_theme_provider.dart';
import '../server/aiui_server_client.dart';
import '../server/mcp_status_controller.dart';
import '../server/server_models.dart' show AiuiServerException;
import '../server/server_config_sync.dart';
import '../server/server_stats_controller.dart';
import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';
import '../settings/app_config_tools.dart';
import '../settings/config_sync_state.dart';
import '../settings/config_sync_store.dart';
import '../settings/debug_config.dart';
import '../settings/settings_file_picker.dart';
import '../storage/memory_store_factory.dart';
import '../storage/task_store_factory.dart';
import '../tools/builtin_tools.dart';
import '../tools/http_client.dart';
import '../tools/mcp/mcp.dart';
import '../tools/platform_capabilities.dart';
import '../tools/platform_origin.dart';
import '../tools/platform_timezone.dart';
import '../tools/secrets.dart';
import 'server_graph.dart';

/// Asset path of the shipped Stage 1 voice graph (SPEC §6.2).
const String voiceGraphAssetPath = 'assets/voice_graph.json5';

/// The production voice graph handle exposed to the shell.
///
/// It is non-null only when the shipped graph loaded, its validation passed and
/// the standard [RouterImpl] created the expected node instances. The shell uses
/// it to drive a real dialog; otherwise it keeps the prepared demo (SPEC §13).
final class AiuiVoiceGraph {
  /// Creates the graph handle.
  const AiuiVoiceGraph({
    required this.router,
    required this.sound,
    required this.chat,
    this.model,
    this.contextBuilder,
    this.toolCaller,
    this.aiuiGraph,
  });

  /// The final application-scope router (possibly plugin-wrapped).
  final Router router;

  /// The `sound_device` node (microphone/playback).
  final NodeSoundDevice sound;

  /// The `screen_chat` node (transcript/display and typed commands).
  final NodeScreenChat chat;

  /// The `qwen_live_sound_llm` node, when the registered factory created the standard one.
  final NodeQwenLiveSoundLLM? model;

  /// The `context_builder` node, when the registered factory created it.
  final NodeContextBuilder? contextBuilder;

  /// The `tool_caller` node, when the registered factory created it.
  final NodeToolCaller? toolCaller;

  /// The `aiui_graph` node (the whole server graph), when the graph has one.
  ///
  /// The shell's hang-up/reconnect/dispose controls own its `/ws/v1/graph`
  /// connection.
  final NodeAIUIGraph? aiuiGraph;
}

/// Node instances captured while the standard router builds the voice graph.
final class _BuiltVoiceNodes {
  const _BuiltVoiceNodes({
    required this.sound,
    required this.chat,
    required this.model,
    required this.contextBuilder,
    required this.toolCaller,
    required this.aiuiGraph,
  });

  final NodeSoundDevice sound;
  final NodeScreenChat chat;
  final NodeQwenLiveSoundLLM? model;
  final NodeContextBuilder? contextBuilder;
  final NodeToolCaller? toolCaller;
  final NodeAIUIGraph? aiuiGraph;
}

/// Builds the voice graph from the current application configuration.
///
/// One instance is shared by the startup load and every settings-driven
/// rebuild, so the source selection, validation, `RouterImpl` construction and
/// node capture exist once. [loadGraph] is safe before the registry freezes;
/// [build] requires the frozen registry because it resolves the registered node
/// factories and the tool runtime.
final class VoiceGraphBuilder {
  /// Creates a builder over the application registry and configuration.
  VoiceGraphBuilder({
    required this.registry,
    required this.appConfig,
    required this.secrets,
    required this.qwenConfig,
    this.voiceGraphJson5,
    this.diagnostics,
    this.onBuilt,
  });

  /// The application registry (frozen when [build] runs).
  final AiuiRegistryImpl registry;

  /// The single main configuration; `nodes` and the Qwen provider are read at
  /// build time, so a Settings edit applies to the next rebuild.
  final AppConfigRuntime appConfig;

  /// Secret source used by the Qwen node-kind probe during validation.
  final SecretsProvider secrets;

  /// Current Qwen configuration, or `null` when the provider is disabled.
  final QwenConfig? Function() qwenConfig;

  /// Test/embedding fallback graph source; the bundled asset when `null`.
  final String? voiceGraphJson5;

  /// Diagnostic sink for load and build failures.
  final RouterDiagnosticSink? diagnostics;

  /// Called with the graph produced by [build] (`null` on failure).
  ///
  /// Bootstrap uses it to keep the application-boundary router resolution in
  /// step with a rebuild; the startup path sets its router after the freeze.
  final void Function(AiuiVoiceGraph? voice)? onBuilt;

  Graph? _graph;
  _BuiltVoiceNodes? _nodes;
  Router? _router;
  String? _builtSignature;

  /// The graph the current nodes were built over (descriptor lookup).
  Graph? get graph => _graph;

  /// The `context_builder` node of the current build, if any.
  NodeContextBuilder? get contextBuilder => _nodes?.contextBuilder;

  /// The router produced by the last [buildRouter], if any.
  Router? get router => _router;

  /// The configuration signature of the last build attempt.
  String? get builtSignature => _builtSignature;

  /// Whether the graph-relevant configuration changed since the last attempt.
  bool get configChanged => _builtSignature != configSignature();

  /// A stable signature of the settings the graph is built from.
  ///
  /// It covers the authored `nodes` branch and every Qwen provider field that
  /// changes the model node or its connection, so unrelated Settings edits do
  /// not close a live session.
  String configSignature() {
    final qwen = appConfig.values.qwen;
    final debugOrigin = appConfig.options.debugFeaturesEnabled
        ? parseDebugServerOrigin(appConfig.values.debugServerBaseUrl)
        : null;
    return jsonEncode(<String, Object?>{
      'nodes': appConfig.nodes,
      // The sound node reads the selected device ids at build time, so a
      // changed device must rebuild the graph.
      'audio': <String, Object?>{
        'capture_device_id': appConfig.values.audioCaptureDeviceId,
        'playback_device_id': appConfig.values.audioPlaybackDeviceId,
      },
      'qwen': <String, Object?>{
        'enabled': qwen.enabled,
        'workspace_id': qwen.workspaceId,
        'region': qwen.region,
        'model': qwen.model,
        'base_url': qwen.baseUrl,
        'voice': qwen.voice,
        'conversation_termination_delay': qwen.conversationTerminationDelay,
      },
      // A debug server address replaces the Qwen proxy origin of the model
      // node, so a change must reach a rebuilt node.
      'proxy_origin': debugOrigin?.toString(),
      // The sound node reads diarization enablement, tuning and voices when it
      // is built.
      'diarization': appConfig.values.diarization,
    });
  }

  /// Loads and validates the graph for the current configuration.
  ///
  /// The source is the authored `nodes` branch when the document declares one
  /// (spec_graph §7); an authored server graph (an enabled `aiui_graph` node)
  /// selects the fixed client-side thin-client graph instead, because the
  /// server's `nodes` describes the server's internal graph and is opaque to
  /// the client; an empty or absent branch falls back to the bundled graph
  /// asset (the server-full default). Records the configuration
  /// signature of the attempt even when no graph is produced, so an unchanged
  /// configuration is not retried.
  Future<Graph?> loadGraph() async {
    _builtSignature = configSignature();
    final qwen = qwenConfig();
    final kinds = _voiceGraphKindDescriptors(
      qwenConfig: qwen,
      secrets: secrets,
    );
    final configNodes = appConfig.nodes;
    String? source;
    var origin = '<config nodes>';
    if (isServerGraphMode(configNodes)) {
      // The client's own graph, not the server's: the authored `nodes` branch
      // would leave out `sound_device`/`screen_chat`, so no microphone audio
      // would reach `/ws/v1/graph`.
      source = _configNodesSource(serverThinClientGraphNodes);
      origin = '<server thin-client graph>';
    } else if (configNodes.isNotEmpty) {
      // The graph document is the same `{nodes: {...}}` shape the loader
      // expects; type-specific node fields are ignored by the loader. A
      // malformed branch (bad node entry, unknown type/output) is reported by
      // the loader below and leaves the graph unbuilt.
      try {
        source = _configNodesSource(configNodes);
      } on Object catch (error) {
        diagnostics?.onDiagnostic(
          RouterDiagnostic(
            level: RouterDiagnosticLevel.error,
            code: 'voice_graph_invalid',
            message:
                'the configured nodes graph could not be encoded '
                '(${error.runtimeType}); the production voice router was not '
                'built',
          ),
        );
      }
    } else {
      // The bundled default is the server-full graph, which needs no local
      // Qwen provider, so it is read for any absent `nodes` branch.
      try {
        source = await _readVoiceGraphSource(voiceGraphJson5);
        origin = voiceGraphJson5 == null
            ? voiceGraphAssetPath
            : '<injected voice graph>';
      } on Object catch (error) {
        // No application asset bundle is available (for example a headless unit
        // test without a Flutter binding). The shell keeps the prepared demo;
        // the failure stays visible as a diagnostic instead of pretending the
        // voice route exists.
        diagnostics?.onDiagnostic(
          RouterDiagnostic(
            level: RouterDiagnosticLevel.error,
            code: 'voice_graph_unavailable',
            message:
                'the voice graph could not be read (${error.runtimeType}); the '
                'production voice router was not built',
          ),
        );
      }
    }
    if (source == null) return null;
    final loaded = loadGraphFromJson5(source, kinds: kinds, origin: origin);
    _reportVoiceGraphIssues(loaded.report, diagnostics);
    if (loaded.graph != null && loaded.report.isValid) return loaded.graph;
    diagnostics?.onDiagnostic(
      RouterDiagnostic(
        level: RouterDiagnosticLevel.error,
        code: 'voice_graph_invalid',
        message:
            'the voice graph is invalid; the production voice router was '
            'not built and the shell keeps the prepared demo',
      ),
    );
    return null;
  }

  /// Builds a standard [RouterImpl] over [graph] and captures its nodes.
  ///
  /// Requires a frozen registry: the registered node factories resolve their
  /// services here. Throws when the graph and the registry are inconsistent;
  /// nodes created before the failure are disposed best effort.
  Router buildRouter(Graph graph) {
    final nodesByKind = <String, Node>{};
    try {
      final built = RouterImpl(
        graph: graph,
        nodeProvider: (nodeId) {
          final spec = graph.node(nodeId);
          if (spec == null) {
            throw StateError('the voice graph has no node "$nodeId"');
          }
          final factory = registry.nodeFactory(spec.type);
          if (factory == null) {
            throw StateError(
              'no node factory is registered for type "${spec.type}"',
            );
          }
          final node = factory(nodeId);
          nodesByKind[spec.type] = node;
          return node;
        },
      );
      final sound = nodesByKind['sound_device'];
      final chat = nodesByKind['screen_chat'];
      final model = nodesByKind['qwen_live_sound_llm'];
      final contextBuilder = nodesByKind['context_builder'];
      final toolCaller = nodesByKind['tool_caller'];
      final aiuiGraph = nodesByKind['aiui_graph'];
      _graph = graph;
      _router = built;
      _nodes = sound is NodeSoundDevice && chat is NodeScreenChat
          ? _BuiltVoiceNodes(
              sound: sound,
              chat: chat,
              model: model is NodeQwenLiveSoundLLM ? model : null,
              contextBuilder: contextBuilder is NodeContextBuilder
                  ? contextBuilder
                  : null,
              toolCaller: toolCaller is NodeToolCaller ? toolCaller : null,
              aiuiGraph: aiuiGraph is NodeAIUIGraph ? aiuiGraph : null,
            )
          : null;
      return built;
    } on Object {
      unawaited(_disposeNodesBestEffort(nodesByKind.values));
      _graph = null;
      _nodes = null;
      _router = null;
      rethrow;
    }
  }

  /// The shell handle over [router] and the last captured nodes.
  ///
  /// `null` when the graph has no `sound_device`/`screen_chat` nodes: the shell
  /// then keeps the non-voice workspace.
  AiuiVoiceGraph? graphFor(Router router) {
    final nodes = _nodes;
    if (nodes == null) return null;
    return AiuiVoiceGraph(
      router: router,
      sound: nodes.sound,
      chat: nodes.chat,
      model: nodes.model,
      contextBuilder: nodes.contextBuilder,
      toolCaller: nodes.toolCaller,
      aiuiGraph: nodes.aiuiGraph,
    );
  }

  /// Loads and builds a fresh graph and attaches the frozen services.
  ///
  /// Used by the settings-driven rebuild. A load or build failure is reported
  /// through [diagnostics] and yields `null` instead of throwing; the shell
  /// falls back to the non-voice workspace.
  Future<AiuiVoiceGraph?> build() async {
    Graph? loaded;
    try {
      loaded = await loadGraph();
    } on Object catch (error) {
      _reportBuildFailure(error);
      return null;
    }
    if (loaded == null) {
      _clearBuild();
      onBuilt?.call(null);
      return null;
    }
    try {
      final router = buildRouter(loaded);
      if (router is ComposableRouter) {
        final composable = router as ComposableRouter;
        composable.attachServices(registry.services);
        composable.attachToolRuntime(registry.services.get<ToolRuntime>());
      }
      final voice = graphFor(router);
      onBuilt?.call(voice);
      return voice;
    } on Object catch (error) {
      _reportBuildFailure(error);
      return null;
    }
  }

  void _clearBuild() {
    _graph = null;
    _nodes = null;
    _router = null;
  }

  void _reportBuildFailure(Object error) {
    _builtSignature = configSignature();
    _clearBuild();
    onBuilt?.call(null);
    diagnostics?.onDiagnostic(
      RouterDiagnostic(
        level: RouterDiagnosticLevel.error,
        code: 'voice_graph_build_failed',
        message:
            'the voice graph could not be rebuilt (${error.runtimeType}); the '
            'shell keeps the non-voice workspace',
      ),
    );
  }
}

/// Disposes nodes created by a failed graph build.
///
/// Best effort: every node is attempted and a failure never hides the build
/// error the caller is already handling.
Future<void> _disposeNodesBestEffort(Iterable<Node> nodes) async {
  for (final node in nodes) {
    try {
      if (node is NodeQwenLiveSoundLLM) {
        await node.dispose();
      } else if (node is NodeAIUIGraph) {
        await node.dispose();
      } else if (node is NodeSoundDevice) {
        await node.dispose();
      } else if (node is NodeToolCaller) {
        node.dispose();
      } else if (node is NodeScreenChat) {
        node.dispose();
      }
    } on Object {
      // Best-effort cleanup; the build failure is the useful report.
    }
  }
}

/// The assembled application runtime.
///
/// It owns the registry, the plugin host, the final Router (when one is
/// configured), the resolved task/memory stores, the tool runtime and the MCP
/// provider so the shell can dispose them on shutdown. Feature services are
/// added to the registry by later steps.
final class AiuiRuntime {
  /// Creates a runtime from an already started assembly.
  AiuiRuntime({
    required this.registry,
    required this.host,
    required this.context,
    required this.taskStore,
    required this.memoryStore,
    required this.mcpProvider,
    required this.toolRuntime,
    required this.appConfig,
    required this.configFilePicker,
    required this.secrets,
    required this.serverOrigin,
    required this.httpClient,
    required this.recoveryKeyStore,
    required this.configSyncStore,
    required this.configSyncState,
    this.accountSession,
    this.serverStats,
    this.serverConfigSync,
    this.mcpStatus,
    this.chatFilePicker,
    this.multiFilePicker,
    Router? router,
    AiuiVoiceGraph? voiceGraph,
    VoiceGraphBuilder? voiceGraphBuilder,
    AiuiPanelRegistry? panelRegistry,
    this.storageTimeout = const Duration(seconds: 10),
    this.shutdownDrainTimeout = const Duration(seconds: 2),
  }) : assert(
         voiceGraph == null ||
             router == null ||
             identical(router, voiceGraph.router),
         'the router and the voice graph must describe the same router',
       ),
       _detachedRouter = voiceGraph == null ? router : null,
       // The parameter name cannot be private, so it cannot be an initializing
       // formal for the private field.
       // ignore: prefer_initializing_formals
       _voiceGraphBuilder = voiceGraphBuilder,
       _voiceGraph = ValueNotifier<AiuiVoiceGraph?>(voiceGraph),
       panelRegistry = panelRegistry ?? AiuiPanelRegistry();

  /// The application registry.
  final AiuiRegistryImpl registry;

  /// The plugin lifecycle runner.
  final AiuiPluginHost host;

  /// Read-only context given to plugins at start.
  final AiuiContext context;

  final ValueNotifier<AiuiVoiceGraph?> _voiceGraph;

  /// The bootstrap Router that has no voice graph (an injected router).
  final Router? _detachedRouter;

  /// Rebuilds the graph from the current configuration, or `null` when the
  /// standard graph path is not active (an injected or plugin-owned Router).
  final VoiceGraphBuilder? _voiceGraphBuilder;

  /// The live voice graph, or `null` for the non-voice workspace.
  ///
  /// Replaced atomically by [rebuildVoiceGraph]; the shell reads the current
  /// value and listens through [voiceGraphListenable].
  AiuiVoiceGraph? get voiceGraph => _voiceGraph.value;

  /// Notifies listeners when [voiceGraph] is swapped.
  ValueListenable<AiuiVoiceGraph?> get voiceGraphListenable => _voiceGraph;

  /// The platform audio backend shared with the voice graph.
  ///
  /// Returns the graph's sound-device backend when a voice graph exists, or
  /// resolves the registered platform backend lazily (for example for the
  /// speaker-recognition screen when no voice graph is active).
  PlatformAudioBackend get audioBackend =>
      _voiceGraph.value?.sound.backend ??
      registry.services.get<PlatformAudioBackend>();

  SpeakerEmbeddingService? _speakerEmbeddingService;

  /// Returns the shared speaker-embedding service, creating and initializing it
  /// on first use.
  ///
  /// The screen calls this only when a sample is actually recorded, so the
  /// CAM++ model is not loaded at startup. The service is disposed by
  /// [dispose].
  Future<SpeakerEmbeddingService> ensureSpeakerEmbeddingService() async {
    final service = _speakerEmbeddingService ??= SpeakerEmbeddingService();
    await service.initialize();
    return service;
  }

  /// Builds a bearer client for the universal `/api/v1/assets` store, or
  /// `null` when no server origin or active account token is available.
  ///
  /// The origin follows the bootstrap precedence: debug `server_base_url`
  /// (debug builds only), configured `server.endpoint`, then the Web load
  /// origin. A new client is created per call so a Settings address edit or a
  /// later sign-in applies without restarting.
  AiuiServerClient? get assetsClient {
    final values = appConfig.values;
    final debugOrigin = appConfig.options.debugFeaturesEnabled
        ? parseDebugServerOrigin(values.debugServerBaseUrl)
        : null;
    final origin =
        debugOrigin ??
        parseServerEndpoint(values.serverEndpoint) ??
        defaultWebOrigin;
    final token = accountSession?.apiToken?.trim();
    if (origin == null || token == null || token.isEmpty) return null;
    try {
      return AiuiServerClient(
        origin: origin,
        apiToken: token,
        httpClient: httpClient,
      );
    } on ArgumentError {
      return null;
    }
  }

  /// The application-scope Router, kept consistent with [voiceGraph].
  ///
  /// A runtime over a voice graph reports that graph's router (the final,
  /// possibly plugin-wrapped one); a runtime with an injected Router and no
  /// graph reports the injected instance. A graph rebuild swaps both together.
  ///
  /// Shutdown closes its open sessions before plugins and stores are torn down
  /// (R5-03, R5-05).
  Router? get router => _voiceGraph.value?.router ?? _detachedRouter;

  /// Host-level panel registrations beyond the built-in workspace panels.
  ///
  /// This is the minimal extension seam for `spec_panel_view.md` §7: a host
  /// (or, later, a plugin lifecycle hook) registers extra panel descriptors
  /// here and the workspace merges them into the same grid, hide/show and
  /// `ui.panels` persistence. Full plugin wiring is a follow-up; the registry
  /// is present and starts empty.
  final AiuiPanelRegistry panelRegistry;

  /// The final (possibly plugin-overridden) task store.
  final TaskStore taskStore;

  /// The final (possibly plugin-overridden) persistent memory store.
  final MemoryStore memoryStore;

  /// MCP tool provider; owns the server sessions created at startup.
  final McpToolProvider mcpProvider;

  /// The tool runtime attached to the router (application-scope service).
  ///
  /// Shutdown drains its active work for the configured bound, marks still
  /// running tasks interrupted and cancels every timer before plugins and the
  /// stores are torn down, so a late result cannot write after the flush.
  final ToolRuntime toolRuntime;

  /// The single main `AppConfig` runtime (SPEC §10).
  ///
  /// It holds the only persistent settings document. The main configuration is
  /// the base and plugin defaults are the update layer; plugin settings live at
  /// `plugins.<id>.settings`, never in a second store.
  final AppConfigRuntime appConfig;

  /// The platform configuration open/save dialog.
  final AppConfigFilePicker configFilePicker;

  /// The resolved secret provider (credential references applied).
  ///
  /// The shell reads it for the debug `AIUI_SERVER_API_TOKEN` fallback when no
  /// account session is active. Secret values are never logged or exported.
  final CredentialRefSecretsProvider secrets;

  /// The resolved server origin, or `null` when no server is configured.
  ///
  /// It is the same origin the Web build uses for the Qwen provider proxy: the
  /// debug `debug.server_base_url`, the configured Qwen proxy origin, or the
  /// Web load origin. Native builds without either have no account server.
  final Uri? serverOrigin;

  /// The shared application HTTP transport (native `dart:io`, Web `fetch`).
  final HttpClientPort httpClient;

  /// The account session controller, or `null` when [serverOrigin] is absent.
  ///
  /// The API token is memory-only; a stored recovery key is restored into this
  /// session at startup and the token is re-obtained with `login()`.
  final AccountSession? accountSession;

  /// The recovery-key document store (its own document, never `AppConfig`).
  final RecoveryKeyStore recoveryKeyStore;

  /// The whole-config sync metadata store (its own document, never
  /// `AppConfig`).
  final ConfigSyncStore configSyncStore;

  /// The whole-config sync state (hash + server `updated_at` comparison).
  final ConfigSyncState configSyncState;

  /// The server account/balance controller for the `server` panel.
  ///
  /// `null` when [serverOrigin] is absent. The shell updates its bearer token
  /// from the account session (falling back to the debug secret).
  final ServerStatsController? serverStats;

  /// The versioned `server_config` sync with `/api/v1/config`.
  ///
  /// `null` when the configuration is unavailable or no server origin exists.
  /// Bootstrap triggers it at startup and on the first authenticated session;
  /// a save path can call [ServerConfigSync.save] (see the settings panel).
  final ServerConfigSync? serverConfigSync;

  /// The MCP source status loader for the workspace panel.
  ///
  /// `null` when no account server origin exists. The panel triggers the
  /// refresh on a voice-session connect and offers a retry on failure.
  final McpStatusController? mcpStatus;

  /// The platform chat attachment dialog, or `null` when unavailable.
  final ChatFilePicker? chatFilePicker;

  /// The platform multi-file/folder dialog, or `null` when unavailable.
  final MultiFilePicker? multiFilePicker;

  /// Deadline for task/memory-store initialization and shutdown flush.
  final Duration storageTimeout;

  /// Bound on the shutdown drain of open sessions and `execute`/`task` work.
  ///
  /// When it expires, still-running task records are marked interrupted and
  /// their late results are ignored; shutdown never waits indefinitely (R5-05).
  final Duration shutdownDrainTimeout;

  /// Rebuilds the voice graph from the current configuration.
  ///
  /// A no-op when the graph-relevant configuration (the authored `nodes` branch
  /// and the Qwen provider fields) did not change since the last build, so
  /// merely visiting Settings never closes a live model session. Otherwise the
  /// current graph's sessions are closed, its nodes are disposed (same set and
  /// best-effort order as [dispose]) and a fresh graph is built by the shared
  /// [VoiceGraphBuilder] and swapped into [voiceGraphListenable] atomically.
  ///
  /// Safe without a current graph (the new one is built) and with an open model
  /// session (node disposal closes it). Never throws: a failed rebuild is
  /// reported by the builder's diagnostics and leaves a `null` graph, so the
  /// shell shows the non-voice workspace instead of a half-disposed one.
  Future<void> rebuildVoiceGraph() async {
    final builder = _voiceGraphBuilder;
    if (builder == null || !builder.configChanged) return;
    final previous = _voiceGraph.value;
    if (previous != null) {
      _closeGraphSessions(previous);
      await _disposeGraphNodes(previous);
    }
    AiuiVoiceGraph? next;
    try {
      next = await builder.build();
    } on Object {
      // builder.build reports the failure; keep the non-voice workspace.
      next = null;
    }
    _voiceGraph.value = next;
  }

  /// Closes every session of [graph]'s router, best effort.
  void _closeGraphSessions(AiuiVoiceGraph graph) {
    final target = graph.router;
    for (final session in List<RouterSession>.of(target.sessions)) {
      try {
        target.closeSession(session.sid);
      } on Object {
        // A session that cannot be closed must not block the graph swap.
      }
    }
  }

  /// Disposes the nodes of [graph] in the shutdown order, best effort.
  ///
  /// Every node is attempted even when an earlier one throws; the graph swap
  /// follows regardless, so a failing node never keeps a half-live graph.
  Future<void> _disposeGraphNodes(AiuiVoiceGraph graph) async {
    try {
      await graph.model?.dispose();
    } on Object {
      // Best effort: see the class contract.
    }
    try {
      await graph.aiuiGraph?.dispose();
    } on Object {
      // Best effort.
    }
    try {
      await graph.sound.dispose();
    } on Object {
      // Best effort.
    }
    try {
      graph.toolCaller?.dispose();
    } on Object {
      // Best effort.
    }
    try {
      graph.chat.dispose();
    } on Object {
      // Best effort.
    }
  }

  Future<void>? _disposeFuture;

  /// Closes sessions and drains work, then disposes plugins, flushes the task
  /// and memory stores, and finally disposes application-scope services.
  ///
  /// Idempotent: repeated calls return the same future. Every step is attempted
  /// even when an earlier one throws; failures are aggregated. Open sessions are
  /// closed first and their `execute`/`task` work is drained for at most
  /// [shutdownDrainTimeout]; a still-running task is then marked interrupted.
  /// Plugin disposers may still write through the stores, so the bounded flush
  /// runs AFTER plugin disposal: writes queued during shutdown are durable
  /// (R4B-05). The flushes are awaited under [storageTimeout]; a hung store
  /// cannot block shutdown indefinitely (step4a-review N4-03).
  Future<void> dispose() => _disposeFuture ??= _disposeOnce();

  Future<void> _disposeOnce() async {
    final errors = <_DisposalFailure>[];
    final stopwatch = Stopwatch()..start();
    final finalRouter = router;
    final sids = <String>[
      if (finalRouter != null)
        for (final session in finalRouter.sessions) session.sid,
    ];
    for (final sid in sids) {
      try {
        finalRouter!.closeSession(sid);
      } catch (error, stackTrace) {
        errors.add(_DisposalFailure(error, stackTrace));
      }
    }
    if (finalRouter != null && sids.isNotEmpty) {
      try {
        await _bounded('drain router sessions', () async {
          for (final sid in sids) {
            await finalRouter.waitForSessionDrain(sid);
          }
        }, shutdownDrainTimeout);
      } on TaskStoreTimeoutException {
        // The bounded drain elapsed; the runtime teardown below proceeds.
      } catch (error, stackTrace) {
        // Any other drain failure is a real disposal error and is reported
        // with the aggregated failures (N5R-04), never silently swallowed.
        errors.add(_DisposalFailure(error, stackTrace));
      }
    }
    // Stop the microphone and close the model node before the (possibly slow)
    // task/memory teardown. Node disposal is a composition-root responsibility:
    // Stage 1 has no router node-disposal hook (F-RESTART).
    final voice = voiceGraph;
    if (voice != null) {
      try {
        await voice.model?.dispose();
      } catch (error, stackTrace) {
        errors.add(_DisposalFailure(error, stackTrace));
      }
      try {
        await voice.aiuiGraph?.dispose();
      } catch (error, stackTrace) {
        errors.add(_DisposalFailure(error, stackTrace));
      }
      try {
        await voice.sound.dispose();
      } catch (error, stackTrace) {
        errors.add(_DisposalFailure(error, stackTrace));
      }
      try {
        voice.toolCaller?.dispose();
      } catch (error, stackTrace) {
        errors.add(_DisposalFailure(error, stackTrace));
      }
      try {
        voice.chat.dispose();
      } catch (error, stackTrace) {
        errors.add(_DisposalFailure(error, stackTrace));
      }
    }
    try {
      final remaining = shutdownDrainTimeout - stopwatch.elapsed;
      // A task interrupted during the bounded drain must not survive into the
      // store flush as a late write; shutdown also cancels its timers.
      await toolRuntime.shutdown(
        drainTimeout: remaining > Duration.zero ? remaining : Duration.zero,
      );
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    // Plugins stop producing writes next; then the stores are flushed while the
    // application services are still resolvable; only then are services closed.
    try {
      await host.disposePlugins();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      await _bounded('flush task store', taskStore.flush, storageTimeout);
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      await _boundedMemory(
        'flush memory store',
        memoryStore.flush,
        storageTimeout,
      );
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      // Close MCP sessions while application services are still resolvable;
      // best effort and bounded so an unresponsive server cannot hang exit.
      await _bounded('close MCP sessions', mcpProvider.dispose, storageTimeout);
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      await appConfig.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      accountSession?.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      serverStats?.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      _speakerEmbeddingService?.dispose();
      _speakerEmbeddingService = null;
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      serverConfigSync?.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      configSyncState.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      mcpStatus?.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      registry.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    try {
      _voiceGraph.dispose();
    } catch (error, stackTrace) {
      errors.add(_DisposalFailure(error, stackTrace));
    }
    if (errors.isEmpty) return;
    final first = errors.first;
    if (errors.length == 1) {
      Error.throwWithStackTrace(first.error, first.stackTrace);
    }
    throw AiuiLifecycleException(
      'runtime disposal reported errors',
      cause: first.error,
      stackTrace: first.stackTrace,
      disposalErrors: <Object>[
        for (final failure in errors.skip(1)) failure.error,
      ],
    );
  }
}

final class _DisposalFailure {
  const _DisposalFailure(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

/// Parses `server.endpoint` into an absolute origin URI.
///
/// The value is the user-facing aiui.services server address; an empty or
/// malformed value returns `null` so the caller falls back to the Web load
/// origin. The accepted syntax and normalization are those of
/// [parseDebugServerOrigin]: only `http://` or `https://`, no path, query or
/// fragment.
Uri? parseServerEndpoint(String? raw) => parseDebugServerOrigin(raw);

/// Registers the build-time plugins, freezes the registry and starts them.
///
/// The generated [registerGeneratedPlugins] supplies the fixed plugin order
/// (SPEC 11.3); [plugins] adds embedding/test plugins in registration order
/// before the generated set. The router is registered as the standard
/// application-scope [Router] service so plugins may replace it during
/// registration. When a Qwen configuration is available, the graph is loaded
/// with [loadGraphFromJson5] against the node kinds' declared ports, and a
/// standard [RouterImpl] over that graph is the base service implementation.
/// The source is the configuration's `nodes` branch ([AppConfigRuntime.nodes])
/// when it declares one (spec_graph §7); an empty or absent branch falls back to
/// the shipped [voiceGraphAssetPath] asset. A caller-injected [router] still
/// wins; a plugin override still wraps or replaces the standard service.
/// Resolving `Router` without a graph or an injected instance fails with a
/// clear [StateError]. An invalid or unreadable graph is reported as an error
/// diagnostic and leaves [AiuiRuntime.voiceGraph] `null`, so the shell keeps
/// the prepared demo instead of pretending to have a voice route.
///
/// [voiceGraphJson5] is a test/embedding seam: when the configuration declares
/// no `nodes`, it replaces the bundled asset as the fallback graph source.
/// Production always uses the configuration or the tracked asset.
///
/// [aiuiGraphTransport] overrides the `/ws/v1/graph` connector the `aiui_graph`
/// node uses (a test/embedding seam); production builds one from the resolved
/// server origin.
///
/// [ToolRegistry] and [TaskStore] are registered as standard app-scope
/// services. The registry resolves plugin/core tool registrations and applies
/// the injected [toolEnabled] state (`tools.<name>.enabled` from the settings
/// layer arrives at SPEC 15 step 8). Without an injected [taskStore] the
/// platform default is created lazily: a file store on native, IndexedDB on
/// Web (SPEC 10.2). The FINAL service is resolved after freeze, so a plugin
/// override wins, and it is initialized before [AiuiPluginHost.startAll] under
/// [storageTimeout]. A failed or hung initialization is propagated and the
/// registry is disposed; startup does not continue with an unusable store
/// (step4a-review N4-03).
///
/// [ToolRuntime] is registered as an application-scope service and attached to
/// the resolved composable router before plugins start, so tool calls execute
/// instead of disappearing. Its per-tool budgets come from `tools.budgets`
/// through [AppConfigToolBudgetResolver] unless [budgetResolver] is injected
/// (SPEC §7.10). On shutdown it is drained and disposed before the plugin
/// disposal and the bounded store flush, so no late result writes into a
/// torn-down store.
///
/// [ContextBuilder] is registered as a SESSION-scope standard service
/// (SPEC 8, 11.7): each router session resolves its own builder through the
/// registry, which builds the initial context once (codex + enabled tools +
/// memory + pending task notifications) and runs the `context.build` hook
/// (PLG-09, A-14). [codexProvider], [memoryEnabled] and [contextMode] are the
/// settings seams; Stage 1 defaults to [DefaultCodexProvider], memory enabled
/// and [ContextMode.continuousSession].
///
/// [MemoryStore] is registered the same way (SPEC 11.7) and is initialized
/// before plugins start. A [PlatformAudioBackend] is registered as a LAZY
/// standard service for the `sound_device` composition seam (step 7b-2): Web
/// resolves the browser backend, other targets an explicit unavailable stub,
/// and [platformAudioBackend] wins when injected. Nothing resolves it at
/// startup, so the shell does not open a microphone. The `qwen_live_sound_llm` node is
/// registered when a Qwen configuration is available; the `aiui_live_sound_llm` thin-pipe
/// stub (SPEC §9.4) is registered unconditionally, with a default transport
/// that reports `aiuisrv_unavailable` on first use because Stage 1 has no
/// server. The `aiui_graph` stub (spec_graph §NodeAIUIGraph) is registered the
/// same way and reports `aiui_graph_unavailable` until the server can execute a
/// whole graph for the client. The built-in tools are
/// registered as core standard tools before freeze, so plugins may replace any
/// of them. Per the approved
/// platform policy (SPEC_.md), the Brave `web_search`/`web_fetch` built-ins are
/// registered on native platforms only; on Web they are absent (no settings, no
/// call-time error) and search/fetch are provided by the same-origin MCP preset
/// in step 4c. `memory_read`/`memory_write` stay on all platforms.
/// [braveToolsEnabled] is the testable platform seam; it defaults to the
/// compile-time platform capability. The Brave key is read through the injected
/// [SecretsProvider] at call time; the default is empty, so a missing key is a
/// clear tool error and never blocks startup.
///
/// Registry hook failures are published as non-fatal `session.error` events
/// through the resolved [Router] service (F-01); without a reachable router
/// they are logged.
Future<AiuiRuntime> bootstrapAiui({
  String? locale,
  Router? router,
  ToolRegistry? toolRegistry,
  TaskStore? taskStore,
  MemoryStore? memoryStore,
  PlatformAudioBackend? platformAudioBackend,
  ToolRuntime? toolRuntime,
  ToolEnabledState? toolEnabled,
  CodexProvider? codexProvider,
  bool memoryEnabled = true,
  ContextMode contextMode = ContextMode.continuousSession,
  HttpClientPort? httpClient,
  HttpClientPort Function()? httpClientFactory,
  RecoveryKeyStore? recoveryKeyStore,
  ConfigSyncStore? configSyncStore,
  SecretsProvider? secrets,
  AppConfigRuntime? appConfig,
  AppConfigBootstrapOptions? appConfigOptions,
  AppConfigFilePicker? configFilePicker,
  ChatFilePicker? chatFilePicker,
  MultiFilePicker? multiFilePicker,
  BuiltinToolsConfig? builtinToolsConfig,
  ToolBudgetResolver? budgetResolver,
  bool? braveToolsEnabled,
  McpConfigProvider? mcpConfig,
  List<McpServerConfig>? mcpServers,
  Uri? webMcpOrigin,
  McpClient Function(McpServerConfig config)? mcpClientFactory,
  QwenConfig? qwenConfig,
  QwenSessionContextProvider? qwenContextProvider,
  QwenRealtimeAdapter? qwenAdapter,
  QwenWsTransportFactory? qwenTransportFactory,
  bool? qwenUseWebProxy,
  String? voiceGraphJson5,
  AiuisrvTransport? aiuiGraphTransport,
  RouterDiagnosticSink? diagnostics,
  List<AiuiPlugin> plugins = const <AiuiPlugin>[],
  Duration storageTimeout = const Duration(seconds: 10),
  Duration shutdownDrainTimeout = const Duration(seconds: 2),
}) async {
  if (storageTimeout <= Duration.zero) {
    throw ArgumentError.value(
      storageTimeout,
      'storageTimeout',
      'the storage-operation timeout must be positive',
    );
  }
  if (shutdownDrainTimeout <= Duration.zero) {
    throw ArgumentError.value(
      shutdownDrainTimeout,
      'shutdownDrainTimeout',
      'the shutdown drain timeout must be positive',
    );
  }
  AiuiRegistryImpl? registryRef;
  // The live router the application-boundary helpers (session context, Qwen
  // context, MCP error bridging) resolve. It follows the voice graph so a
  // rebuild never leaves those helpers on a disposed router.
  Router? activeRouter = router;
  // Assigned when the runtime is constructed; the sound node's recognizer
  // reads it at recognition time to share the runtime's embedding service and
  // assets client without exposing them before construction.
  AiuiRuntime? runtimeRef;
  final errorReporter = RegistryErrorSessionReporter(
    router: () {
      final active = activeRouter;
      if (active != null) return active;
      final current = registryRef;
      if (current != null && current.isFrozen) {
        try {
          return current.services.get<Router>();
        } on StateError {
          // No Router is wired yet; fall back to the injected instance.
        }
      }
      return router;
    },
    diagnostics: diagnostics,
  );
  final registry = AiuiRegistryImpl(errorReporter: errorReporter.call);
  registryRef = registry;
  // Register the build-time plugins BEFORE the main configuration is opened.
  // Their settings contributions (descriptor fragments, defaults and
  // migrations) and registered tool names decide the descriptor and mount
  // layers the document is loaded against (SPEC §10.1, §11.9, R8A-01).
  final host = AiuiPluginHost(registry);
  for (final plugin in plugins) {
    registry.addPlugin(plugin);
  }
  registerGeneratedPlugins(registry);
  host.registerAll();
  // Built-in presets ship with the application (not a plugin), so they are
  // always selectable and are registered before the registry freezes
  // (SPEC §16.3). Plugins may still contribute additional presets.
  for (final preset in await loadBuiltInThemePresets()) {
    registry.registerTheme(preset);
  }
  final pluginContributions = <AppConfigPluginContribution>[];
  for (final registration in registry.settingsBranchRegistrations) {
    final branch = registration.branch;
    if (branch is! SettingsContribution) continue;
    pluginContributions.add(
      AppConfigPluginContribution(
        pluginId: registration.pluginId,
        path: branch.path,
        fragments: <AppConfigPluginFragment>[
          for (final fragment in branch.fragments)
            AppConfigPluginFragment(
              source: fragment.source,
              mount: fragment.mount,
            ),
        ],
        defaults: branch.defaults,
        migrations: <AppConfigPluginMigration>[
          for (final migration in branch.migrations)
            AppConfigPluginMigration(
              fromVersion: migration.fromVersion,
              step: migration.step,
            ),
        ],
      ),
    );
  }
  // The platform HTTP client is created LAZILY on first use. A memory-only
  // build (Web, or an explicit `braveToolsEnabled: false`) and an MCP-less
  // native build therefore never touch the platform backend (N4B-03); the
  // Brave tools and the MCP client share it when they actually send. On a
  // platform without a backend the failure is deferred to send time.
  final baseSecrets = secrets ?? createPlatformSecretsProvider();
  // Open the ONE main AppConfig before services are frozen (SPEC §10). The
  // platform default is an explicit IndexedDB/native-file choice; a host may
  // inject a runtime or in-memory options instead. A failed initial load is
  // reported on the runtime and does not stop the application: defaults stay
  // active and an invalid stored document is never overwritten.
  // F-9: the descriptor's Brave branches and the runtime built-in Brave tools
  // must be one decision. When bootstrap opens the configuration it aligns the
  // descriptor with the same policy it will use for registration; an injected
  // runtime keeps its own descriptor policy (the host has already fixed it).
  final baseOptions =
      appConfigOptions ?? const AppConfigBootstrapOptions.platform();
  final requestedBraveTools = appConfig == null
      ? (braveToolsEnabled ??
            baseOptions.includeBraveTools ??
            braveBuiltinsEnabled)
      : null;
  final settingsOptions =
      (requestedBraveTools == null
              ? baseOptions
              : _withBravePolicy(baseOptions, requestedBraveTools))
          .withPlugins(
            contributions: pluginContributions,
            registeredToolNames: <String>[
              for (final registration in registry.resolvedTools)
                registration.spec.name,
            ],
          );
  final resolvedConfigFilePicker =
      configFilePicker ?? createPlatformAppConfigFilePicker();
  final resolvedChatFilePicker =
      chatFilePicker ?? createPlatformChatFilePicker();
  final resolvedMultiFilePicker =
      multiFilePicker ?? createPlatformMultiFilePicker();
  AppConfigRuntime resolvedAppConfig;
  if (appConfig != null) {
    resolvedAppConfig = appConfig;
  } else {
    try {
      resolvedAppConfig = await AppConfigRuntime.open(
        settingsOptions,
        defaultTimezone: deviceTimezone(),
      );
    } on Object catch (error) {
      resolvedAppConfig = AppConfigRuntime.unavailable(
        options: settingsOptions,
        documentId: appConfigDocumentId,
        descriptorSource: AppConfigSchema.descriptorSource(
          includeBraveTools: settingsOptions.braveToolsIncluded,
          pluginIds: <String>[
            for (final contribution in settingsOptions.pluginContributions)
              contribution.pluginId,
          ],
          toolNames: settingsOptions.toolNames,
        ),
        storageLabel: 'unavailable',
        failureCode: 'settings_bootstrap_error',
        failureMessage:
            'The main configuration could not be opened '
            '(${error.runtimeType}).',
      );
    }
  }
  final settingsValues = resolvedAppConfig.values;
  // Debug-only configuration is read solely when the build (or an injected
  // test option) enables it; a release build never reads raw debug secrets and
  // never redirects the client to a local server (SPEC_.md debug amendments).
  final debugFeaturesEnabled = resolvedAppConfig.options.debugFeaturesEnabled;
  final debugServerOrigin = debugFeaturesEnabled
      ? parseDebugServerOrigin(settingsValues.debugServerBaseUrl)
      : null;
  // In a debug build the config's raw secrets override the process
  // environment and `.env`; they are never written back to the document. The
  // overlay is invisible to every diagnostic (only the count is rendered).
  final debugSecretValues = debugFeaturesEnabled
      ? settingsValues.debugSecrets
      : const <String, String>{};
  final seededSecrets = debugSecretValues.isEmpty
      ? baseSecrets
      : OverlaySecretsProvider(baseSecrets, debugSecretValues);
  // `credential_ref` names in AppConfig map the canonical built-in secret names
  // to the configured references; the values still come from the (seeded)
  // platform source and are never written into the document.
  final resolvedSecrets = CredentialRefSecretsProvider(
    seededSecrets,
    settingsValues.credentialRefs,
  );
  registry.registerStandardService<AppConfigRuntime>(() => resolvedAppConfig);
  // The standard theme provider runs the `ui.theme` hook last (SPEC §16.3); a
  // plugin may replace the service for deeper branding.
  registry.registerStandardService<ThemeProvider>(
    () => AiuiHookThemeProvider(registry),
  );
  registry.registerSettings(resolvedAppConfig.branch);
  // F-2: enforce `plugins.<id>.enabled` at startup. The flag is part of the
  // main configuration, so disabling happens after the document is opened and
  // before the registry freezes. Settings contributions stay collected.
  for (final plugin in registry.plugins) {
    if (!_pluginEnabledInValues(settingsValues, plugin.id)) {
      registry.disablePlugin(plugin.id);
    }
  }
  // The plugin-facing read/write seam of its own settings branch (SPEC §10.1,
  // §11.9). Registered before freeze so a plugin can resolve it in `start`.
  registry.registerStandardService<PluginSettingsAccess>(
    () => _AppConfigPluginSettingsAccess(resolvedAppConfig),
  );
  // The `settings.page` slot (SPEC §11.8/§11.9): the core default renders the
  // generated tree editor, and a plugin override may wrap it. The runtime is
  // passed by the shell so the slot builder does not capture a stale future.
  registry.registerStandardSlot(SlotNames.settingsPage, (context, base) {
    final runtime = context.arguments['appConfig'];
    final picker = context.arguments['filePicker'];
    final dangerZone = context.arguments['dangerZone'];
    return runtime is AppConfigRuntime
        ? SettingsEditorView(
            appConfig: runtime,
            filePicker: picker is AppConfigFilePicker ? picker : null,
            presets: registry.themePresets,
            localizationBundles: registry.localizationBundles,
            footer: dangerZone is Widget ? dangerZone : null,
          )
        : base;
  });
  final effectiveToolEnabled =
      toolEnabled ??
      (resolvedAppConfig.available
          ? toolEnabledStateFrom(settingsValues)
          : null);
  final effectiveBuiltinConfig =
      builtinToolsConfig ?? builtinToolsConfigFrom(settingsValues);
  // Per-tool budgets live in the settings tree; the resolver reads the current
  // effective values at call time, so a settings edit applies to later calls
  // (SPEC §7.10, step 9b).
  final effectiveBudgetResolver =
      budgetResolver ??
      AppConfigToolBudgetResolver(() => resolvedAppConfig.values);
  final effectiveQwenConfig = qwenConfig ?? qwenConfigFrom(settingsValues);
  if (effectiveQwenConfig != null && !effectiveQwenConfig.modelIsVerified) {
    diagnostics?.onDiagnostic(
      RouterDiagnostic(
        level: RouterDiagnosticLevel.warning,
        code: 'qwen_model_unverified',
        message:
            'the configured Qwen frontend model '
            '"${effectiveQwenConfig.model}" is not one of the documented ids; '
            'the provider stays enabled',
      ),
    );
  }
  // Node factories read the CURRENT provider settings, so a Settings edit and
  // the following graph rebuild pick up a new model/workspace without a process
  // restart. Injected test/embedding settings win over the configuration.
  QwenConfig? currentQwenConfig() {
    final base = qwenConfig ?? qwenConfigFrom(resolvedAppConfig.values);
    if (base == null) return null;
    final debugOrigin = debugFeaturesEnabled
        ? parseDebugServerOrigin(resolvedAppConfig.values.debugServerBaseUrl)
        : null;
    final usingDebugOrigin = base.proxyOrigin == null && debugOrigin != null;
    final origin = base.proxyOrigin ?? debugOrigin ?? defaultWebOrigin;
    return origin == null
        ? base
        : base.copyWith(
            proxyOrigin: origin,
            debugLocalServer: base.debugLocalServer || usingDebugOrigin,
          );
  }

  // ONE graph builder serves the startup load and every later rebuild: the
  // source selection, validation, RouterImpl construction and node capture
  // exist in one place. The graph is loaded and validated BEFORE the registry
  // freezes, so the standard Router service can be built from it after freeze
  // (node factories resolve frozen services). The source is the config's
  // `nodes` branch when it declares one (spec_graph §7); an empty or absent
  // branch falls back to the shipped Qwen asset. A configured `nodes` graph is
  // built from the nodes the configuration actually declares, so `server_full`
  // works without a local Qwen provider; without one the shipped (Qwen) graph
  // asset is not loaded and the shell keeps the prepared demo.
  final voiceGraphBuilder = VoiceGraphBuilder(
    registry: registry,
    appConfig: resolvedAppConfig,
    secrets: resolvedSecrets,
    qwenConfig: currentQwenConfig,
    voiceGraphJson5: voiceGraphJson5,
    diagnostics: diagnostics,
    onBuilt: (voice) => activeRouter = voice?.router,
  );
  final initialVoiceGraph = await voiceGraphBuilder.loadGraph();
  final effectiveMcpConfig =
      mcpConfig ??
      (resolvedAppConfig.available
          ? AppConfigMcpConfigProvider(() => resolvedAppConfig.values)
          : null);
  final braveEnabled = resolvedAppConfig.options.braveToolsIncluded;
  final resolvedHttpClient =
      httpClient ??
      LazyHttpClient(httpClientFactory ?? createPlatformHttpClient);

  // ONE account server origin: the debug local server, the configured
  // `server.endpoint` (default `https://aiui.services`), then the Web load
  // origin. The Qwen proxy origin is deliberately NOT part of this chain:
  // account auth must not depend on the provider configuration. Native builds
  // without any of these have no account server; the account session and stats
  // controller stay absent and no account I/O is attempted.
  final resolvedServerOrigin =
      debugServerOrigin ??
      parseServerEndpoint(settingsValues.serverEndpoint) ??
      defaultWebOrigin;
  // Auto-login only when a server was explicitly configured (debug URL or
  // `server.endpoint`), never for the implicit Web load origin.
  final autoLogin =
      debugServerOrigin != null ||
      parseServerEndpoint(settingsValues.serverEndpoint) != null;
  final resolvedRecoveryKeyStore =
      recoveryKeyStore ?? createPlatformRecoveryKeyStore();
  final resolvedConfigSyncStore =
      configSyncStore ?? createPlatformConfigSyncStore();
  AccountSession? resolvedAccountSession;
  ServerStatsController? resolvedServerStats;
  if (resolvedServerOrigin != null) {
    resolvedAccountSession = AccountSession(
      client: AuthClient(
        origin: resolvedServerOrigin,
        httpClient: resolvedHttpClient,
      ),
    );
    // Fire-and-forget restore: a returning user's key must be installed before
    // the shell decides whether to show the start screen. A corrupt document is
    // reported as a non-fatal diagnostic (the session then stays unconfigured
    // and the start screen offers to enter the key again), never thrown from
    // bootstrap.
    unawaited(
      _restoreAccountSession(
        resolvedAccountSession,
        resolvedRecoveryKeyStore,
        diagnostics,
        autoLogin: autoLogin,
      ),
    );
    resolvedServerStats = ServerStatsController(
      origin: resolvedServerOrigin,
      apiToken: resolvedSecrets.lookup(SecretNames.serverApiToken),
      httpClient: resolvedHttpClient,
    );
  }

  // Versioned `server_config` sync. The account token usually arrives from the
  // background session restore/login, so the listener triggers the first
  // authenticated sync; the immediate call covers a host-injected session that
  // already holds a token at startup. The origin is re-resolved on every call,
  // so a Settings address edit applies without a restart.
  ServerConfigSync? resolvedServerConfigSync;
  if (resolvedAppConfig.available && resolvedServerOrigin != null) {
    final sync = ServerConfigSync(
      store: resolvedAppConfig.serverConfigStore,
      resolveOrigin: () =>
          debugServerOrigin ??
          parseServerEndpoint(resolvedAppConfig.values.serverEndpoint) ??
          defaultWebOrigin,
      // Only an authenticated account session is a "connected" signal. The
      // debug secret is used by the proxy/panels but is not an account session,
      // and an implicit startup request would break the offline memory build.
      resolveApiToken: () => resolvedAccountSession?.apiToken,
      resolveIdentityFields: () => <String, Object?>{
        'timezone': resolvedAppConfig.values.timezone,
        'location': resolvedAppConfig.values.location,
      },
      httpClient: resolvedHttpClient,
    );
    resolvedServerConfigSync = sync;
    String? lastSyncedToken;
    void syncOnConnect() {
      final token = resolvedAccountSession?.apiToken;
      if (token == null || token == lastSyncedToken || sync.busy) return;
      lastSyncedToken = token;
      unawaited(sync.sync());
    }

    resolvedAccountSession?.addListener(syncOnConnect);
    // A token may arrive while the startup sync is still running; re-check
    // after it settles so that first-connect sync is not dropped.
    unawaited(sync.sync().then((_) => syncOnConnect()));
  }

  // Whole-config sync (hash + server `updated_at`) against `/api/v1/files`.
  // The origin and token are resolved on every call so a Settings address
  // edit or a later sign-in applies without recreating the controller.
  final resolvedConfigSyncState = ConfigSyncState(
    controller: resolvedAppConfig.controller,
    resolveController: () => resolvedAppConfig.controller,
    store: resolvedConfigSyncStore,
    resolveOrigin: () {
      final values = resolvedAppConfig.values;
      final debugOrigin = resolvedAppConfig.options.debugFeaturesEnabled
          ? parseDebugServerOrigin(values.debugServerBaseUrl)
          : null;
      return debugOrigin ??
          parseServerEndpoint(values.serverEndpoint) ??
          defaultWebOrigin;
    },
    resolveApiToken: () => resolvedAccountSession?.apiToken,
    httpClient: resolvedHttpClient,
  );

  // MCP source status for the workspace panel. The origin and token are
  // resolved per call, so a Settings address edit and a later sign-in apply
  // without recreating the controller; the panel itself triggers the refresh
  // when a voice session connects.
  McpStatusController? resolvedMcpStatus;
  if (resolvedServerOrigin != null) {
    resolvedMcpStatus = McpStatusController(
      resolveOrigin: () =>
          debugServerOrigin ??
          parseServerEndpoint(resolvedAppConfig.values.serverEndpoint) ??
          defaultWebOrigin,
      resolveApiToken: () => resolvedAccountSession?.apiToken,
      httpClient: resolvedHttpClient,
    );
  }

  void reportMcpFailure(McpServerConfig server, String code, String message) {
    diagnostics?.onDiagnostic(
      RouterDiagnostic(
        level: RouterDiagnosticLevel.warning,
        code: code,
        message: 'MCP server "${server.id}": $message',
      ),
    );
    // Bridge the failure to a non-fatal session.error when a router and an
    // open session exist; otherwise the diagnostic above is the honest sink
    // (MCP-04 requires a non-fatal report, not a startup failure).
    Router? target = activeRouter;
    if (target == null) {
      final current = registryRef;
      if (current != null && current.isFrozen) {
        try {
          target = current.services.get<Router>();
        } on StateError {
          // No Router is wired yet; keep the injected instance.
        }
      }
    }
    if (target == null) return;
    for (final session in target.sessions) {
      target.publishEvent(
        EventPacket(
          sid: session.sid,
          ttl: 16,
          epoch: session.epoch,
          seq: 0,
          ts: DateTime.now().millisecondsSinceEpoch,
          src: routerSourceId,
          producerId: server.id,
          correlationId: server.id,
          kind: EventKinds.sessionError,
          payload: <String, Object?>{
            'code': code,
            'fatal': false,
            'server_id': server.id,
            'message': message,
          },
        ),
      );
    }
  }

  final mcpProvider = McpToolProvider(
    httpClient: resolvedHttpClient,
    secrets: resolvedSecrets,
    clientFactory: mcpClientFactory,
    onError: reportMcpFailure,
    // Redact the other configured application secrets as well: any server
    // text could reflect them, and MCP failure messages must be secret-free
    // (R4C-02, R6C-05). The DashScope key is read through the same
    // [SecretsProvider] the Qwen adapter uses at connect time.
    additionalRedactedSecrets: <String>[
      ?resolvedSecrets.lookup(SecretNames.braveApiKey),
      ?resolvedSecrets.lookup(SecretNames.dashscopeApiKey),
    ],
  );
  // Plugin-facing authenticated JSON access to the resolved account server.
  // The origin and token are read per call so a Settings address edit and a
  // later sign-in apply without recreating the access object.
  registry.registerStandardService<ServerAccess>(
    () => _PluginServerAccess(
      transport: resolvedHttpClient,
      resolveOrigin: () =>
          resolvedAccountSession?.client.origin ?? resolvedServerOrigin,
      resolveToken: () => resolvedAccountSession?.apiToken,
    ),
  );
  registry.registerStandardService<ToolRegistry>(
    () =>
        toolRegistry ??
        ToolRegistryImpl(
          catalog: registry,
          enabled: effectiveToolEnabled,
          providers: <ToolProvider>[mcpProvider],
        ),
  );
  registry.registerStandardService<TaskStore>(
    () => taskStore ?? createPlatformTaskStore(),
  );
  registry.registerStandardService<MemoryStore>(
    () => memoryStore ?? createPlatformMemoryStore(),
  );
  // Lazy composition seam for `sound_device`: the shell never resolves it, so a
  // Web AudioContext/microphone is not created during bootstrap.
  registry.registerStandardService<PlatformAudioBackend>(
    () => createPlatformAudioBackend(override: platformAudioBackend),
  );
  registry.registerStandardService<ToolRuntime>(
    () =>
        toolRuntime ??
        ToolRuntime(
          registry: registry.services.get<ToolRegistry>(),
          taskStore: registry.services.get<TaskStore>(),
          hooks: registry,
          diagnostics: diagnostics ?? const NullRouterDiagnosticSink(),
          budgetResolver: effectiveBudgetResolver,
        ),
  );
  registry.registerStandardSessionService<ContextBuilder>(
    (session) => ContextBuilderImpl(
      hooks: registry,
      sid: session.sid,
      toolRegistry: registry.services.get<ToolRegistry>(),
      taskStore: registry.services.get<TaskStore>(),
      memoryStore: registry.services.get<MemoryStore>(),
      codexProvider: codexProvider,
      memoryEnabled: memoryEnabled,
      mode: contextMode,
    ),
  );
  // The standard Router service builds the graph through the same
  // [VoiceGraphBuilder] the settings-driven rebuild uses; the startup graph was
  // loaded and validated before the freeze. The shell receives the graph handle
  // only when the expected standard nodes were actually created (a plugin may
  // replace a node factory/kind).
  registry.registerStandardService<Router>(() {
    final injected = router;
    if (injected != null) return injected;
    final graph = initialVoiceGraph;
    if (graph == null) {
      throw StateError(
        'no Router is configured; pass router: to bootstrapAiui or configure '
        'the Qwen provider so the shipped voice graph can be built',
      );
    }
    return voiceGraphBuilder.buildRouter(graph);
  });
  registerBuiltinTools(
    registry,
    httpClient: resolvedHttpClient,
    secrets: resolvedSecrets,
    memoryStore: () => registry.services.get<MemoryStore>(),
    config: effectiveBuiltinConfig,
    webToolsEnabled: braveEnabled,
  );
  // The Qwen node factory is registered unconditionally so a graph the user
  // selects later in Settings can build without a process restart. The graph
  // loader offers the kind only while the provider is configured, and the
  // factory re-reads the current provider settings on every build.
  registry.registerNode('qwen_live_sound_llm', (id) {
    final config = currentQwenConfig();
    if (config == null) {
      throw StateError(
        'the qwen_live_sound_llm node cannot be built: the Qwen provider is '
        'not configured',
      );
    }
    return NodeQwenLiveSoundLLM(
      id: id,
      config: config,
      secrets: resolvedSecrets,
      contextProvider:
          qwenContextProvider ??
          ((sid) => _loadQwenSessionContext(
            activeRouter,
            sid,
            contextBuilder: voiceGraphBuilder.contextBuilder,
          )),
      adapter: qwenAdapter,
      transportFactory: qwenTransportFactory,
      useWebProxy: qwenUseWebProxy,
      conversationTerminationDelay: config.conversationTerminationDelay,
    );
  });
  // SPEC §9.1/§9.2: the standard voice-graph nodes. The sound backend stays
  // lazy: the factory resolves the registered [PlatformAudioBackend] service
  // only when the router actually builds this node, and capture itself is
  // opened only by an explicit start (never at application startup).
  registry.registerNode('sound_device', (id) {
    final values = resolvedAppConfig.values;
    SpeakerRecognizer? speakerRecognizer;
    if (resolvedAppConfig.available) {
      speakerRecognizer = SpeakerRecognizer(
        enabled: values.diarizationEnabled,
        threshold: values.diarizationThreshold,
        minAudioSeconds: values.diarizationMinAudioSeconds,
        maxAudioSeconds: values.diarizationMaxAudioSeconds,
        serviceLoader: () {
          final runtime = runtimeRef;
          if (runtime == null) {
            return Future<SpeakerEmbeddingService?>.error(
              StateError('the application runtime is not ready'),
            );
          }
          return runtime.ensureSpeakerEmbeddingService();
        },
        voices: const <String, List<Float32List>>{},
        voiceLoader: () async {
          final runtime = runtimeRef;
          final client = runtime?.assetsClient;
          final resolved = <String, List<Float32List>>{};
          for (final voice in resolvedAppConfig.values.diarizationVoices) {
            if (!voice.hasLocalCopy) continue;
            final embeddings = await resolveSpeakerVoiceEmbeddings(
              voice,
              client,
            );
            if (embeddings.isEmpty) continue;
            resolved
                .putIfAbsent(voice.name, () => <Float32List>[])
                .addAll(embeddings);
          }
          return resolved;
        },
      );
    }
    return NodeSoundDevice(
      id: id,
      backend: registry.services.get<PlatformAudioBackend>(),
      config: LocalSoundConfig(
        captureDeviceId: values.audioCaptureDeviceId,
        playbackDeviceId: values.audioPlaybackDeviceId,
        minSpeech: Duration(milliseconds: values.vadMinSpeechMs),
        minSilence: Duration(milliseconds: values.vadSilenceMs),
      ),
      speakerRecognizer: speakerRecognizer,
    );
  });
  registry.registerNode('screen_chat', (id) => NodeScreenChat(id: id));
  // spec_graph §4.3: the context builder node owns the model-facing context.
  // Its build delegates to the session `ContextBuilder` created by the router
  // (the same codex + tools + memory logic), and it keeps per-session history
  // and tool results as they arrive on the graph.
  registry.registerNode(
    'context_builder',
    (id) => NodeContextBuilder(
      id: id,
      source: (sid, epoch) => _loadSessionContextResult(activeRouter, sid),
      sourceType: (nodeId) =>
          voiceGraphBuilder.graph?.descriptorOf(nodeId)?.type,
    ),
  );
  // spec_graph §4.4: the tool caller node owns the graph ingress of tool calls
  // and confirmation responses; it delegates execution to the shared runtime.
  registry.registerNode(
    'tool_caller',
    (id) =>
        NodeToolCaller(id: id, runtime: registry.services.get<ToolRuntime>()),
  );
  // SPEC §9.4: the `aiui_live_sound_llm` thin pipe is always available to the graph. Its
  // Stage-1 default transport has no server and reports an explicit
  // `aiuisrv_unavailable` error on first use, never a fake response.
  registry.registerNode(
    'aiui_live_sound_llm',
    (id) => NodeAIUILiveSoundLLM(id: id),
  );
  // spec_graph §NodeAIUIGraph: the whole server-side graph as one wrapper. When
  // a server origin resolves, the real transport connects to `/ws/v1/graph`
  // with the account API key read at connect time; otherwise the default
  // transport reports an explicit `aiui_graph_unavailable` error on first use.
  final aiuiGraphConnector =
      aiuiGraphTransport ??
      (resolvedServerOrigin == null
          ? null
          : AiuisrvWsTransport(
              origin: resolvedServerOrigin,
              tokenProvider: () =>
                  resolvedAccountSession?.apiToken ??
                  resolvedSecrets.lookup(SecretNames.serverApiToken),
            ));
  registry.registerNode(
    'aiui_graph',
    (id) => NodeAIUIGraph(id: id, transport: aiuiGraphConnector),
  );

  host.freeze();

  // Resolve the FINAL registry Router service immediately after freeze, so a
  // plugin replacement is what bootstrap wires instead of only the injected
  // base (R5-03). A Router replacement must implement or forward
  // ComposableRouter; otherwise bootstrap fails explicitly instead of leaving
  // session contexts and tool execution silently unwired.
  Router? finalRouter;
  if (router != null || initialVoiceGraph != null) {
    try {
      finalRouter = registry.services.get<Router>();
    } catch (error, stackTrace) {
      try {
        registry.dispose();
      } catch (_) {
        // The original resolution failure is the useful report.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
  activeRouter = finalRouter;
  final ComposableRouter? composableRouter;
  if (finalRouter == null) {
    composableRouter = null;
  } else if (finalRouter is ComposableRouter) {
    composableRouter = finalRouter as ComposableRouter;
  } else {
    try {
      registry.dispose();
    } catch (_) {
      // The composition-contract failure is the useful report.
    }
    throw StateError(
      'the resolved Router service (${finalRouter.runtimeType}) does not '
      'support composition; a Router replacement must implement or forward '
      'ComposableRouter so session contexts and tool execution can be wired',
    );
  }

  final TaskStore resolvedTaskStore;
  try {
    resolvedTaskStore = registry.services.get<TaskStore>();
    await _bounded(
      'initialize task store',
      resolvedTaskStore.init,
      storageTimeout,
    );
  } catch (error, stackTrace) {
    try {
      registry.dispose();
    } catch (_) {
      // The original initialization failure is the useful report.
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  final MemoryStore resolvedMemoryStore;
  try {
    resolvedMemoryStore = registry.services.get<MemoryStore>();
    await _boundedMemory(
      'initialize memory store',
      resolvedMemoryStore.init,
      storageTimeout,
    );
  } catch (error, stackTrace) {
    try {
      registry.dispose();
    } catch (_) {
      // The original initialization failure is the useful report.
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  // MCP startup discovery (SPEC 7.6, MCP-02/03/04). A caller-injected
  // ToolRegistry owns its tool set, so the standard-registry provider is only
  // populated when bootstrap actually supplies it. When MCP comes from the
  // server (`use_aiui`), no local servers (or the Web same-origin preset) are
  // discovered, so the client never POSTs to a same-origin `/mcp` that the
  // static host does not serve.
  if (toolRegistry == null && !resolvedAppConfig.values.useAiuiMcp) {
    var servers = const <McpServerConfig>[];
    try {
      servers = await _resolveMcpServers(
        config: effectiveMcpConfig,
        servers: mcpServers,
        // An explicit host injection wins; otherwise the debug local server
        // origin replaces the same origin in a debug build only.
        webOrigin: webMcpOrigin ?? debugServerOrigin,
      );
    } catch (error) {
      // Invalid configuration is reported, not fatal: MCP must not block
      // startup (MCP-04). The diagnostic names the failure type only.
      diagnostics?.onDiagnostic(
        RouterDiagnostic(
          level: RouterDiagnosticLevel.warning,
          code: 'mcp_config_error',
          message: 'MCP configuration is invalid (${error.runtimeType})',
        ),
      );
    }
    try {
      await mcpProvider.discover(
        servers,
        reservedNames: <String>{
          for (final registration in registry.resolvedTools)
            registration.spec.name,
        },
      );
    } catch (error) {
      diagnostics?.onDiagnostic(
        RouterDiagnostic(
          level: RouterDiagnosticLevel.warning,
          code: 'mcp_discovery_error',
          message: 'MCP discovery failed (${error.runtimeType})',
        ),
      );
    }
  }

  // Composition-root wiring (SPEC 15 step 5, step4a-3): the final Router was
  // resolved and validated above; attach the frozen services and the runtime.
  composableRouter?.attachServices(registry.services);
  final ToolRuntime resolvedToolRuntime;
  try {
    resolvedToolRuntime = registry.services.get<ToolRuntime>();
  } catch (error, stackTrace) {
    try {
      registry.dispose();
    } catch (_) {
      // The original tool-runtime failure is the useful report.
    }
    Error.throwWithStackTrace(error, stackTrace);
  }
  composableRouter?.attachToolRuntime(resolvedToolRuntime);

  final context = AiuiContextImpl(services: registry.services, locale: locale);
  try {
    await host.startAll(context);
  } catch (error, stackTrace) {
    // A failed startup must not leave MCP sessions open. Plugins already
    // started are cleaned up by the host; close the MCP sessions as well.
    try {
      await mcpProvider.dispose();
    } on Object {
      // The start failure is the useful report.
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  final voiceGraph = finalRouter == null
      ? null
      : voiceGraphBuilder.graphFor(finalRouter);
  // A rebuild may replace the graph only when the resolved Router is exactly
  // the standard one built here. An injected Router and a plugin wrapper are
  // owned elsewhere: rebuilding would silently drop that ownership, so the
  // settings-close trigger is a no-op for them.
  final standardRouter = voiceGraphBuilder.router;
  final canRebuildVoiceGraph =
      router == null &&
      (finalRouter == null ||
          (standardRouter != null && identical(finalRouter, standardRouter)));

  final runtime = AiuiRuntime(
    registry: registry,
    host: host,
    context: context,
    router: voiceGraph == null ? finalRouter : null,
    voiceGraph: voiceGraph,
    voiceGraphBuilder: canRebuildVoiceGraph ? voiceGraphBuilder : null,
    panelRegistry: AiuiPanelRegistry(),
    taskStore: resolvedTaskStore,
    memoryStore: resolvedMemoryStore,
    mcpProvider: mcpProvider,
    toolRuntime: resolvedToolRuntime,
    appConfig: resolvedAppConfig,
    configFilePicker: resolvedConfigFilePicker,
    secrets: resolvedSecrets,
    serverOrigin: resolvedServerOrigin,
    httpClient: resolvedHttpClient,
    accountSession: resolvedAccountSession,
    recoveryKeyStore: resolvedRecoveryKeyStore,
    configSyncStore: resolvedConfigSyncStore,
    configSyncState: resolvedConfigSyncState,
    serverStats: resolvedServerStats,
    serverConfigSync: resolvedServerConfigSync,
    mcpStatus: resolvedMcpStatus,
    chatFilePicker: resolvedChatFilePicker,
    multiFilePicker: resolvedMultiFilePicker,
    storageTimeout: storageTimeout,
    shutdownDrainTimeout: shutdownDrainTimeout,
  );
  runtimeRef = runtime;
  return runtime;
}

/// Restores the stored recovery key into [session] without failing startup.
///
/// The recovery key is the user's only secret; a corrupt or unreadable document
/// is never treated as success. The failure is reported through [diagnostics]
/// (type only, never the phrase) and the session stays unconfigured so the start
/// screen can offer the 12-word entry again.
///
/// When [autoLogin] is set and a key was restored, [AccountSession.login] is
/// started in the background: only the server can say whether the key is
/// registered, so "Not registered" appears on a `REGISTRATION_REQUIRED` answer,
/// not before the attempt.
Future<void> _restoreAccountSession(
  AccountSession session,
  RecoveryKeyStore store,
  RouterDiagnosticSink? diagnostics, {
  required bool autoLogin,
}) async {
  try {
    await session.restoreFromStore(store);
    if (autoLogin && session.hasRecoveryKey) {
      // login() owns busy/state/lastOutcomeCode and never throws; the future
      // is deliberately not awaited so startup is not blocked by the exchange.
      unawaited(session.login());
    }
  } on Object catch (error) {
    diagnostics?.onDiagnostic(
      RouterDiagnostic(
        level: RouterDiagnosticLevel.warning,
        code: 'recovery_key_restore_failed',
        message:
            'The stored recovery key could not be restored '
            '(${error.runtimeType}); enter the 12 words again.',
      ),
    );
  }
}

/// Builds the context of [sid] through [router]'s session.
///
/// Used by the `context_builder` node as its [NodeContextSource]: the node owns
/// the per-session result and history, while the router's session-scoped
/// ContextBuilder keeps producing the codex + tools + memory + notifications.
/// [router] is read at call time, so a graph rebuild never leaves the node on a
/// disposed router.
Future<ContextResult?> _loadSessionContextResult(
  Router? router,
  String sid,
) async {
  final session = router?.session(sid);
  if (session == null) return null;
  return session.contextReady;
}

/// Loads the context of [sid] for the Qwen node.
///
/// [router] is the live application router read at call time, so a plugin
/// replacement and a graph rebuild are both honoured. The mapping is
/// deliberately done here, at the application boundary: the node receives a
/// neutral snapshot and never imports the core session type. When
/// [contextBuilder] is present, the initial context is obtained through the
/// `context_builder` node so the graph owns the model-facing context path.
Future<QwenInitialContextSnapshot> _loadQwenSessionContext(
  Router? router,
  String sid, {
  NodeContextBuilder? contextBuilder,
}) async {
  final session = router?.session(sid);
  if (session == null) {
    return const QwenInitialContextSnapshot(
      contextError: 'session_unavailable',
    );
  }
  final ContextResult? context;
  try {
    context = contextBuilder != null
        ? await contextBuilder.contextFor(sid, epoch: session.epoch)
        : await session.contextReady;
  } on Object {
    return QwenInitialContextSnapshot(
      contextError:
          contextBuilder?.contextErrorFor(sid)?.runtimeType.toString() ??
          session.initialContextError?.runtimeType.toString() ??
          'context_build_failed',
    );
  }
  final contextError = session.initialContextError;
  if (contextError != null) {
    return QwenInitialContextSnapshot(
      contextError: contextError.runtimeType.toString(),
    );
  }
  final entries = session.contextEntries;
  return QwenInitialContextSnapshot(
    baseCodex: resolveQwenBaseCodex(context),
    tools: context?.tools ?? const <ToolSpec>[],
    memoryNotes: <String>[
      for (final item in context?.memory ?? const <Object?>[])
        ?_memoryNote(item),
    ],
    notifications: context?.notifications ?? const <ContextTaskNotification>[],
    sessionLog: <QwenSessionLogEntry>[
      for (final entry in entries)
        QwenSessionLogEntry(
          kind: entry.kind,
          taskId: entry.taskId,
          callId: entry.callId,
          tool: entry.tool,
          data: entry.data,
          isError: entry.isError,
          stale: entry.stale,
        ),
    ],
  );
}

/// Selects the codex handed to the Qwen node from a built [context].
///
/// Precedence: a nonblank [ContextResult.selectedCodex] instruction set, then a
/// nonblank [ContextResult.systemInstructions], then [ContextResult.system]. The
/// result keeps the selected codex metadata when one exists, and otherwise uses
/// the neutral `base` codex.
CodexSpec resolveQwenBaseCodex(ContextResult? context) {
  final selectedCodex = context?.selectedCodex;
  final codexInstructions = selectedCodex?.systemInstructions;
  final systemInstructions =
      codexInstructions != null && codexInstructions.trim().isNotEmpty
      ? codexInstructions
      : (context?.systemInstructions != null &&
                context!.systemInstructions.trim().isNotEmpty
            ? context.systemInstructions
            : context?.system);
  return selectedCodex != null
      ? selectedCodex.copyWith(systemInstructions: systemInstructions ?? '')
      : CodexSpec(id: 'base', systemInstructions: systemInstructions ?? '');
}

String? _memoryNote(Object? value) {
  if (value is MemoryRecord) return value.text;
  if (value is Map) {
    final text = value['text'];
    if (text is String) return text;
  }
  return value?.toString();
}

/// Returns [options] with the Brave descriptor policy forced to [include].
///
/// Rebuilds the immutable options only when the policy differs, so the caller's
/// storage mode, file path, contributions and memory store are preserved.
AppConfigBootstrapOptions _withBravePolicy(
  AppConfigBootstrapOptions options,
  bool include,
) {
  if (options.includeBraveTools == include) return options;
  return switch (options.mode) {
    AppConfigStorageMode.platform => AppConfigBootstrapOptions.platform(
      filePath: options.filePath,
      includeBraveTools: include,
      pluginContributions: options.pluginContributions,
      toolNames: options.toolNames,
      memoryStorage: options.memoryStorage,
      debugMode: options.debugMode,
    ),
    AppConfigStorageMode.memory => AppConfigBootstrapOptions.memory(
      includeBraveTools: include,
      pluginContributions: options.pluginContributions,
      toolNames: options.toolNames,
      memoryStorage: options.memoryStorage,
      debugMode: options.debugMode,
    ),
  };
}

/// Whether `plugins.<id>.enabled` is true in the effective configuration.
///
/// An absent flag means enabled (the descriptor default); only an explicit
/// `false` disables the plugin at startup (F-2).
bool _pluginEnabledInValues(AppConfigValues values, String pluginId) {
  final plugins = values.root['plugins'];
  if (plugins is Map) {
    final entry = plugins[pluginId];
    if (entry is Map) {
      final enabled = entry['enabled'];
      if (enabled is bool) return enabled;
    }
  }
  return true;
}

/// Plugin-facing `ServerAccess` over the app's HTTP client and account session.
///
/// The origin and bearer token are resolved at request time; a missing origin
/// or token fails fast with a typed [ServerAccessException] instead of sending
/// an unauthenticated request.
final class _PluginServerAccess implements ServerAccess {
  _PluginServerAccess({
    required HttpClientPort transport,
    required Uri? Function() resolveOrigin,
    required String? Function() resolveToken,
  }) : _httpClient = transport,
       _origin = resolveOrigin,
       _tokenProvider = resolveToken;

  final HttpClientPort _httpClient;
  final Uri? Function() _origin;
  final String? Function() _tokenProvider;

  @override
  Uri? get origin => _origin();

  @override
  String? Function() get tokenProvider => _tokenProvider;

  @override
  Future<ServerJsonResponse> sendJson(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final target = origin;
    if (target == null) {
      throw const ServerAccessException(
        'SERVER_NOT_CONFIGURED',
        'No server is configured.',
      );
    }
    final token = tokenProvider()?.trim();
    if (token == null || token.isEmpty) {
      throw const ServerAccessException(
        'UNAUTHORIZED',
        'Sign in to the server to use this feature.',
      );
    }
    final client = AiuiServerClient(
      origin: target,
      apiToken: token,
      httpClient: _httpClient,
    );
    try {
      final result = await client.sendJson(method, path, body: body);
      return ServerJsonResponse(
        statusCode: result.statusCode,
        body: result.body,
      );
    } on AiuiServerException catch (error) {
      throw ServerAccessException(
        error.code,
        error.message,
        statusCode: error.statusCode,
      );
    } on Object {
      throw const ServerAccessException(
        'network_error',
        'The server could not be reached.',
      );
    }
  }
}

/// Reads and writes a plugin settings branch through the one `AppConfig`.
///
/// Reads use the effective tree (main document over plugin defaults); writes
/// stage `set` operations and apply them through the same validation pipeline as
/// the generated settings editor (SPEC §10.1, §10.4).
final class _AppConfigPluginSettingsAccess implements PluginSettingsAccess {
  const _AppConfigPluginSettingsAccess(this._runtime);

  final AppConfigRuntime _runtime;

  @override
  Map<String, Object?> readBranch(String branchPath) {
    Object? current = _runtime.values.root;
    for (final segment in branchPath.split('.')) {
      if (segment.isEmpty) continue;
      if (current is Map) {
        current = current[segment];
      } else {
        return const <String, Object?>{};
      }
    }
    if (current is Map) {
      return Map<String, Object?>.unmodifiable(<String, Object?>{
        for (final entry in current.entries) '${entry.key}': entry.value,
      });
    }
    return const <String, Object?>{};
  }

  @override
  Future<PluginSettingsWriteResult> writeBranch(
    String branchPath,
    Map<String, Object?> values,
  ) async {
    if (values.isEmpty) {
      return const PluginSettingsWriteResult(applied: true);
    }
    final controller = _runtime.controller;
    if (controller == null) {
      return const PluginSettingsWriteResult(
        applied: false,
        message: 'The configuration is unavailable.',
      );
    }
    final base =
        '/${branchPath.split('.').where((s) => s.isNotEmpty).join('/')}';
    final operations = <AisetOperation>[
      for (final entry in values.entries)
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '$base/${_escapePointer(entry.key)}',
          valueText: jsonEncode(entry.value),
        ),
    ];
    try {
      await controller.editor.stageOperations(operations);
      final outcome = await controller.editor.applyPending();
      final applied = outcome.status == AisetApplyStatus.applied;
      return PluginSettingsWriteResult(
        applied: applied,
        message: applied
            ? null
            : outcome.failure?.message ?? '${outcome.status}',
      );
    } on Object catch (error) {
      return PluginSettingsWriteResult(
        applied: false,
        message: 'The settings write failed (${error.runtimeType}).',
      );
    }
  }
}

String _escapePointer(String token) =>
    token.replaceAll('~', '~0').replaceAll('/', '~1');

/// Descriptors of the node kinds used by the voice graph.
///
/// The ports and `supported_events` are derived from the real node classes
/// rather than duplicated, so the loader validates the graph against the same
/// declarations the router later checks the node instances against. The Qwen
/// descriptor is included only when a local Qwen provider is configured: a
/// server-side graph (`server_full`) must validate without one.
Map<String, NodeKindDescriptor> _voiceGraphKindDescriptors({
  required QwenConfig? qwenConfig,
  required SecretsProvider secrets,
}) => <String, NodeKindDescriptor>{
  'sound_device': _kindDescriptorOf(
    NodeSoundDevice(
      id: 'probe_sound_device',
      backend: const UnavailablePlatformAudioBackend(),
    ),
  ),
  if (qwenConfig != null)
    'qwen_live_sound_llm': _kindDescriptorOf(
      NodeQwenLiveSoundLLM(
        id: 'probe_qwen_live_sound_llm',
        config: qwenConfig,
        secrets: secrets,
        contextProvider: _probeQwenContext,
      ),
    ),
  'screen_chat': _kindDescriptorOf(NodeScreenChat(id: 'probe_screen_chat')),
  'aiui_live_sound_llm': _kindDescriptorOf(
    NodeAIUILiveSoundLLM(id: 'probe_aiui_live_sound_llm'),
  ),
  'aiui_graph': _kindDescriptorOf(NodeAIUIGraph(id: 'probe_aiui_graph')),
  'context_builder': _kindDescriptorOf(
    NodeContextBuilder(
      id: 'probe_context_builder',
      source: (_, _) async => null,
    ),
  ),
  'tool_caller': _kindDescriptorOf(
    NodeToolCaller(id: 'probe_tool_caller', runtime: _probeToolRuntime()),
  ),
};

/// A throwaway runtime used only to build the `tool_caller` kind descriptor.
ToolRuntime _probeToolRuntime() {
  final registry = AiuiRegistryImpl(logChains: false)..freeze();
  return ToolRuntime(
    registry: ToolRegistryImpl(catalog: registry),
    taskStore: InMemoryTaskStore(),
    hooks: registry,
    diagnostics: const NullRouterDiagnosticSink(),
  );
}

NodeKindDescriptor _kindDescriptorOf(Node node) => NodeKindDescriptor(
  type: node.type,
  inputs: node.inputs,
  outputs: node.outputs,
  supportedEvents: node.supportedEvents,
);

Future<QwenInitialContextSnapshot> _probeQwenContext(String sid) async =>
    const QwenInitialContextSnapshot();

/// Encodes the config `nodes` map as a graph document for
/// [loadGraphFromJson5].
String _configNodesSource(Map<String, Object?> nodes) =>
    jsonEncode(<String, Object?>{'nodes': nodes});

/// Reads the voice graph source: an injected text wins, otherwise the tracked
/// asset is loaded from the application bundle.
Future<String> _readVoiceGraphSource(String? injected) async {
  if (injected != null) return injected;
  try {
    return await rootBundle.loadString(voiceGraphAssetPath);
  } on Object catch (error) {
    throw StateError(
      'the voice graph asset "$voiceGraphAssetPath" could not be loaded '
      '(${error.runtimeType})',
    );
  }
}

/// Reports graph validation findings through the configured diagnostic sink.
void _reportVoiceGraphIssues(
  GraphValidationReport report,
  RouterDiagnosticSink? diagnostics,
) {
  if (diagnostics == null) return;
  for (final issue in report.issues) {
    diagnostics.onDiagnostic(
      RouterDiagnostic(
        level: issue.severity == GraphIssueSeverity.error
            ? RouterDiagnosticLevel.error
            : RouterDiagnosticLevel.warning,
        code: 'voice_graph_${issue.code}',
        message: issue.message,
      ),
    );
  }
}

Future<List<McpServerConfig>> _resolveMcpServers({
  McpConfigProvider? config,
  List<McpServerConfig>? servers,
  Uri? webOrigin,
}) async {
  final result = <McpServerConfig>[];
  if (config != null) result.addAll(await config.loadServers());
  if (servers != null) result.addAll(servers);
  // Web default preset: same origin as the loaded app (SPEC_.md). A configured
  // server with the preset id wins so an explicit user choice is never
  // duplicated.
  final preset = mcpPresetFromOrigin(webOrigin ?? defaultWebOrigin);
  if (preset != null && !result.any((server) => server.id == preset.id)) {
    result.insert(0, preset);
  }
  return result;
}

Future<T> _bounded<T>(
  String operation,
  Future<T> Function() action,
  Duration timeout,
) {
  final future = Future<T>.sync(action);
  return future.timeout(
    timeout,
    onTimeout: () => throw TaskStoreTimeoutException(operation, timeout),
  );
}

Future<T> _boundedMemory<T>(
  String operation,
  Future<T> Function() action,
  Duration timeout,
) {
  final future = Future<T>.sync(action);
  return future.timeout(
    timeout,
    onTimeout: () => throw MemoryStoreTimeoutException(operation, timeout),
  );
}
