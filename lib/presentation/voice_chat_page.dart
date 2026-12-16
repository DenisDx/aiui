/// The live voice dialog screen (spec_panel_view.md).
///
/// The main workspace is a uniform panel host: a pinned `debug` large panel,
/// the responsive standard-panel grid (recording, token usage, server) and the
/// pinned `chat` large panel. Order and visibility live in `ui.panels` and are
/// persisted through the one `AppConfig` pipeline by the shell. Microphone
/// capture is never opened merely by rendering the page (SPEC §9.1).
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_core/aiui_core.dart' as core show Router;

import '../auth/account_session.dart';
import '../nodes/node_aiui_graph.dart';
import '../nodes/node_screen_chat.dart';
import '../nodes/node_sound_device.dart';
import '../nodes/node_qwen_live_sound_llm.dart';
import '../server/mcp_status_controller.dart';
import '../server/server_config_sync.dart';
import '../server/server_models.dart';
import '../server/server_stats_controller.dart';
import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart' show McpServerSettings;
import '../tools/http_client.dart';
import '../tools/mcp/mcp_tool_provider.dart';
import '../tools/platform_origin.dart';
import '../tools/secrets.dart';
import 'aiui_layout.dart';
import 'chat_backend.dart';
import 'chat_conversation.dart';
import 'chat_page.dart';
import 'chat_presentation_model.dart';
import 'codex/codex_screen.dart';
import 'l10n/l10n.dart';
import 'mcp_status_panel.dart';
import 'model_events_panel.dart';
import 'non_voice_panels.dart';
import 'panel_host.dart';
import 'panel_model.dart';
import 'panel_usage.dart';
import 'recording_panel.dart';
import 'router_chat_backend.dart';
import 'session_duration.dart';
import 'settings_page.dart' show applyAppConfigValues;
import 'sound_config_view.dart';
import 'status_panels.dart';
import 'theme/aiui_tokens.dart';

/// A chat page backed by the real router and voice graph.
class VoiceChatPage extends StatefulWidget {
  /// Creates the live page over the already-built graph nodes.
  const VoiceChatPage({
    super.key,
    required this.router,
    required this.chat,
    required this.sound,
    this.model,
    this.aiuiGraph,
    this.filePicker,
    this.actions = const <Widget>[],
    this.secondaryPanel,
    this.debugModelEvents = false,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
    this.panelOrder = const <String>[],
    this.hiddenPanels = const <String>[],
    this.seenPanels = const <String>[],
    this.onSeenChange,
    this.panelRegistry,
    this.onPanelsChanged,
    this.panelTopHeight,
    this.panelBottomHeight,
    this.onPanelHeightsChanged,
    this.initialCollapse = false,
    this.serverStats,
    this.mcpStatus,
    this.mcpProvider,
    this.appConfig,
    this.onSoundSettingsClosed,
    this.accountSession,
    this.serverConfigured = true,
    this.serverGraphMode = false,
    this.workingMode = AiuiWorkingMode.serverFull,
    this.registrationAttempted = false,
    this.serverConfigSync,
    this.onSetupServer,
    this.onGenerateKey,
    this.onRegister,
    this.onOpenServerSettings,
    this.onFinishSetupKey,
    this.onFinishSetupRegister,
    this.onFinishSetupAnotherEmail,
    this.onTopUp,
  });

  /// The final application-scope router (possibly plugin-wrapped).
  final core.Router router;

  /// The `screen_chat` node (display stream and typed commands).
  final NodeScreenChat chat;

  /// The `sound_device` node (capture and playback).
  final NodeSoundDevice sound;

  /// The `qwen_live_sound_llm` node (model connection and hang-up seam), if present.
  final NodeQwenLiveSoundLLM? model;

  /// The `aiui_graph` node (server graph connection and hang-up seam), if present.
  final NodeAIUIGraph? aiuiGraph;

  /// Platform attachment picker; `null` disables the attach button.
  final ChatFilePicker? filePicker;

  /// Extra app-bar actions (the application menu).
  final List<Widget> actions;

  /// Navigation shown in the expanded secondary panel.
  final Widget? secondaryPanel;

  /// Whether the model-event log is shown (`diagnostics.model_events_log`).
  final bool debugModelEvents;

  /// Pixel threshold of the adaptive working area (`ui.layout.max_width_px`).
  final int maxWidthPx;

  /// Viewport share of the adaptive working area (`ui.layout.width_percent`).
  final int widthPercent;

  /// Persisted standard-panel order (`ui.panels.order`).
  final List<String> panelOrder;

  /// Persisted hidden panel ids (`ui.panels.hidden`).
  final List<String> hiddenPanels;

  /// Persisted panel ids that have been visible at least once
  /// (`ui.panels.seen`).
  final List<String> seenPanels;

  /// Reports the updated seen panel ids for persistence.
  final ValueChanged<List<String>>? onSeenChange;

  /// Extra panel registrations (the plugin seam); built-in panels win on id.
  final AiuiPanelRegistry? panelRegistry;

  /// Persists a new order and hidden list through `AppConfig`.
  final void Function(List<String> order, List<String> hidden)? onPanelsChanged;

  /// Persisted user height of the top large panel.
  final double? panelTopHeight;

  /// Persisted user height of the bottom large panel.
  final double? panelBottomHeight;

  /// Persists resized large-panel heights.
  final void Function(double? top, double? bottom)? onPanelHeightsChanged;

  /// Whether the one-time initial small-layout panel collapse may run.
  final bool initialCollapse;

  /// Injected server account loader (the shell passes the resolved secrets and
  /// origin here). When absent the page builds one from the Qwen proxy origin
  /// (or the Web load origin) and the platform secret source; a missing token
  /// leaves the panel in its explicit placeholder state.
  final ServerStatsController? serverStats;

  /// MCP source status loader for the `mcp` panel; `null` shows the
  /// not-connected hint.
  final McpStatusController? mcpStatus;

  /// Local MCP discovery outcome shown next to the server sources.
  final McpToolProvider? mcpProvider;

  /// Main configuration runtime, used by the recording panel's sound dialog.
  ///
  /// `null` hides the gear icon; the page then only shows the microphone
  /// controls.
  final AppConfigRuntime? appConfig;

  /// Called after the sound dialog closes so the host can rebuild the graph
  /// with the newly selected devices.
  final VoidCallback? onSoundSettingsClosed;

  /// The account session that drives the `server` panel's no-token prompt.
  ///
  /// The non-voice panel set is rebuilt when this notifies, so a key created
  /// after the page is built switches the prompt without a page reload.
  final AccountSession? accountSession;

  /// Whether `server.endpoint` is configured (non-empty).
  ///
  /// When `false`, the shared non-voice set adds the server setup prompt; the
  /// shell re-reads the setting and rebuilds the page on a configuration
  /// change.
  final bool serverConfigured;

  /// Whether the active graph runs all processing on the server.
  ///
  /// Gates the low-balance header tag and the "cannot connect" handset state.
  final bool serverGraphMode;

  /// The working mode detected from the authored graph.
  ///
  /// Server and mixed (`localModelServer`) modes need a configured server and
  /// an API token; while either is missing only the finish-setup panel shows.
  final AiuiWorkingMode workingMode;

  /// Whether a registration was already attempted in this session.
  final bool registrationAttempted;

  /// The syncer used to switch the server's live graph sessions to a codex.
  ///
  /// `null` disables the mid-conversation switch in Server mode.
  final ServerConfigSync? serverConfigSync;

  /// Opens the server configuration (the setup prompt action).
  final VoidCallback? onSetupServer;

  /// Opens the new-user flow (the create-key action).
  final VoidCallback? onGenerateKey;

  /// Opens the e-mail registration dialog (the register action).
  final VoidCallback? onRegister;

  /// Opens Settings advanced with the Server settings section.
  final VoidCallback? onOpenServerSettings;

  /// Finishes setup by generating a key and showing the "key created" popup.
  final VoidCallback? onFinishSetupKey;

  /// Tries to obtain a token and opens registration when still unregistered.
  final VoidCallback? onFinishSetupRegister;

  /// Reopens the e-mail registration dialog from the pending state.
  final VoidCallback? onFinishSetupAnotherEmail;

  /// Runs the balance top-up action.
  final VoidCallback? onTopUp;

  @override
  State<VoiceChatPage> createState() => _VoiceChatPageState();
}

class _VoiceChatPageState extends State<VoiceChatPage> {
  RouterChatBackend? _backend;
  ChatPresentationModel? _model;
  final PanelUsageController _usage = PanelUsageController();
  final TextEditingController _chatInput = TextEditingController();
  final GlobalKey _composerKey = GlobalKey();
  StreamSubscription<LocalSoundState>? _stateSubscription;
  StreamSubscription<QwenUsageTotals>? _usageSubscription;
  StreamSubscription<QwenConnectionState>? _connectionSubscription;
  Timer? _sessionTimer;
  final ValueNotifier<Duration> _sessionDuration = ValueNotifier<Duration>(
    Duration.zero,
  );
  QwenConnectionState _connection = QwenConnectionState.disconnected;
  ServerStatsController? _serverStats;
  bool _ownsServerStats = false;
  bool _starting = false;
  bool _sessionBusy = false;
  List<String> _order = const <String>[];
  List<String> _hidden = const <String>[];
  List<String> _seen = const <String>[];
  String? _turnKey;
  final AiuiPanelRegistry _panelRegistry = AiuiPanelRegistry();

  @override
  void initState() {
    super.initState();
    _syncPanelState();
    _setupServerStats();
  }

  /// Resolves the account client: the injected controller wins, otherwise the
  /// Qwen proxy origin / Web load origin plus the platform secret source.
  void _setupServerStats() {
    final injected = widget.serverStats;
    if (injected != null) {
      _serverStats = injected;
      _ownsServerStats = false;
      if (injected.snapshot == null &&
          injected.configured &&
          !injected.loading) {
        unawaited(injected.refresh());
      }
      return;
    }
    final controller = ServerStatsController(
      origin: widget.model?.config.proxyOrigin ?? defaultWebOrigin,
      apiToken: createPlatformSecretsProvider().lookup(
        SecretNames.serverApiToken,
      ),
      httpClient: createPlatformHttpClient(),
    );
    _serverStats = controller;
    _ownsServerStats = true;
    unawaited(controller.refresh());
  }

  void _disposeServerStats() {
    if (_ownsServerStats) _serverStats?.dispose();
    _serverStats = null;
    _ownsServerStats = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backend != null) return;
    _backend = RouterChatBackend(
      router: widget.router,
      chat: widget.chat,
      sound: widget.sound,
      model: widget.model,
      aiuiGraph: widget.aiuiGraph,
    );
    _model = ChatPresentationModel(backend: _backend!);
    _model!.addListener(_onConversationChanged);
    _stateSubscription = widget.sound.stateChanges.listen((_) {
      if (mounted) setState(() {});
    });
    _usageSubscription = _backend!.usageChanges.listen(_usage.update);
    _connection = _backend!.connectionState;
    _connectionSubscription = _backend!.connectionChanges.listen(
      _onConnectionChanged,
    );
    if (_connection == QwenConnectionState.connected) _startSessionTimer();
  }

  @override
  void didUpdateWidget(VoiceChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameList(oldWidget.panelOrder, widget.panelOrder) ||
        !_sameList(oldWidget.hiddenPanels, widget.hiddenPanels) ||
        !_sameList(oldWidget.seenPanels, widget.seenPanels)) {
      _syncPanelState();
    }
    if (!identical(oldWidget.serverStats, widget.serverStats)) {
      _disposeServerStats();
      _setupServerStats();
    }
  }

  @override
  void dispose() {
    _disposeServerStats();
    _model?.removeListener(_onConversationChanged);
    _stateSubscription?.cancel();
    _usageSubscription?.cancel();
    _connectionSubscription?.cancel();
    _sessionTimer?.cancel();
    _sessionDuration.dispose();
    _usage.dispose();
    _chatInput.dispose();
    _model?.dispose();
    final backend = _backend;
    if (backend != null) unawaited(backend.dispose());
    super.dispose();
  }

  /// Seeds the local layout from the persisted values.
  ///
  /// The order and hidden lists are resolved against the currently registered
  /// panel ids at build time (the prompt panels appear and disappear with the
  /// account/server state), so stale voice or prompt ids are dropped there.
  void _syncPanelState() {
    _order = widget.panelOrder;
    _hidden = widget.hiddenPanels;
    _seen = widget.seenPanels;
  }

  /// Starts a new turn when the conversation gains a user utterance.
  void _onConversationChanged() {
    final items = _model?.items ?? const <ChatItem>[];
    String? key;
    for (final item in items.reversed) {
      if (item is ChatUserMessageItem) {
        key = 'u:${item.id}';
        break;
      }
      if (item is ChatTranscriptItem && item.isFinal) {
        key = 't:${item.id}';
        break;
      }
    }
    if (key == _turnKey) return;
    _turnKey = key;
    _usage.beginTurn();
  }

  /// Whether the microphone is currently capturing (listening or full-duplex).
  bool get _isRecording {
    final state = widget.sound.state;
    return state == LocalSoundState.listening || state == LocalSoundState.active;
  }

  /// Current connected-session duration.
  Duration get sessionDuration => _sessionDuration.value;

  /// Starts or resets the session clock with the model connection.
  ///
  /// The microphone follows the connection: a live session (`connected`) starts
  /// capture and a dead one (`disconnected`/`error`) stops it — regardless of
  /// whether the user hung up or the server/model closed the session.
  void _onConnectionChanged(QwenConnectionState state) {
    if (!mounted) return;
    final backend = _backend;
    if (state == QwenConnectionState.connected) {
      _startSessionTimer();
      if (backend != null && !_isRecording) {
        unawaited(backend.start());
      }
    } else if (state == QwenConnectionState.disconnected ||
        state == QwenConnectionState.error) {
      _stopSessionTimer();
      // Stop unconditionally: capture may still be in its async start, and
      // the node's stop seam invalidates an in-flight start so a fast server
      // error/disconnect cannot leave the microphone capturing afterwards.
      if (backend != null) {
        unawaited(backend.stop());
      }
    }
    setState(() => _connection = state);
  }

  void _startSessionTimer() {
    _sessionTimer?.cancel();
    _sessionDuration.value = Duration.zero;
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _sessionDuration.value += const Duration(seconds: 1);
    });
  }

  void _stopSessionTimer() {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _sessionDuration.value = Duration.zero;
  }

  /// Fallback threshold when neither the config nor the server publishes one.
  static const int _defaultLowBalanceThresholdMicro = 500000;

  /// Header actions: balance tag, call/hang-up and the host actions.
  List<Widget> _appBarActions(BuildContext context) {
    return <Widget>[
      if (_serverStats != null)
        ListenableBuilder(
          listenable: _serverStats!,
          builder: (context, _) {
            final banner = _balanceBanner(context);
            return banner ?? const SizedBox.shrink();
          },
        ),
      _callButton(context),
      ...widget.actions,
    ];
  }

  /// Compact low-balance/empty tag for the server-graph mode.
  Widget? _balanceBanner(BuildContext context) {
    if (!widget.serverGraphMode) return null;
    final snapshot = _serverStats?.snapshot;
    final raw = snapshot?.balanceMicro;
    if (raw == null) return null;
    final balance = BigInt.tryParse(raw.trim());
    if (balance == null) return null;
    final threshold =
        widget.appConfig?.values.lowBalanceThresholdMicro ??
        snapshot?.lowBalanceThresholdMicro ??
        _defaultLowBalanceThresholdMicro;
    final empty = balance <= BigInt.zero;
    if (!empty && balance >= BigInt.from(threshold)) return null;
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final background = empty
        ? Theme.of(context).colorScheme.error
        : tokens.palette.warning;
    final foreground =
        ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Center(
      child: Container(
        key: const Key('header-balance-banner'),
        margin: EdgeInsetsDirectional.only(end: tokens.spacing.small),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.small,
          vertical: tokens.spacing.extraSmall,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          empty ? l10n.headerBalanceEmpty : l10n.headerLowBalance,
          maxLines: 1,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  /// Whether the server token is available from the stats controller or the
  /// account session.
  bool get _hasToken =>
      (_serverStats?.hasToken ?? false) ||
      widget.accountSession?.apiToken != null;

  /// Whether a call cannot work in the active mode.
  bool get _callImpossible => isCallImpossible(
    workingMode: widget.workingMode,
    serverConfigured: widget.serverConfigured,
    hasToken: _hasToken,
  );

  /// Always-visible handset with the live session duration.
  Widget _callButton(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final connected =
        _connection == QwenConnectionState.connected ||
        _connection == QwenConnectionState.connecting;
    final canConnect = !_callImpossible;
    final color = connected ? scheme.error : tokens.palette.success;
    // When no host action (the popup menu) follows, the button is the last
    // element and needs a clear gap to the app-bar edge.
    final trailingActions = widget.actions.isNotEmpty;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: trailingActions ? tokens.spacing.extraSmall : tokens.spacing.medium,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          IconButton(
            key: const Key('header-call'),
            tooltip: connected ? l10n.chatHangUp : l10n.chatReconnect,
            iconSize: 30,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 38),
            onPressed: canConnect
                ? () => unawaited(connected ? _hangUp() : _reconnect())
                : null,
            icon: Icon(
              connected ? Icons.call_end : Icons.call,
              color: canConnect ? color : null,
            ),
          ),
          if (connected)
            ValueListenableBuilder<Duration>(
              valueListenable: _sessionDuration,
              builder: (context, duration, _) => Text(
                formatSessionDuration(duration),
                key: const Key('header-session-duration'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontSize: 10,
                ),
              ),
            )
          else
            Text(
              l10n.chatReconnect,
              key: const Key('header-connect-label'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontSize: 10,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _toggleVoice() async {
    final backend = _backend;
    if (backend == null || _starting) return;
    final recording = _isRecording;
    setState(() => _starting = true);
    try {
      // The toggle reflects the actual capture state: a running microphone is
      // stopped, anything else starts it. The microphone is never opened by
      // rendering the page (SPEC §9.1).
      if (recording) {
        await backend.stop();
      } else {
        await backend.start();
      }
    } on Object {
      // The node reports capture failures as session.error/state; the page
      // only clears its transient busy flag.
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _hangUp() async {
    final backend = _backend;
    if (backend == null || _sessionBusy) return;
    setState(() => _sessionBusy = true);
    try {
      // Hanging up always stops the microphone, including an in-flight start
      // whose capture state has not reached `listening` yet.
      await backend.stop();
      await backend.hangUp();
    } on Object {
      // The node reports failures as session.error; the panel state remains.
    } finally {
      if (mounted) setState(() => _sessionBusy = false);
    }
  }

  Future<void> _reconnect() async {
    final backend = _backend;
    if (backend == null || _sessionBusy) return;
    setState(() => _sessionBusy = true);
    try {
      final codexId = widget.serverGraphMode ? _sessionCodexId : null;
      await backend.reconnect(codexId: codexId);
      // A fresh connection has a fresh model context: clear the visible
      // history so the new conversation does not merge into stale items.
      _model?.clearConversation();
      // The connection-change handler owns the microphone lifecycle: a
      // successful connect starts it, and an error leaves it off.
    } on Object {
      // The node reports the failure as session.error and the error state.
    } finally {
      if (mounted) setState(() => _sessionBusy = false);
    }
  }

  void _onReorder(List<String> order, List<String> hidden) {
    setState(() => _order = order);
    widget.onPanelsChanged?.call(order, hidden);
  }

  void _onHiddenChange(List<String> order, List<String> hidden) {
    setState(() => _hidden = hidden);
    widget.onPanelsChanged?.call(order, hidden);
  }

  void _onSeenChange(List<String> seen) {
    setState(() => _seen = seen);
    widget.onSeenChange?.call(seen);
  }

  /// Persists a sound device selection through the one `AppConfig`.
  ///
  /// The shared [SoundConfigView] catches a failure and reverts its optimistic
  /// selection, so a refused apply is surfaced instead of silently ignored.
  Future<void> _applySoundConfig(Map<String, Object?> values) async {
    final controller = widget.appConfig?.controller;
    if (controller == null) {
      throw StateError('the configuration is unavailable');
    }
    final applied = await applyAppConfigValues(controller, values);
    if (!applied) {
      throw StateError('the sound setting was not stored');
    }
  }

  /// Codexes offered by the composer's "change codex" menu.
  ///
  /// Server mode lists the built-in default plus the synced `server_config`
  /// codexes; local mode lists the client `codices` definitions. Switching only
  /// exists for the server graph.
  List<({String id, String description})> _codexChoices() {
    final appConfig = widget.appConfig;
    if (appConfig == null) return const <({String id, String description})>[];
    final entries = widget.serverGraphMode
        ? serverCodexEntries(appConfig.serverConfigContent)
        : localCodexEntries(appConfig);
    return <({String id, String description})>[
      if (widget.serverGraphMode &&
          entries.every((entry) => entry.id != serverDefaultCodexId))
        (
          id: serverDefaultCodexId,
          description: aiuiL10n(context).codexServerDefault,
        ),
      for (final entry in entries)
        (id: entry.id, description: entry.description),
    ];
  }

  /// The server default codex from `server_config.selection.codex_id`.
  ///
  /// `null` when unset; this is also the codex sent at session start.
  String? get _serverCodexId {
    final selection = widget.appConfig?.serverConfigContent['selection'];
    if (selection is! Map) return null;
    final id = selection['codex_id'];
    if (id is! String) return null;
    final text = id.trim();
    return text.isEmpty ? null : text;
  }

  /// The `codex_id` query value for the next server session start.
  ///
  /// The server default (`assistant_default`) is omitted: the server applies
  /// it without an explicit query parameter.
  String? get _sessionCodexId {
    final id = _serverCodexId;
    return id == null || id == serverDefaultCodexId ? null : id;
  }

  /// Persists [codexId] as the server default and switches a live session.
  ///
  /// The selection is stored in `server_config.selection.codex_id`, exactly
  /// like the codex editor's "Default codex" dropdown, so the next session
  /// starts with it. A live server graph also gets the ephemeral `use_codex`
  /// switch. A local graph cannot switch mid-conversation, so it only reports
  /// that the feature is server-only.
  Future<void> _selectCodex(String codexId) async {
    final l10n = aiuiL10n(context);
    if (!widget.serverGraphMode) {
      _showMessage(l10n.chatCodexServerOnly);
      return;
    }
    final sync = widget.serverConfigSync;
    final appConfig = widget.appConfig;
    if (sync == null || appConfig == null) {
      _showMessage(l10n.chatCodexSwitchFailed);
      return;
    }
    final content = Map<String, Object?>.from(appConfig.serverConfigContent);
    content['selection'] = <String, Object?>{
      ...?((content['selection'] is Map)
          ? <String, Object?>{
              for (final entry in (content['selection']! as Map).entries)
                '${entry.key}': entry.value,
            }
          : null),
      'codex_id': codexId,
    };
    final ServerConfigSyncResult result;
    try {
      result = await sync.saveAndRefresh(content);
    } on Object {
      if (!mounted) return;
      _showMessage(l10n.chatCodexSwitchFailed);
      return;
    }
    if (!mounted) return;
    switch (result) {
      case ServerConfigSyncFailed(:final error, :final message):
        _showMessage(
          '${l10n.chatCodexSwitchFailed} ${error?.message ?? message}',
        );
        return;
      case ServerConfigSyncSkipped():
        _showMessage(l10n.chatCodexSwitchFailed);
        return;
      case ServerConfigSyncConflict():
        // The shell's conflict dialog presents both sides.
        return;
      case ServerConfigSyncAdopted():
      case ServerConfigSyncUploaded():
        setState(() {});
    }
    if (_connection != QwenConnectionState.connected) {
      _showMessage(l10n.chatCodexSwitched);
      return;
    }
    try {
      final switched = await sync.useCodex(codexId);
      if (!mounted) return;
      _showMessage(
        switched == null ? l10n.chatCodexSwitchFailed : l10n.chatCodexSwitched,
      );
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      _showMessage('${l10n.chatCodexSwitchFailed} ${error.message}');
    } on Object {
      if (!mounted) return;
      _showMessage(l10n.chatCodexSwitchFailed);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final tokens = AiuiTokens.of(context);
    // The composer sits at the very bottom, so lift the toast above it instead
    // of covering the input row and its buttons.
    final composerHeight = _composerKey.currentContext?.size?.height ?? 0.0;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          tokens.spacing.medium,
          0,
          tokens.spacing.medium,
          composerHeight + tokens.spacing.small,
        ),
      ),
    );
  }

  /// Panel descriptors for this page; built-ins override extra registrations.
  ///
  /// The built-in panels go through the same [AiuiPanelRegistry] seam a plugin
  /// uses, so the host, order resolution and persistence treat them uniformly.
  List<AiuiPanelDescriptor> _descriptors(Widget chat, Widget debug) {
    if (_callImpossible) {
      return buildNonVoicePanels(
        serverStats: _serverStats,
        accountSession: widget.accountSession,
        serverConfigured: widget.serverConfigured,
        onSetupServer: widget.onSetupServer ?? () {},
        onGenerateKey: widget.onGenerateKey ?? () {},
        onRegister: widget.onRegister ?? () {},
        onOpenServerSettings: widget.onOpenServerSettings,
        workingMode: widget.workingMode,
        registrationAttempted: widget.registrationAttempted,
        lowBalanceThresholdMicro:
            widget.appConfig?.values.lowBalanceThresholdMicro,
        onFinishSetupKey: widget.onFinishSetupKey,
        onFinishSetupRegister: widget.onFinishSetupRegister,
        onFinishSetupAnotherEmail: widget.onFinishSetupAnotherEmail,
        onTopUp: widget.onTopUp,
      );
    }
    final backend = _backend!;
    final appConfig = widget.appConfig;
    final capturing =
        widget.sound.state == LocalSoundState.listening ||
        widget.sound.state == LocalSoundState.active;
    final soundSettings = appConfig == null
        ? null
        : SoundConfigView(
            backend: widget.sound.backend,
            appConfig: appConfig,
            onApply: _applySoundConfig,
            liveFrames: capturing ? widget.sound.captureFrames : null,
          );
    final registry = _panelRegistry
      ..registerAll(
        widget.panelRegistry?.descriptors ?? const <AiuiPanelDescriptor>[],
      );
    registry
      ..register(
        AiuiPanelDescriptor(
          id: AiuiPanelIds.record,
          kind: AiuiPanelKind.standard,
          title: (l10n) => l10n.panelRecording,
          icon: Icons.mic_none,
          builder: (_) => RecordingPanel(
            state: widget.sound.state,
            pcmStream: widget.sound.captureFrames,
            busy: _starting,
            sessionBusy: _sessionBusy,
            onToggle: _toggleVoice,
            connectionState: backend.connectionState,
            connectionChanges: backend.connectionChanges,
            sessionDuration: _sessionDuration,
            inputTranscripts: backend.inputTranscripts,
            onHangUp: _hangUp,
            onReconnect: _reconnect,
            soundSettings: soundSettings,
            onSoundSettingsClosed: widget.onSoundSettingsClosed,
          ),
        ),
      )
      ..register(
        AiuiPanelDescriptor(
          id: AiuiPanelIds.tokensTurn,
          kind: AiuiPanelKind.standard,
          title: (l10n) => l10n.panelTurnTokens,
          icon: Icons.trending_up,
          builder: (_) => TokenUsagePanel(controller: _usage, turn: true),
        ),
      )
      ..register(
        AiuiPanelDescriptor(
          id: AiuiPanelIds.tokensTotal,
          kind: AiuiPanelKind.standard,
          title: (l10n) => l10n.panelTotalTokens,
          icon: Icons.summarize_outlined,
          builder: (_) => TokenUsagePanel(controller: _usage),
        ),
      );
    // The shared non-voice set supplies `server` (with the Qwen badge here via
    // the connection state) and the setup prompts that currently apply.
    registry.registerAll(
      buildNonVoicePanels(
        serverStats: _serverStats,
        accountSession: widget.accountSession,
        serverConfigured: widget.serverConfigured,
        onSetupServer: widget.onSetupServer ?? () {},
        onGenerateKey: widget.onGenerateKey ?? () {},
        onRegister: widget.onRegister ?? () {},
        onOpenServerSettings: widget.onOpenServerSettings,
        connectionState: backend.connectionState,
        connectionChanges: backend.connectionChanges,
        workingMode: widget.workingMode,
        registrationAttempted: widget.registrationAttempted,
        lowBalanceThresholdMicro:
            widget.appConfig?.values.lowBalanceThresholdMicro,
        onFinishSetupKey: widget.onFinishSetupKey,
        onFinishSetupRegister: widget.onFinishSetupRegister,
        onFinishSetupAnotherEmail: widget.onFinishSetupAnotherEmail,
        onTopUp: widget.onTopUp,
      ),
    );
    // Register after the shared non-voice set so a stored-empty order (the
    // default) follows `defaultOrder`: the MCP panel sits after `server`.
    final hasNonInternalMcp =
        (appConfig?.values.mcpServers.isNotEmpty ?? false) ||
        (widget.mcpStatus?.sources.any((source) => source.name != 'internal') ??
            false);
    if (hasNonInternalMcp) {
      registry.register(
        AiuiPanelDescriptor(
          id: AiuiPanelIds.mcp,
          kind: AiuiPanelKind.standard,
          title: (l10n) => l10n.panelMcp,
          icon: Icons.dns_outlined,
          builder: (_) => McpStatusPanel(
            controller: widget.mcpStatus,
            localServers:
                appConfig?.values.mcpServers ?? const <McpServerSettings>[],
            mcpProvider: widget.mcpProvider,
            connectionChanges: backend.connectionChanges,
          ),
        ),
      );
    }
    if (widget.debugModelEvents) {
      registry.register(
        AiuiPanelDescriptor(
          id: AiuiPanelIds.debug,
          kind: AiuiPanelKind.large,
          anchor: AiuiPanelAnchor.top,
          title: (l10n) => l10n.panelDebug,
          icon: Icons.bug_report_outlined,
          builder: (_) => debug,
        ),
      );
    }
    registry.register(
      AiuiPanelDescriptor(
        id: AiuiPanelIds.chat,
        kind: AiuiPanelKind.large,
        anchor: AiuiPanelAnchor.bottom,
        title: (l10n) => l10n.panelChat,
        icon: Icons.forum_outlined,
        builder: (_) => chat,
      ),
    );
    return registry.descriptors;
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final backend = _backend;
    if (model == null || backend == null) return const SizedBox.shrink();
    final chat = ChatConversation(
      model: model,
      filePicker: widget.filePicker,
      maxWidthPx: widget.maxWidthPx,
      widthPercent: widget.widthPercent,
      applyContentWidth: false,
      controller: _chatInput,
      codexChoices: _codexChoices(),
      selectedCodexId: widget.serverGraphMode ? _serverCodexId : null,
      onCodexSelected: _selectCodex,
      composerKey: _composerKey,
    );
    final debug = ModelEventsPanel(
      modelEvents: backend.modelEvents,
      usageChanges: backend.usageChanges,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.appConfig?.applicationName ?? 'Aiui'),
        actions: _appBarActions(context),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          // The panel set follows the account session (token/state) and the
          // server stats snapshot (balance panel); `serverConfigured` arrives
          // as a new widget value when the shell rebuilds on a configuration
          // change.
          listenable: Listenable.merge(<Listenable?>[
            widget.accountSession,
            _serverStats,
            widget.mcpStatus,
          ]),
          builder: (context, _) {
            final panels = _descriptors(chat, debug);
            final order = resolvePanelOrder(
              storedOrder: _order,
              standardIds: <String>[
                for (final panel in panels)
                  if (panel.isStandard) panel.id,
              ],
            );
            final hidden = resolveHiddenPanels(
              storedHidden: _hidden,
              knownIds: <String>[for (final panel in panels) panel.id],
            );
            return AiuiResponsiveBuilder(
              builder: (context, data) {
                final workspace = AiuiContentWidth(
                  maxWidthPx: widget.maxWidthPx,
                  widthPercent: widget.widthPercent,
                  child: PanelHost(
                    panels: panels,
                    order: order,
                    hidden: hidden,
                    onReorder: (next) => _onReorder(next, hidden),
                    onHiddenChange: (next) => _onHiddenChange(order, next),
                    initialTopHeight: widget.panelTopHeight,
                    initialBottomHeight: widget.panelBottomHeight,
                    onHeightsChanged: widget.onPanelHeightsChanged,
                    initialCollapse: widget.initialCollapse,
                    seenPanels: _seen,
                    onSeenChange: _onSeenChange,
                  ),
                );
                if (!data.isExpanded) return workspace;
                final tokens = data.tokens;
                return Row(
                  // The secondary panel wraps its content height; the panel
                  // host keeps the full height.
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: workspace),
                    Container(
                      key: const Key('chat-secondary-panel'),
                      width: tokens.layout.secondaryPanelWidth,
                      decoration: BoxDecoration(
                        color: tokens.palette.surfaceVariant.withValues(
                          alpha: 0.35,
                        ),
                        border: BorderDirectional(
                          start: BorderSide(
                            color: tokens.palette.outline.withValues(
                              alpha: 0.4,
                            ),
                            width: tokens.geometry.borderWidth,
                          ),
                        ),
                      ),
                      child: ChatSecondaryPanel(
                        model: model,
                        navigation: widget.secondaryPanel,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
