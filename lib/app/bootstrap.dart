/// Application bootstrap: assemble build-time plugins and run their lifecycle
/// (SPEC 11.2, 11.3).
library;

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../generated/plugins.g.dart';
import '../storage/memory_store_factory.dart';
import '../storage/task_store_factory.dart';
import '../tools/builtin_tools.dart';
import '../tools/http_client.dart';
import '../tools/mcp/mcp.dart';
import '../tools/platform_capabilities.dart';
import '../tools/platform_origin.dart';
import '../tools/secrets.dart';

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
    this.router,
    this.storageTimeout = const Duration(seconds: 10),
    this.shutdownDrainTimeout = const Duration(seconds: 2),
  });

  /// The application registry.
  final AiuiRegistryImpl registry;

  /// The plugin lifecycle runner.
  final AiuiPluginHost host;

  /// Read-only context given to plugins at start.
  final AiuiContext context;

  /// The FINAL registry Router service (possibly plugin-replaced), or `null`
  /// when no router is configured.
  ///
  /// Shutdown closes its open sessions before plugins and stores are torn down
  /// (R5-03, R5-05).
  final Router? router;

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

  /// Deadline for task/memory-store initialization and shutdown flush.
  final Duration storageTimeout;

  /// Bound on the shutdown drain of open sessions and `execute`/`task` work.
  ///
  /// When it expires, still-running task records are marked interrupted and
  /// their late results are ignored; shutdown never waits indefinitely (R5-05).
  final Duration shutdownDrainTimeout;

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
      registry.dispose();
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

/// Registers the build-time plugins, freezes the registry and starts them.
///
/// The generated [registerGeneratedPlugins] supplies the fixed plugin order
/// (SPEC 11.3); [plugins] adds embedding/test plugins in registration order
/// before the generated set. The router is registered as the standard
/// application-scope [Router] service so plugins may replace it during
/// registration; the full graph wiring that creates the production router
/// remains a later step, so callers may inject one now. Resolving `Router`
/// without an injected instance fails with a clear [StateError].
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
/// instead of disappearing. On shutdown it is drained and disposed before the
/// plugin disposal and the bounded store flush, so no late result writes into a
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
/// before plugins start. The built-in tools are registered as core standard
/// tools before freeze, so plugins may replace any of them. Per the approved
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
  ToolRuntime? toolRuntime,
  ToolEnabledState? toolEnabled,
  CodexProvider? codexProvider,
  bool memoryEnabled = true,
  ContextMode contextMode = ContextMode.continuousSession,
  HttpClientPort? httpClient,
  HttpClientPort Function()? httpClientFactory,
  SecretsProvider? secrets,
  BuiltinToolsConfig? builtinToolsConfig,
  bool? braveToolsEnabled,
  McpConfigProvider? mcpConfig,
  List<McpServerConfig>? mcpServers,
  Uri? webMcpOrigin,
  McpClient Function(McpServerConfig config)? mcpClientFactory,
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
  final errorReporter = RegistryErrorSessionReporter(
    router: () {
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
  // The platform HTTP client is created LAZILY on first use. A memory-only
  // build (Web, or an explicit `braveToolsEnabled: false`) and an MCP-less
  // native build therefore never touch the platform backend (N4B-03); the
  // Brave tools and the MCP client share it when they actually send. On a
  // platform without a backend the failure is deferred to send time.
  final resolvedSecrets = secrets ?? const EmptySecretsProvider();
  final braveEnabled = braveToolsEnabled ?? braveBuiltinsEnabled;
  final resolvedHttpClient =
      httpClient ??
      LazyHttpClient(httpClientFactory ?? createPlatformHttpClient);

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
    Router? target = router;
    final current = registryRef;
    if (current != null && current.isFrozen) {
      try {
        target = current.services.get<Router>();
      } on StateError {
        // No Router is wired yet; keep the injected instance.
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
    // Redact the other configured application secret as well: any server text
    // could reflect it, and MCP failure messages must be secret-free (R4C-02).
    additionalRedactedSecrets: <String>[
      ?resolvedSecrets.lookup(SecretNames.braveApiKey),
    ],
  );
  registry.registerStandardService<ToolRegistry>(
    () =>
        toolRegistry ??
        ToolRegistryImpl(
          catalog: registry,
          enabled: toolEnabled,
          providers: <ToolProvider>[mcpProvider],
        ),
  );
  registry.registerStandardService<TaskStore>(
    () => taskStore ?? createPlatformTaskStore(),
  );
  registry.registerStandardService<MemoryStore>(
    () => memoryStore ?? createPlatformMemoryStore(),
  );
  registry.registerStandardService<ToolRuntime>(
    () =>
        toolRuntime ??
        ToolRuntime(
          registry: registry.services.get<ToolRegistry>(),
          taskStore: registry.services.get<TaskStore>(),
          hooks: registry,
          diagnostics: diagnostics ?? const NullRouterDiagnosticSink(),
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
  registry.registerStandardService<Router>(() {
    final instance = router;
    if (instance == null) {
      throw StateError(
        'no Router is configured; pass router: to bootstrapAiui (core service '
        'wiring is completed in step 4)',
      );
    }
    return instance;
  });
  for (final plugin in plugins) {
    registry.addPlugin(plugin);
  }
  registerGeneratedPlugins(registry);
  registerBuiltinTools(
    registry,
    httpClient: resolvedHttpClient,
    secrets: resolvedSecrets,
    memoryStore: () => registry.services.get<MemoryStore>(),
    config: builtinToolsConfig,
    webToolsEnabled: braveEnabled,
  );

  final host = AiuiPluginHost(registry);
  host.registerAll();
  host.freeze();

  // Resolve the FINAL registry Router service immediately after freeze, so a
  // plugin replacement is what bootstrap wires instead of only the injected
  // base (R5-03). A Router replacement must implement or forward
  // ComposableRouter; otherwise bootstrap fails explicitly instead of leaving
  // session contexts and tool execution silently unwired.
  Router? finalRouter;
  if (router != null) {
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
  // populated when bootstrap actually supplies it.
  if (toolRegistry == null) {
    var servers = const <McpServerConfig>[];
    try {
      servers = await _resolveMcpServers(
        config: mcpConfig,
        servers: mcpServers,
        webOrigin: webMcpOrigin,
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

  return AiuiRuntime(
    registry: registry,
    host: host,
    context: context,
    router: finalRouter,
    taskStore: resolvedTaskStore,
    memoryStore: resolvedMemoryStore,
    mcpProvider: mcpProvider,
    toolRuntime: resolvedToolRuntime,
    storageTimeout: storageTimeout,
    shutdownDrainTimeout: shutdownDrainTimeout,
  );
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
