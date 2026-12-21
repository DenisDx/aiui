/// The application shell: the voice or non-voice workspace plus the main menu.
///
/// The home is `VoiceChatPage` when the runtime has a voice graph and
/// `PanelWorkspacePage` otherwise; `ChatPreparedDemoPage` is only the
/// `runtime == null` fallback used by widget tests. The menu provides the
/// required §10.3 configuration actions and the MCP approval screen, and it
/// lists plugin-contributed menu items/screens (SPEC §11.9). Save/load dialogs
/// are thin over [AppConfigController]; the configuration layer performs every
/// validation, diff and commit. All strings come from ARB and plugin labels
/// from their namespaced bundles (§16.5).
library;

import 'dart:async';
import 'dart:convert';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind;

import '../app/bootstrap.dart';
import '../auth/account_session.dart';
import '../auth/mnemonic.dart';
import '../nodes/node_sound_device.dart';
import '../auth/recovery_key_store.dart';
import '../server/aiui_server_client.dart';
import '../server/server_config_sync.dart';
import 'server/voice_recognition_prompt.dart';
import '../settings/app_config_runtime.dart';
import '../settings/app_config_schema.dart';
import '../settings/config_sync_state.dart';
import '../settings/debug_config.dart';
import '../tools/platform_origin.dart';
import '../tools/secrets.dart';
import 'account/email_sent_dialog.dart';
import 'account/key_created_dialog.dart';
import 'account/new_user_flow.dart';
import 'account/recovery_key_entry.dart';
import 'account/recovery_qr_scanner_page.dart';
import 'account/registration_dialog.dart';
import 'account/start_screen.dart';
import 'chat_demo.dart';
import 'codex/codex_screen.dart';
import 'diarization/speaker_recognition_screen.dart';
import 'l10n/l10n.dart';
import 'mcp_servers_page.dart';
import 'panel_workspace.dart';
import 'server/music_files_screen.dart';
import 'server/xiaozhi_authorize_dialog.dart';
import 'server/xiaozhi_devices_screen.dart';
import 'settings_page.dart';
import 'settings_sync_prompt.dart';
import 'theme/aiui_tokens.dart';
import 'ui_content.dart';
import 'voice_chat_page.dart';

/// The application shell widget.
class AiuiShell extends StatefulWidget {
  /// Creates the shell over [runtime]; `null` renders the standalone demo.
  const AiuiShell({super.key, this.runtime});

  /// The assembled application runtime.
  final AiuiRuntime? runtime;

  @override
  State<AiuiShell> createState() => _AiuiShellState();
}

class _AiuiShellState extends State<AiuiShell> {
  AiuiRuntime? get _runtime => widget.runtime;

  AccountSession? _boundSession;
  Listenable? _boundEditor;
  ServerConfigSync? _boundServerConfigSync;
  ConfigSyncState? _boundConfigSyncState;
  bool _startScreenScheduled = false;
  bool _conflictDialogVisible = false;
  bool _configSyncConflictDialogVisible = false;
  String? _configSyncToken;

  /// Session-scoped onboarding flag: true once a registration was attempted.
  bool _registrationAttempted = false;

  /// Keeps the start screen mounted while the onboarding new-user step creates
  /// a recovery key and opens registration on top of it.
  final ValueNotifier<bool> _onboardingKeyGenerated = ValueNotifier<bool>(
    false,
  );

  /// Bumped after a successful Xiaozhi bind so an open device list refetches.
  final ValueNotifier<int> _devicesRevision = ValueNotifier<int>(0);

  /// Coalesced panel-layout saves, keyed by runtime.
  final Map<AiuiRuntime, Timer> _panelSaveTimers = <AiuiRuntime, Timer>{};

  /// Latest pending panel order/hidden/seen values per runtime.
  final Map<AiuiRuntime, _PendingPanelLayout> _pendingPanelSaves =
      <AiuiRuntime, _PendingPanelLayout>{};

  /// Coalesced large-panel height saves, keyed by runtime.
  final Map<AiuiRuntime, Timer> _panelHeightSaveTimers = <AiuiRuntime, Timer>{};

  /// Periodic background re-sync timer, when `sync.check_interval_ms` > 0.
  Timer? _syncCheckTimer;

  /// Interval the current [_syncCheckTimer] was armed with.
  int? _syncCheckIntervalMs;

  @override
  void initState() {
    super.initState();
    _bindAccountServices();
    _bindServerOrigin();
    _bindServerConfigSync();
    _bindConfigSyncState();
    _armSyncCheckTimer();
    _scheduleStartScreen();
  }

  @override
  void didUpdateWidget(AiuiShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.runtime, widget.runtime)) return;
    _cancelPendingPanelSaves();
    _cancelSyncCheckTimer();
    _unbindAccountServices();
    _unbindServerOrigin();
    _unbindServerConfigSync();
    _unbindConfigSyncState();
    _registrationAttempted = false;
    _onboardingKeyGenerated.value = false;
    _bindAccountServices();
    _bindServerOrigin();
    _bindServerConfigSync();
    _bindConfigSyncState();
    _armSyncCheckTimer();
    _scheduleStartScreen();
  }

  @override
  void dispose() {
    _cancelPendingPanelSaves();
    _cancelSyncCheckTimer();
    _unbindAccountServices();
    _unbindServerOrigin();
    _unbindServerConfigSync();
    _unbindConfigSyncState();
    _devicesRevision.dispose();
    _onboardingKeyGenerated.dispose();
    super.dispose();
  }

  /// Cancels all coalesced panel-layout and height writes.
  void _cancelPendingPanelSaves() {
    for (final timer in _panelSaveTimers.values) {
      timer.cancel();
    }
    _panelSaveTimers.clear();
    _pendingPanelSaves.clear();
    for (final timer in _panelHeightSaveTimers.values) {
      timer.cancel();
    }
    _panelHeightSaveTimers.clear();
  }

  /// Schedules one debounced panel order/hidden write per runtime.
  void _schedulePanelSave(
    AiuiRuntime runtime,
    List<String> order,
    List<String> hidden,
  ) {
    _schedulePanelLayoutSave(runtime, order: order, hidden: hidden);
  }

  /// Schedules one debounced seen-panel write per runtime.
  void _scheduleSeenSave(AiuiRuntime runtime, List<String> seen) {
    _schedulePanelLayoutSave(runtime, seen: seen);
  }

  /// Coalesces order/hidden/seen writes into one debounced save per runtime.
  void _schedulePanelLayoutSave(
    AiuiRuntime runtime, {
    List<String>? order,
    List<String>? hidden,
    List<String>? seen,
  }) {
    final pending = _pendingPanelSaves.putIfAbsent(
      runtime,
      _PendingPanelLayout.new,
    );
    if (order != null) pending.order = List<String>.unmodifiable(order);
    if (hidden != null) pending.hidden = List<String>.unmodifiable(hidden);
    if (seen != null) pending.seen = List<String>.unmodifiable(seen);
    _panelSaveTimers.remove(runtime)?.cancel();
    _panelSaveTimers[runtime] = Timer(const Duration(seconds: 1), () {
      _panelSaveTimers.remove(runtime);
      final state = _pendingPanelSaves.remove(runtime);
      if (state == null) return;
      unawaited(
        _savePanelLayout(
          runtime,
          order: state.order,
          hidden: state.hidden,
          seen: state.seen,
        ),
      );
    });
  }

  /// Schedules one debounced large-panel height write per runtime.
  void _schedulePanelHeightSave(
    AiuiRuntime runtime,
    double? top,
    double? bottom,
  ) {
    _panelHeightSaveTimers.remove(runtime)?.cancel();
    _panelHeightSaveTimers[runtime] = Timer(const Duration(seconds: 1), () {
      _panelHeightSaveTimers.remove(runtime);
      unawaited(_savePanelHeights(runtime, top, bottom));
    });
  }

  /// Subscribes the server-stats token and whole-config sync to the session.
  void _bindAccountServices() {
    final session = _runtime?.accountSession;
    if (session == null) return;
    _boundSession = session;
    session.addListener(_syncServerToken);
    session.addListener(_maybeSyncConfig);
    _syncServerToken();
    _maybeSyncConfig();
  }

  void _unbindAccountServices() {
    _boundSession?.removeListener(_syncServerToken);
    _boundSession?.removeListener(_maybeSyncConfig);
    _boundSession = null;
  }

  /// Triggers the whole-config sync once for each new authenticated token.
  void _maybeSyncConfig() {
    final runtime = _runtime;
    final session = runtime?.accountSession;
    final state = runtime?.configSyncState;
    if (runtime == null || session == null || state == null) return;
    final token = session.apiToken?.trim();
    if (session.state != AccountState.active ||
        token == null ||
        token.isEmpty) {
      _configSyncToken = null;
      return;
    }
    if (_configSyncToken == token || state.busy) return;
    _configSyncToken = token;
    unawaited(_runConfigSync(state, runtime));
  }

  Future<void> _runConfigSync(
    ConfigSyncState state,
    AiuiRuntime runtime,
  ) async {
    final result = await state.sync();
    if (!mounted || !result.adopted) return;
    unawaited(runtime.rebuildVoiceGraph());
  }

  /// Fires both server syncs for a user-opened server-facing screen.
  ///
  /// The explicit screen-open sync is never throttled; the background timer
  /// calls the same helper only while no sync is in flight. Both syncs are
  /// non-throwing and no-op when no origin or account token is available.
  void _syncOnScreenOpen() {
    final runtime = _runtime;
    if (runtime == null) return;
    final origin = _resolveServerOrigin(runtime);
    final token = runtime.accountSession?.apiToken?.trim();
    if (origin == null || token == null || token.isEmpty) return;
    final serverSync = runtime.serverConfigSync;
    if (serverSync != null) {
      unawaited(serverSync.sync());
    }
    unawaited(_runConfigSync(runtime.configSyncState, runtime));
  }

  /// Starts or re-arms the background re-sync timer when its interval changes.
  void _armSyncCheckTimer() {
    final runtime = _runtime;
    if (runtime == null) {
      _cancelSyncCheckTimer();
      return;
    }
    final intervalMs = runtime.appConfig.values.syncCheckIntervalMs;
    if (_syncCheckTimer != null && _syncCheckIntervalMs == intervalMs) return;
    _syncCheckTimer?.cancel();
    _syncCheckTimer = null;
    _syncCheckIntervalMs = intervalMs;
    if (intervalMs <= 0) return;
    _syncCheckTimer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) => _onSyncCheckTimerTick(runtime),
    );
  }

  /// Cancels the background re-sync timer.
  void _cancelSyncCheckTimer() {
    _syncCheckTimer?.cancel();
    _syncCheckTimer = null;
    _syncCheckIntervalMs = null;
  }

  /// Skips a background tick while either sync is busy.
  void _onSyncCheckTimerTick(AiuiRuntime runtime) {
    if (!mounted || !identical(runtime, _runtime)) return;
    if (runtime.configSyncState.busy ||
        (runtime.serverConfigSync?.busy ?? false)) {
      return;
    }
    _syncOnScreenOpen();
  }

  /// Subscribes the shell to the whole-config sync state.
  void _bindConfigSyncState() {
    final state = _runtime?.configSyncState;
    if (state == null) return;
    _boundConfigSyncState = state;
    state.addListener(_onConfigSyncStateChanged);
    _maybeShowConfigSyncConflict();
  }

  void _unbindConfigSyncState() {
    _boundConfigSyncState?.removeListener(_onConfigSyncStateChanged);
    _boundConfigSyncState = null;
  }

  void _onConfigSyncStateChanged() {
    if (mounted) setState(() {});
    _maybeShowConfigSyncConflict();
  }

  /// Presents the conflict popup once while a whole-config conflict is pending.
  void _maybeShowConfigSyncConflict() {
    final state = _boundConfigSyncState;
    if (state == null || !mounted) return;
    if (state.pendingConflict == null || _configSyncConflictDialogVisible) {
      return;
    }
    _configSyncConflictDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _configSyncConflictDialogVisible = false;
        return;
      }
      unawaited(_showConfigSyncConflict(state));
    });
  }

  Future<void> _showConfigSyncConflict(ConfigSyncState state) async {
    final conflict = state.pendingConflict;
    if (conflict == null || !mounted) {
      _configSyncConflictDialogVisible = false;
      return;
    }
    try {
      final choice = await showConfigSyncConflictDialog(context);
      if (!mounted) return;
      final resolved = choice == ConfigSyncConflictChoice.replaceServer
          ? await state.replaceServer()
          : await state.takeServer();
      if (!mounted) return;
      if (resolved) {
        unawaited(_runtime?.rebuildVoiceGraph() ?? Future<void>.value());
      } else {
        final l10n = aiuiL10n(context);
        final error = state.lastResult?.error;
        final message =
            error?.message ??
            state.lastResult?.message ??
            l10n.settingsRestoreFailed;
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      _configSyncConflictDialogVisible = false;
    }
    if (!mounted) return;
    // A different conflict may replace the one just answered; cancelling with
    // X resolves (takes the server copy), so the same object is not repeated.
    final next = state.pendingConflict;
    if (next != null && !identical(next, conflict)) {
      _maybeShowConfigSyncConflict();
    }
  }

  /// Follows the one `AppConfig` so a server-address edit re-points the live
  /// account session and stats controller.
  ///
  /// Mirrors the app root (`main.dart`): the editor is the change source, and
  /// the effective values are read from the runtime on every notification.
  void _bindServerOrigin() {
    _bindConfigEditor();
    _syncServerOrigin();
  }

  /// Keeps the shell subscribed to the current configuration editor.
  ///
  /// [AppConfigRuntime.controller] can be absent at first or be replaced when
  /// an unusable document is repaired; binding only in [initState] would leave
  /// the shell listening to a stale or missing editor, so config loads and
  /// syncs would not recompute the menu.
  void _bindConfigEditor() {
    final editor = _runtime?.appConfig.controller?.editor;
    if (identical(editor, _boundEditor)) return;
    _boundEditor?.removeListener(_onConfigEditorChanged);
    _boundEditor = editor;
    editor?.addListener(_onConfigEditorChanged);
  }

  void _unbindServerOrigin() {
    _boundEditor?.removeListener(_onConfigEditorChanged);
    _boundEditor = null;
  }

  void _onConfigEditorChanged() {
    _bindConfigEditor();
    _syncServerOrigin();
    _armSyncCheckTimer();
    if (mounted) setState(() {});
  }

  /// Builds a bearer client for account-scoped server requests, or `null` when
  /// no origin or account token is available.
  AiuiServerClient? _serverAssetClient(AiuiRuntime runtime) {
    final origin = _resolveServerOrigin(runtime);
    final token = runtime.accountSession?.apiToken?.trim();
    if (origin == null || token == null || token.isEmpty) return null;
    try {
      return AiuiServerClient(
        origin: origin,
        apiToken: token,
        httpClient: runtime.httpClient,
      );
    } on ArgumentError {
      return null;
    }
  }

  /// Re-resolves the account/stats server origin from the CURRENT config.
  ///
  /// The precedence is the bootstrap one (`bootstrap.dart`): debug
  /// `server_base_url` (debug builds only) → `server.endpoint` → the Web load
  /// origin. Both services use the same helpers, so a Settings edit applies
  /// without restarting the app. A `null` resolution (native, no endpoint)
  /// keeps the last working target instead of disabling the session silently.
  void _syncServerOrigin() {
    final runtime = _runtime;
    if (runtime == null) return;
    final origin = _resolveServerOrigin(runtime);
    if (origin == null) return;
    runtime.accountSession?.setOrigin(origin);
    runtime.serverStats?.setOrigin(origin);
  }

  Uri? _resolveServerOrigin(AiuiRuntime runtime) {
    final values = runtime.appConfig.values;
    final debugOrigin = runtime.appConfig.options.debugFeaturesEnabled
        ? parseDebugServerOrigin(values.debugServerBaseUrl)
        : null;
    return debugOrigin ??
        parseServerEndpoint(values.serverEndpoint) ??
        defaultWebOrigin;
  }

  /// Applies the active session token, or the debug secret as a fallback.
  ///
  /// The debug Web build carries `AIUI_SERVER_API_TOKEN` through the resolved
  /// secrets, not the environment, so the panel uses the same fallback the Qwen
  /// proxy does. Once the account becomes active its token replaces it.
  void _syncServerToken() {
    final runtime = _runtime;
    final stats = runtime?.serverStats;
    if (runtime == null || stats == null) return;
    final token =
        runtime.accountSession?.apiToken ??
        runtime.secrets.lookup(SecretNames.serverApiToken);
    stats.setApiToken(token);
  }

  /// Subscribes the shell to the `server_config` sync.
  ///
  /// [ServerConfigSync] is a [ChangeNotifier] whose `pendingConflict` drives
  /// the conflict dialog and whose successful adopt/upload notifications mark
  /// the branch changed, so the shell recomputes the speakers menu and other
  /// server-config-driven UI. The immediate check covers a conflict the
  /// startup sync raised before the shell began listening.
  void _bindServerConfigSync() {
    final sync = _runtime?.serverConfigSync;
    if (sync == null) return;
    _boundServerConfigSync = sync;
    sync.addListener(_onServerConfigSyncChanged);
    _maybeShowServerConfigConflict();
  }

  void _unbindServerConfigSync() {
    _boundServerConfigSync?.removeListener(_onServerConfigSyncChanged);
    _boundServerConfigSync = null;
  }

  void _onServerConfigSyncChanged() {
    if (mounted) setState(() {});
    _maybeShowServerConfigConflict();
  }

  /// Presents the conflict dialog once while a conflict is pending.
  ///
  /// The post-frame insert lets the shell be built by the time the dialog is
  /// pushed; [_conflictDialogVisible] blocks duplicate dialogs even when a
  /// notification arrives before the callback runs.
  void _maybeShowServerConfigConflict() {
    final sync = _boundServerConfigSync;
    if (sync == null || !mounted) return;
    if (sync.pendingConflict == null || _conflictDialogVisible) return;
    _conflictDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _conflictDialogVisible = false;
        return;
      }
      unawaited(_showServerConfigConflict(sync));
    });
  }

  /// Shows the conflict dialog and applies the user's resolution.
  ///
  /// `useDevice`/`useServer` own the upload/adopt and clear `pendingConflict`
  /// when they succeed; cancelling leaves the conflict unresolved, so the next
  /// sync notification can ask again.
  Future<void> _showServerConfigConflict(ServerConfigSync sync) async {
    final conflict = sync.pendingConflict;
    if (conflict == null || !mounted) {
      _conflictDialogVisible = false;
      return;
    }
    try {
      final choice = await showServerConfigConflictDialog(context, conflict);
      if (!mounted) return;
      switch (choice) {
        case ServerConfigConflictChoice.useDevice:
          await sync.useDevice(conflict);
        case ServerConfigConflictChoice.useServer:
          await sync.useServer(conflict);
        case null:
          break;
      }
    } finally {
      _conflictDialogVisible = false;
    }
    if (!mounted) return;
    // A different conflict may have replaced the one just answered while the
    // dialog was open; cancelling leaves the same object, so it is not repeated.
    final next = sync.pendingConflict;
    if (next != null && !identical(next, conflict)) {
      _maybeShowServerConfigConflict();
    }
  }

  /// Shows the "no recovery key" start screen once, after the first frame.
  ///
  /// [StartScreen] itself hides when the session or the store already has a key;
  /// the scheduled guard keeps it from reopening after the user dismisses it.
  /// The store check here avoids a visible flash while the bootstrap restore is
  /// still completing, and a returning user with a stored key never sees it.
  void _scheduleStartScreen() {
    final runtime = _runtime;
    if (_startScreenScheduled ||
        runtime == null ||
        runtime.accountSession == null) {
      return;
    }
    _startScreenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // One event-loop turn after the first frame: the start screen is a modal
      // decision, so it is inserted after any confirmation the main content
      // raised during its own first frame and therefore appears on top.
      unawaited(
        Future<void>.delayed(Duration.zero).then((_) {
          if (mounted) return _showStartScreenIfNeeded();
        }),
      );
    });
  }

  Future<void> _showStartScreenIfNeeded() async {
    final runtime = _runtime;
    if (runtime == null || !mounted) return;
    final session = runtime.accountSession;
    if (session == null) return;
    var stored = false;
    try {
      stored = await runtime.recoveryKeyStore.isConfigured;
    } on Object {
      // An unreadable document must not silently claim a key exists; the start
      // screen's own actions surface the store error.
      stored = false;
    }
    if (!mounted || session.hasRecoveryKey || stored) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final route = ModalRoute.of(dialogContext);
        void dismiss() {
          final navigator = Navigator.of(dialogContext);
          if (route == null) {
            navigator.maybePop();
          } else if (route.isCurrent) {
            navigator.pop();
          } else if (route.isActive) {
            // A nested flow (new user / key entry) is on top; remove only the
            // start screen so that flow stays visible.
            navigator.removeRoute(route);
          }
        }

        Future<void> closeStartIfKey() async {
          if (mounted && session.hasRecoveryKey) dismiss();
        }

        return ValueListenableBuilder<bool>(
          valueListenable: _onboardingKeyGenerated,
          builder: (context, onboardingKey, _) => StartScreen(
            session: session,
            store: runtime.recoveryKeyStore,
            allowWithKey: onboardingKey,
            onClose: dismiss,
            onHidden: dismiss,
            onSelectLocale: _setLocale,
            onNewUser: () => unawaited(
              _openNewUser(
                session,
                runtime.recoveryKeyStore,
                onCompleted: dismiss,
              ),
            ),
            onEnterRecoveryKey: () => unawaited(
              _openRecoveryKeyEntry(
                session,
                runtime.recoveryKeyStore,
              ).then((_) => closeStartIfKey()),
            ),
            onScanQr: () => unawaited(
              _openRecoveryQrScan(
                session,
                runtime.recoveryKeyStore,
              ).then((_) => closeStartIfKey()),
            ),
            onLoadConfig: () => unawaited(_loadConfiguration(runtime)),
          ),
        );
      },
    );
  }

  /// Onboarding "new user": creates a key silently, then opens registration.
  ///
  /// The start screen stays mounted behind the registration dialog so a cancel
  /// returns to that previous step; [onCompleted] dismisses it once the
  /// onboarding flow finishes or a registration attempt has been made.
  Future<void> _openNewUser(
    AccountSession session,
    RecoveryKeyStore store, {
    VoidCallback? onCompleted,
  }) async {
    _onboardingKeyGenerated.value = true;
    try {
      final words = generateMnemonic();
      await store.save(words);
      if (!mounted) return;
      session.useMnemonic(mnemonicToString(words));
    } on Object {
      _onboardingKeyGenerated.value = false;
      if (!mounted) return;
      _showSnack(aiuiL10n(context).accountKeySaveFailed);
      return;
    }
    if (!mounted) return;
    await _openRegistration(
      session,
      store,
      onboarding: true,
      onCompleted: onCompleted,
    );
  }

  /// Records the first registration attempt of this session.
  void _markRegistrationAttempted() {
    if (_registrationAttempted) return;
    if (!mounted) {
      _registrationAttempted = true;
      return;
    }
    setState(() => _registrationAttempted = true);
  }

  /// Opens the e-mail registration dialog.
  ///
  /// In [onboarding] mode the dialog omits the header close icon and shows the
  /// "view your current key" line until the first register attempt; cancelling
  /// before an attempt returns to the start screen, cancelling after one or a
  /// successful hand-off calls [onCompleted]. With [showEmailSentDialog] false
  /// the host leaves the "letter sent" state to the finish-setup panel instead
  /// of opening the separate confirmation dialog.
  Future<void> _openRegistration(
    AccountSession session,
    RecoveryKeyStore store, {
    bool onboarding = false,
    bool showEmailSentDialog = true,
    VoidCallback? onCompleted,
  }) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      void closeDialog() {
        Navigator.of(dialogContext).pop();
        if (onboarding && _registrationAttempted) onCompleted?.call();
      }

      final isOnboarding = onboarding && !_registrationAttempted;
      return RegistrationDialog(
        session: session,
        onboarding: isOnboarding,
        onClose: closeDialog,
        onSelectLocale: _setLocale,
        onEnterRecoveryKey: () =>
            unawaited(_openRecoveryKeyEntry(session, store)),
        onViewCurrentKey: isOnboarding
            ? () => unawaited(_openCurrentKeyFlow(session, store))
            : null,
        onRegisterAttempt: _markRegistrationAttempted,
        onEmailSent: (email) {
          Navigator.of(dialogContext).pop();
          if (onboarding) onCompleted?.call();
          if (!showEmailSentDialog || !mounted) return;
          unawaited(
            showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (emailContext) => EmailSentDialog(
                email: email,
                onClose: () => Navigator.of(emailContext).pop(),
                onSelectLocale: _setLocale,
              ),
            ),
          );
        },
      );
    },
  );

  /// Shows the current stored recovery key in the New Recovery Key window.
  Future<void> _openCurrentKeyFlow(
    AccountSession session,
    RecoveryKeyStore store,
  ) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => NewUserFlow(
      session: session,
      store: store,
      viewExisting: true,
      onClose: () => Navigator.of(dialogContext).pop(),
      onSelectLocale: _setLocale,
    ),
  );

  Future<void> _openNewUserFlow(
    AccountSession session,
    RecoveryKeyStore store,
  ) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => NewUserFlow(
      session: session,
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
      onSelectLocale: _setLocale,
      onConfigureServer: _openSettingsFromAccount,
      onExternalConfig: _openSettingsFromAccount,
      onEnterRecoveryKey: () =>
          unawaited(_openRecoveryKeyEntry(session, store)),
    ),
  );

  Future<void> _openRecoveryKeyEntry(
    AccountSession session,
    RecoveryKeyStore store,
  ) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => RecoveryKeyEntry(
      session: session,
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
      onSelectLocale: _setLocale,
      onCompleted: (message) {
        Navigator.of(dialogContext).pop();
        if (message != null && message.isNotEmpty) _showSnack(message);
      },
    ),
  );

  /// Scans a recovery-key QR code and signs in with the decoded phrase.
  ///
  /// Unlike the 12-word flow this installs the key immediately: the start
  /// screen hides itself once the session has a key, and the login only
  /// verifies the account (best effort, no blocking UI).
  Future<void> _openRecoveryQrScan(
    AccountSession session,
    RecoveryKeyStore store,
  ) async {
    final words = await scanRecoveryQrCode(context);
    if (words == null || !mounted) return;
    try {
      await store.save(words);
    } on Object {
      if (!mounted) return;
      _showSnack(aiuiL10n(context).accountKeySaveFailed);
      return;
    }
    session.useMnemonic(mnemonicToString(words));
    // The start screen hides itself once the session has a key; logging in
    // verifies the account (mirror RecoveryKeyEntry._submit's checked box).
    await session.login();
  }

  /// Shows [message] as a snack bar on the shell's scaffold, if there is one.
  void _showSnack(String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Persists a manual UI-language choice through the one `AppConfig`.
  ///
  /// Mirrors the settings page's locale dropdown: `ui.localization.mode` becomes
  /// `manual` and `ui.localization.selected_locale` carries the BCP-47 tag. The
  /// root application re-resolves the locale on the resulting config change, so
  /// the open account dialogs switch language live.
  Future<void> _setLocale(String tag) async {
    final controller = _runtime?.appConfig.controller;
    if (controller == null) return;
    try {
      final storedTree =
          controller.editor.snapshot?.storedTree ??
          (await controller.editor.load()).storedTree;
      final operations = <AisetOperation>[];
      for (final ancestor in const <String>['/ui', '/ui/localization']) {
        if (!_pointerExists(storedTree, ancestor)) {
          operations.add(
            AisetOperation(
              kind: AisetOperationKind.set,
              path: ancestor,
              valueText: '{}',
            ),
          );
        }
      }
      operations
        ..add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/localization/mode',
            valueText: jsonEncode('manual'),
          ),
        )
        ..add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/localization/selected_locale',
            valueText: jsonEncode(tag),
          ),
        );
      await controller.editor.stageOperations(operations);
      await controller.editor.applyPending();
    } on Object {
      // A failed write keeps the last working language; the next selection
      // retries through the same pipeline.
    }
  }

  /// Closes the account dialogs and opens the Settings screen.
  ///
  /// The "configure server now" notice action reaches this through the
  /// no-server dialog; `popUntil(isFirst)` removes the notice, the onboarding
  /// flow and the start screen before the settings route is pushed.
  void _openSettingsFromAccount() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(_onMenuSelected('settings'));
  }

  /// Opens the Settings screen, optionally in advanced mode with the Server
  /// settings section expanded.
  Future<void> _openSettingsScreen({
    SettingsMode initialMode = SettingsMode.basic,
    bool expandServer = false,
  }) async {
    final runtime = _runtime;
    if (runtime == null || !mounted) return;
    final sound = runtime.voiceGraph?.sound;
    // The registered platform backend is available even before a voice graph
    // exists, so the Sound section can always help fix a microphone problem.
    final audioBackend = runtime.audioBackend;
    final capturing =
        sound != null &&
        (sound.state == LocalSoundState.listening ||
            sound.state == LocalSoundState.active);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SettingsScreen(
          appConfig: runtime.appConfig,
          registry: runtime.registry,
          filePicker: runtime.configFilePicker,
          audioBackend: audioBackend,
          microphoneFrames: capturing ? sound.captureFrames : null,
          accountSession: runtime.accountSession,
          recoveryKeyStore: runtime.recoveryKeyStore,
          serverConfigSync: runtime.serverConfigSync,
          configSyncState: runtime.configSyncState,
          resolveServerOrigin: () => _resolveServerOrigin(runtime),
          resolveApiToken: () => runtime.accountSession?.apiToken,
          httpClient: runtime.httpClient,
          onSettingsRestored: () => unawaited(runtime.rebuildVoiceGraph()),
          onDeleteAll: () => _deleteAllLocalData(runtime),
          onSaveConfiguration: () => _saveConfiguration(runtime),
          onLoadConfiguration: () => _loadConfiguration(runtime),
          initialMode: initialMode,
          expandServer: expandServer,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
    // A Settings visit may have changed the graph-relevant configuration
    // (`nodes`, the Qwen model/workspace, …). The runtime no-ops when nothing
    // changed, so merely opening and closing Settings never closes a live
    // model session.
    unawaited(runtime.rebuildVoiceGraph());
  }

  /// Closes transient dialogs, then opens advanced Settings with the Server
  /// settings section expanded (the network-error action).
  void _openSettingsAdvancedServer() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(
      _openSettingsScreen(
        initialMode: SettingsMode.advanced,
        expandServer: true,
      ),
    );
  }

  /// Opens the new-user (recovery-key creation) flow from the workspace prompt.
  ///
  /// A runtime without an account session cannot create a key; the prompt is
  /// not shown then, but the callback falls back to the server settings.
  void _createRecoveryKey(AiuiRuntime runtime) {
    final session = runtime.accountSession;
    if (session == null) {
      _openSettingsFromAccount();
      return;
    }
    unawaited(_openNewUserFlow(session, runtime.recoveryKeyStore));
  }

  /// Opens the e-mail registration dialog from the workspace prompt.
  ///
  /// A runtime without an account session has nothing to register; the action
  /// falls back to the server settings.
  void _registerAccount(AiuiRuntime runtime) {
    final session = runtime.accountSession;
    if (session == null) {
      _openSettingsFromAccount();
      return;
    }
    unawaited(_openRegistration(session, runtime.recoveryKeyStore));
  }

  /// Generates and saves a fresh key for the finish-setup panel, then shows
  /// the "key created" popup with a view-key link and Continue.
  Future<void> _createSetupKey(AiuiRuntime runtime) async {
    final session = runtime.accountSession;
    if (session == null) {
      _openSettingsFromAccount();
      return;
    }
    try {
      final words = generateMnemonic();
      await runtime.recoveryKeyStore.save(words);
      if (!mounted) return;
      session.useMnemonic(mnemonicToString(words));
    } on Object {
      if (!mounted) return;
      _showSnack(aiuiL10n(context).accountKeySaveFailed);
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => KeyCreatedDialog(
        onClose: () => Navigator.of(dialogContext).pop(),
        onViewKey: () =>
            unawaited(_openCurrentKeyFlow(session, runtime.recoveryKeyStore)),
        onSelectLocale: _setLocale,
      ),
    );
  }

  /// Tries to obtain a token for the finish-setup action; when the key is
  /// still unregistered it opens the e-mail registration dialog.
  Future<void> _finishSetupRegister(AiuiRuntime runtime) async {
    final session = runtime.accountSession;
    if (session == null) {
      _openSettingsFromAccount();
      return;
    }
    if (session.busy) return;
    await session.refresh();
    if (!mounted) return;
    if (session.apiToken != null || session.state == AccountState.active) {
      return;
    }
    if (session.state == AccountState.unregistered) {
      await _openRegistrationForSetup(runtime);
    }
  }

  /// Opens the e-mail registration dialog without the separate "letter sent"
  /// window, so the finish-setup panel can show that state itself.
  Future<void> _openRegistrationForSetup(AiuiRuntime runtime) async {
    final session = runtime.accountSession;
    if (session == null) return;
    await _openRegistration(
      session,
      runtime.recoveryKeyStore,
      showEmailSentDialog: false,
    );
  }

  /// Shows the platform-stub message for the balance top-up action.
  void _showTopUpStub() {
    if (!mounted) return;
    _showSnack(aiuiL10n(context).balanceTopUpDebugStub);
  }

  /// Whether the speaker-recognition screen is reachable from the menu.
  ///
  /// Shown when either the local `diarization.enabled` toggle or the server
  /// `voice_recognition.enabled` toggle in the synced server config is on.
  bool _speakerRecognitionEnabled(AiuiRuntime runtime) =>
      runtime.appConfig.values.diarizationEnabled ||
      voiceRecognitionEnabledInServerConfig(
        runtime.appConfig.serverConfigContent,
      );

  List<Widget> _appBarActions() {
    final runtime = _runtime;
    if (runtime == null) return const <Widget>[];
    // In the expanded layout the secondary panel already exposes every menu
    // action (settings, save, load, MCP and plugin screens), so the popup
    // button would only duplicate it.
    final tokens = AiuiTokens.of(context);
    final width = MediaQuery.sizeOf(context).width;
    if (tokens.layout.breakpointFor(width) == AiuiBreakpoint.expanded) {
      return const <Widget>[];
    }
    final l10n = aiuiL10n(context);
    final locale = Localizations.localeOf(context);
    final catalog = PluginLocalizationCatalog(
      runtime.registry.localizationBundles,
    );
    return <Widget>[
      MenuAnchor(
        menuChildren: <Widget>[
          MenuItemButton(
            key: const Key('aiui-menu-settings'),
            leadingIcon: const Icon(Icons.settings_outlined),
            onPressed: () => unawaited(_onMenuSelected('settings')),
            child: Text(l10n.menuSettings),
          ),
          MenuItemButton(
            key: const Key('aiui-menu-save'),
            leadingIcon: const Icon(Icons.save_outlined),
            onPressed: () => unawaited(_onMenuSelected('save')),
            child: Text(l10n.menuSave),
          ),
          MenuItemButton(
            key: const Key('aiui-menu-load'),
            leadingIcon: const Icon(Icons.folder_open_outlined),
            onPressed: () => unawaited(_onMenuSelected('load')),
            child: Text(l10n.menuLoad),
          ),
          MenuItemButton(
            key: const Key('aiui-menu-codices'),
            leadingIcon: const Icon(Icons.menu_book_outlined),
            onPressed: () => unawaited(_onMenuSelected('codices')),
            child: Text(l10n.menuCodices),
          ),
          MenuItemButton(
            key: const Key('aiui-menu-mcp'),
            leadingIcon: const Icon(Icons.hub_outlined),
            onPressed: () => unawaited(_onMenuSelected('mcp')),
            child: Text(l10n.menuMcp),
          ),
          if (_speakerRecognitionEnabled(runtime))
            MenuItemButton(
              key: const Key('aiui-menu-speakers'),
              leadingIcon: const Icon(Icons.record_voice_over_outlined),
              onPressed: () => unawaited(_onMenuSelected('speakers')),
              child: Text(l10n.menuSpeakers),
            ),
          SubmenuButton(
            key: const Key('aiui-menu-server'),
            leadingIcon: const Icon(Icons.dns_outlined),
            menuChildren: <Widget>[
              MenuItemButton(
                key: const Key('aiui-menu-server-devices'),
                leadingIcon: const Icon(Icons.speaker_outlined),
                onPressed: () => _openServerDevices(runtime),
                child: Text(l10n.serverDevicesTitle),
              ),
              MenuItemButton(
                key: const Key('aiui-menu-server-authorize'),
                leadingIcon: const Icon(Icons.add_circle_outline),
                onPressed: () => _openServerAuthorize(runtime),
                child: Text(l10n.serverAuthorizeTitle),
              ),
              MenuItemButton(
                key: const Key('aiui-menu-server-music'),
                leadingIcon: const Icon(Icons.library_music_outlined),
                onPressed: () => _openServerMusic(runtime),
                child: Text(l10n.serverMusicTitle),
              ),
            ],
            child: Text(l10n.menuServer),
          ),
          if (runtime.registry.menuItems.isNotEmpty) const Divider(height: 1),
          for (final item in runtime.registry.menuItems)
            MenuItemButton(
              key: Key('aiui-menu-${item.id}'),
              leadingIcon: const Icon(Icons.extension_outlined),
              onPressed: () =>
                  unawaited(_onMenuSelected('route:${item.route}')),
              child: Text(
                catalog.label(item.labelKey, locale, fallback: item.id),
              ),
            ),
        ],
        builder: (context, controller, _) => IconButton(
          key: const Key('aiui-menu'),
          icon: const Icon(Icons.menu),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
        ),
      ),
    ];
  }

  /// Opens the bound Xiaozhi device list.
  Future<void> _openServerDevices(AiuiRuntime runtime) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => XiaozhiDevicesScreen(
            origin: _resolveServerOrigin(runtime),
            tokenProvider: () => _runtime?.accountSession?.apiToken,
            httpClient: runtime.httpClient,
            tokenRefresher: () =>
                _runtime?.accountSession?.refreshForRetry() ??
                Future<String?>.value(null),
            refreshSignal: _devicesRevision,
            serverConfigSync: runtime.serverConfigSync,
            serverConfigContent: () => runtime.appConfig.serverConfigContent,
          ),
        ),
      );

  /// Closes the authorize dialog and prompt, then opens the speakers screen.
  void _popAndOpenSpeakers(AiuiRuntime runtime) {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(_onMenuSelected('speakers'));
  }

  /// Closes the authorize dialog and prompt, then opens advanced Settings.
  void _popAndOpenSettings(AiuiRuntime runtime) {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(_openSettingsScreen(initialMode: SettingsMode.advanced));
  }

  /// Opens the Xiaozhi authorize dialog and refreshes an open list after bind.
  Future<void> _openServerAuthorize(AiuiRuntime runtime) =>
      showXiaozhiAuthorizeDialog(
        context,
        origin: _resolveServerOrigin(runtime),
        tokenProvider: () => _runtime?.accountSession?.apiToken,
        httpClient: runtime.httpClient,
        tokenRefresher: () =>
            _runtime?.accountSession?.refreshForRetry() ??
            Future<String?>.value(null),
        onBound: () => _devicesRevision.value += 1,
        serverConfigSync: runtime.serverConfigSync,
        serverConfigContent: () => runtime.appConfig.serverConfigContent,
        onOpenSpeakers: () => _popAndOpenSpeakers(runtime),
        onOpenRecognitionSettings: () => _popAndOpenSettings(runtime),
      );

  /// Opens the uploaded recordings catalog.
  Future<void> _openServerMusic(AiuiRuntime runtime) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => MusicFilesScreen(
            origin: _resolveServerOrigin(runtime),
            tokenProvider: () => _runtime?.accountSession?.apiToken,
            httpClient: runtime.httpClient,
            tokenRefresher: () =>
                _runtime?.accountSession?.refreshForRetry() ??
                Future<String?>.value(null),
            filePicker: runtime.multiFilePicker,
          ),
        ),
      );

  Future<void> _onMenuSelected(String value) async {
    final runtime = _runtime;
    if (runtime == null || !mounted) return;
    if (const <String>{
      'settings',
      'codices',
      'mcp',
      'speakers',
      'server-devices',
      'server-authorize',
    }.contains(value)) {
      _syncOnScreenOpen();
    }
    if (value == 'settings') {
      await _openSettingsScreen();
      return;
    }
    if (value == 'codices') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => CodexScreen(
            appConfig: runtime.appConfig,
            serverConfigSync: runtime.serverConfigSync,
            accountSession: runtime.accountSession,
            serverGraphMode: runtime.voiceGraph?.aiuiGraph != null,
            filePicker: runtime.chatFilePicker,
          ),
        ),
      );
      return;
    }
    if (value == 'mcp') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => McpServersScreen(appConfig: runtime.appConfig),
        ),
      );
      return;
    }
    if (value == 'speakers') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => SpeakerRecognitionScreen(
            appConfig: runtime.appConfig,
            serverClient: _serverAssetClient(runtime),
            serverConfigSync: runtime.serverConfigSync,
            configSyncState: runtime.configSyncState,
            audioBackend: runtime.audioBackend,
            embeddingServiceLoader: runtime.ensureSpeakerEmbeddingService,
          ),
        ),
      );
      return;
    }
    if (value == 'server-devices') {
      await _openServerDevices(runtime);
      return;
    }
    if (value == 'server-authorize') {
      await _openServerAuthorize(runtime);
      return;
    }
    if (value == 'server-music') {
      await _openServerMusic(runtime);
      return;
    }
    if (value == 'save') {
      await _saveConfiguration(runtime);
      return;
    }
    if (value == 'load') {
      await _loadConfiguration(runtime);
      return;
    }
    if (value.startsWith('route:')) {
      await _openPluginScreen(runtime, value.substring('route:'.length));
    }
  }

  /// Wipes every local device item the settings danger zone promises to remove.
  ///
  /// Best-effort and sequential: the recovery key, the account session (key and
  /// token), the task store, the memory store, then the configuration reset to
  /// the empty first-run skeleton. Each step is attempted even when an earlier
  /// one fails; failures are collected and reported, never thrown. The task
  /// store is cleared record by record (its interface has no clear-all). The
  /// method never logs or renders the recovery key.
  Future<void> _deleteAllLocalData(AiuiRuntime runtime) async {
    final failures = <String>[];
    try {
      await runtime.recoveryKeyStore.clear();
    } on Object catch (error) {
      failures.add('recovery key (${error.runtimeType})');
    }
    try {
      runtime.accountSession?.clearRecoveryKey();
    } on Object catch (error) {
      failures.add('account session (${error.runtimeType})');
    }
    try {
      // No clear-all on [TaskStore]; discard every record instead.
      for (final record in await runtime.taskStore.records()) {
        await runtime.taskStore.discard(record.taskId);
      }
    } on Object catch (error) {
      failures.add('tasks (${error.runtimeType})');
    }
    try {
      await runtime.memoryStore.clear();
    } on Object catch (error) {
      failures.add('memory (${error.runtimeType})');
    }
    final controller = runtime.appConfig.controller;
    if (controller != null) {
      try {
        // The cleanest existing reset path: replace the document with the same
        // empty skeleton a confirmed first run stores, through the ordinary
        // review/commit pipeline (no second commit site).
        final skeleton = AppConfigSchema.skeletonSource(
          includeBraveTools: runtime.appConfig.options.braveToolsIncluded,
          pluginIds: <String>[
            for (final contribution
                in runtime.appConfig.options.pluginContributions)
              contribution.pluginId,
          ],
          toolNames: runtime.appConfig.options.toolNames,
        );
        final result = await controller.loadText(skeleton);
        if (!result.stored) {
          failures.add(result.failureMessage ?? 'settings');
        }
      } on Object catch (error) {
        failures.add('settings (${error.runtimeType})');
      }
    }
    if (!mounted) return;
    // Return to the fresh state: close the settings route and re-offer the
    // start screen now that the device holds no recovery key.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (failures.isNotEmpty) {
      final l10n = aiuiL10n(context);
      await _showMessage(
        l10n.deleteAllTitle,
        l10n.deleteAllFailed(failures.join('; ')),
      );
      if (!mounted) return;
    }
    _startScreenScheduled = false;
    await _showStartScreenIfNeeded();
  }

  Future<void> _saveConfiguration(AiuiRuntime runtime) async {
    final l10n = aiuiL10n(context);
    final controller = runtime.appConfig.controller;
    if (controller == null) {
      await _showMessage(
        l10n.dialogConfigUnavailableTitle,
        runtime.appConfig.failureMessage ??
            l10n.dialogConfigUnavailableSaveMessage,
      );
      return;
    }
    final revision = controller.revision;
    final export = await controller.exportTo(runtime.configFilePicker);
    if (!mounted) return;
    if (!export.exported) {
      await _showMessage(
        l10n.dialogConfigNotExportedTitle,
        export.failureMessage ?? l10n.dialogConfigExportFailed,
      );
      return;
    }
    final l10n2 = aiuiL10n(context);
    final lines = <String>[
      _localizedExportLabel(l10n2, export),
      switch (export.saveOutcome) {
        AppConfigSaveOutcome.saved => l10n2.saveOutcomeSaved,
        AppConfigSaveOutcome.cancelled => l10n2.saveOutcomeCancelled,
        AppConfigSaveOutcome.failed =>
          export.saveFailureMessage ?? l10n2.saveOutcomeFailed,
        AppConfigSaveOutcome.notRequested => l10n2.saveOutcomeNotRequested,
      },
      l10n2.storedConfigurationLine(
        export.saveOutcome == AppConfigSaveOutcome.saved
            ? l10n2.storedOnlySaved
            : l10n2.storedUnchanged,
      ),
      l10n2.appliedUnchanged,
      if (revision.isNotEmpty) l10n2.documentRevision(revision),
    ];
    await _showMessage(
      export.saved
          ? l10n2.dialogConfigSavedTitle
          : l10n2.dialogConfigExportTitle,
      lines.join('\n'),
    );
  }

  String _localizedExportLabel(AppLocalizations l10n, AppConfigExport export) {
    // The controller label is English; the secret policy is the only split the
    // UI needs to show, so it is localized here instead of exposing the label.
    return export.secretStripped
        ? l10n.exportLabelSecretStripped
        : l10n.exportLabelConfiguration;
  }

  Future<void> _loadConfiguration(AiuiRuntime runtime) async {
    final l10n = aiuiL10n(context);
    final controller = runtime.appConfig.controller;
    if (controller == null) {
      await _showMessage(
        l10n.dialogConfigUnavailableTitle,
        runtime.appConfig.failureMessage ??
            l10n.dialogConfigUnavailableRepairMessage,
      );
      return;
    }
    final file = await runtime.configFilePicker.openConfig(
      maxBytes: controller.values.maxImportBytes,
    );
    if (file == null || !mounted) return;
    if (file.oversized) {
      await _showMessage(
        l10n.dialogImportRefusedTitle,
        l10n.importTooLargeMessage,
      );
      return;
    }
    final preview = await controller.previewPicked(file);
    if (!mounted) return;
    if (!preview.ready) {
      await _showImportRefusal(preview);
      return;
    }
    final confirmed = await _showImportReview(file.name, preview);
    if (confirmed != true || !mounted) return;
    final result = await controller.commit(preview);
    if (!mounted) return;
    await _showImportResult(result);
  }

  Future<void> _showImportRefusal(AppConfigImportPreview preview) async {
    final l10n = aiuiL10n(context);
    final lines = <String>[
      preview.failureMessage ?? l10n.candidateRefused,
      l10n.nothingChangedMessage,
      for (final issue in preview.issues)
        '${issue.path.isEmpty ? '/' : issue.path}: ${issue.message}',
      for (final issue in preview.validationIssues)
        '${issue.path.isEmpty ? '/' : issue.path}: ${issue.message}',
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('load-refused-dialog'),
        title: Text(l10n.dialogImportRefusedTitle),
        content: SingleChildScrollView(child: Text(lines.join('\n\n'))),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.actionClose),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showImportReview(
    String fileName,
    AppConfigImportPreview preview,
  ) {
    final l10n = aiuiL10n(context);
    final diff = preview.diff!;
    final lines = <String>[
      l10n.importFileLabel(fileName),
      l10n.importWholeDocument,
      if (preview.migrated) l10n.importMigrated,
      '',
      l10n.importChangesHeader,
      if (diff.added.isNotEmpty) l10n.importAddedPaths(diff.added.join(', ')),
      if (diff.changed.isNotEmpty)
        l10n.importChangedPaths(diff.changed.join(', ')),
      if (diff.removed.isNotEmpty)
        l10n.importRemovedPaths(diff.removed.join(', ')),
      if (diff.isEmpty) l10n.importNoChanges,
      if (preview.keptPointers.isNotEmpty)
        l10n.importPreservedInert(preview.keptPointers.join(', ')),
      '',
      l10n.importMcpUnapproved,
      '',
      l10n.importApplyAdvisory,
    ];
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        key: const Key('load-review-dialog'),
        title: Text(l10n.importReviewTitle),
        content: SingleChildScrollView(child: Text(lines.join('\n'))),
        actions: <Widget>[
          TextButton(
            key: const Key('load-review-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('load-review-commit'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.importReplaceConfiguration),
          ),
        ],
      ),
    );
  }

  Future<void> _showImportResult(AppConfigImportResult result) async {
    final l10n = aiuiL10n(context);
    final lines = <String>[];
    if (!result.stored) {
      lines
        ..add(result.failureMessage ?? l10n.configNotStored)
        ..add(l10n.nothingChangedMessage);
    } else {
      lines.add(l10n.storedYes);
      lines.add(
        result.applyFailed
            ? l10n.applyHostFailed
            : l10n.applyLibraryReports(
                result.applicationState?.label ?? l10n.applyUnknownState,
              ),
      );
      if (result.refreshFailed) {
        lines.add(
          result.refreshFailureMessage ?? l10n.storedEditorRereadFailed,
        );
      }
      if (result.keptPointers.isNotEmpty) {
        lines.add(l10n.preservedInertShort(result.keptPointers.join(', ')));
      }
    }
    await _showMessage(
      result.stored ? l10n.importStoredTitle : l10n.dialogImportRefusedTitle,
      lines.join('\n'),
    );
  }

  Future<void> _openPluginScreen(AiuiRuntime runtime, String route) async {
    ScreenRegistration? registration;
    for (final screen in runtime.registry.screens) {
      if (screen.route == route) {
        registration = screen;
        break;
      }
    }
    if (registration == null) {
      final l10n = aiuiL10n(context);
      await _showMessage(
        l10n.screenUnavailableTitle,
        l10n.screenNotRegistered(route),
      );
      return;
    }
    final builder = registration.builder;
    // ONE checked adapter for opaque SDK UI content and builder failures.
    final content = buildUiContent(
      context,
      () => builder(ScreenContext(route: route)),
      debugLabel: route,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(route)),
          body: content,
        ),
      ),
    );
  }

  Future<void> _showMessage(String title, String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('aiui-status-dialog'),
      title: Text(title),
      content: SingleChildScrollView(child: Text(message)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(aiuiL10n(context).actionOk),
        ),
      ],
    ),
  );

  /// Persists panel order and visibility through the one AppConfig.
  ///
  /// The panel host applies changes immediately; this write makes them durable
  /// and lets every listener (including the theme/config root) see the new
  /// `ui.panels` values. The pipeline validates the candidate; an invalid write
  /// leaves the last stored configuration active and the panel keeps its local
  /// state until the next successful write.
  Future<void> _savePanelLayout(
    AiuiRuntime runtime, {
    List<String>? order,
    List<String>? hidden,
    List<String>? seen,
  }) async {
    if (order == null && hidden == null && seen == null) return;
    final controller = runtime.appConfig.controller;
    if (controller == null) return;
    try {
      final storedTree =
          controller.editor.snapshot?.storedTree ??
          (await controller.editor.load()).storedTree;
      final operations = <AisetOperation>[];
      for (final ancestor in const <String>['/ui', '/ui/panels']) {
        if (!_pointerExists(storedTree, ancestor)) {
          operations.add(
            AisetOperation(
              kind: AisetOperationKind.set,
              path: ancestor,
              valueText: '{}',
            ),
          );
        }
      }
      if (order != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/panels/order',
            valueText: jsonEncode(order),
          ),
        );
      }
      if (hidden != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/panels/hidden',
            valueText: jsonEncode(hidden),
          ),
        );
      }
      if (seen != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/panels/seen',
            valueText: jsonEncode(seen),
          ),
        );
      }
      await controller.editor.stageOperations(operations);
      await controller.editor.applyPending();
    } on Object {
      // The session and the local panel layout stay usable; a later panel
      // change retries the write.
    }
  }

  /// Persists user-resized large-panel heights.
  Future<void> _savePanelHeights(
    AiuiRuntime runtime,
    double? top,
    double? bottom,
  ) async {
    final controller = runtime.appConfig.controller;
    if (controller == null) return;
    try {
      final storedTree =
          controller.editor.snapshot?.storedTree ??
          (await controller.editor.load()).storedTree;
      final hasTop = _pointerExists(storedTree, '/ui/panels/top_height');
      final hasBottom = _pointerExists(storedTree, '/ui/panels/bottom_height');
      if (top == null && bottom == null && !hasTop && !hasBottom) return;
      final operations = <AisetOperation>[];
      for (final ancestor in const <String>['/ui', '/ui/panels']) {
        if (!_pointerExists(storedTree, ancestor)) {
          operations.add(
            AisetOperation(
              kind: AisetOperationKind.set,
              path: ancestor,
              valueText: '{}',
            ),
          );
        }
      }
      if (top != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/panels/top_height',
            valueText: jsonEncode(top),
          ),
        );
      } else if (hasTop) {
        operations.add(
          const AisetOperation(
            kind: AisetOperationKind.remove,
            path: '/ui/panels/top_height',
          ),
        );
      }
      if (bottom != null) {
        operations.add(
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/ui/panels/bottom_height',
            valueText: jsonEncode(bottom),
          ),
        );
      } else if (hasBottom) {
        operations.add(
          const AisetOperation(
            kind: AisetOperationKind.remove,
            path: '/ui/panels/bottom_height',
          ),
        );
      }
      await controller.editor.stageOperations(operations);
      await controller.editor.applyPending();
    } on Object {
      // A later resize retries the write; the layout stays usable.
    }
  }

  /// Navigation shown alongside the dialog in the expanded layout.
  Widget _shellNavigation(AiuiRuntime runtime) {
    final l10n = aiuiL10n(context);
    final locale = Localizations.localeOf(context);
    final catalog = PluginLocalizationCatalog(
      runtime.registry.localizationBundles,
    );
    final entries = <(String, String, IconData, String)>[
      ('settings', 'settings', Icons.settings_outlined, l10n.menuSettings),
      ('save', 'save', Icons.save_outlined, l10n.menuSave),
      ('load', 'load', Icons.folder_open_outlined, l10n.menuLoad),
      ('codices', 'codices', Icons.menu_book_outlined, l10n.menuCodices),
      ('mcp', 'mcp', Icons.hub_outlined, l10n.menuMcp),
      if (_speakerRecognitionEnabled(runtime))
        (
          'speakers',
          'speakers',
          Icons.record_voice_over_outlined,
          l10n.menuSpeakers,
        ),
      for (final item in runtime.registry.menuItems)
        (
          'route:${item.route}',
          item.id,
          Icons.extension_outlined,
          catalog.label(item.labelKey, locale, fallback: item.id),
        ),
    ];
    // The secondary panel sits in a coloured container; a ListTile paints its
    // background and ink on the nearest Material, so it needs its own
    // transparent Material (otherwise Flutter reports invisible ink).
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final entry in entries) ...<Widget>[
            ListTile(
              key: Key('shell-nav-${entry.$2}'),
              dense: true,
              leading: Icon(entry.$3),
              title: Text(entry.$4),
              onTap: () => _onMenuSelected(entry.$1),
            ),
            if (entry.$2 == 'mcp') _serverNavigation(l10n),
          ],
        ],
      ),
    );
  }

  /// Nested "Server operations" sublist in the secondary panel.
  Widget _serverNavigation(AppLocalizations l10n) => ExpansionTile(
    key: const Key('shell-nav-server'),
    dense: true,
    leading: const Icon(Icons.dns_outlined),
    title: Text(l10n.menuServer),
    childrenPadding: EdgeInsets.zero,
    children: <Widget>[
      ListTile(
        key: const Key('shell-nav-server-devices'),
        dense: true,
        contentPadding: const EdgeInsetsDirectional.only(start: 32),
        leading: const Icon(Icons.speaker_outlined),
        title: Text(l10n.serverDevicesTitle),
        onTap: () => _onMenuSelected('server-devices'),
      ),
      ListTile(
        key: const Key('shell-nav-server-authorize'),
        dense: true,
        contentPadding: const EdgeInsetsDirectional.only(start: 32),
        leading: const Icon(Icons.add_circle_outline),
        title: Text(l10n.serverAuthorizeTitle),
        onTap: () => _onMenuSelected('server-authorize'),
      ),
      ListTile(
        key: const Key('shell-nav-server-music'),
        dense: true,
        contentPadding: const EdgeInsetsDirectional.only(start: 32),
        leading: const Icon(Icons.library_music_outlined),
        title: Text(l10n.serverMusicTitle),
        onTap: () => _onMenuSelected('server-music'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    _bindConfigEditor();
    final runtime = _runtime;
    if (runtime == null) return const ChatPreparedDemoPage();
    // A settings-driven rebuild swaps the graph asynchronously; listening to
    // the notifier switches `VoiceChatPage` ↔ `PanelWorkspacePage` and rebuilds
    // the panels with the new nodes/model.
    return ListenableBuilder(
      listenable: runtime.voiceGraphListenable,
      builder: (context, _) => _buildWorkspace(context, runtime),
    );
  }

  /// Builds the voice or non-voice workspace for the current graph.
  Widget _buildWorkspace(BuildContext context, AiuiRuntime runtime) {
    final layout = runtime.appConfig.values.uiLayout;
    final maxWidthPx = _layoutInt(layout['max_width_px'], 600);
    final widthPercent = _layoutInt(layout['width_percent'], 100);
    // `server.endpoint` is the user-facing server setting; an empty value
    // leaves the server unconfigured and raises the setup prompt.
    final serverConfigured = runtime.appConfig.values.serverEndpoint != null;
    final workingMode = detectAiuiWorkingMode(runtime.appConfig.nodes);
    final voice = runtime.voiceGraph;
    if (voice != null) {
      return VoiceChatPage(
        // A rebuild creates fresh nodes and a fresh router; the key replaces
        // the page state (backend, subscriptions) instead of keeping the old
        // graph in the mounted state.
        key: ObjectKey(voice),
        router: voice.router,
        chat: voice.chat,
        sound: voice.sound,
        model: voice.model,
        aiuiGraph: voice.aiuiGraph,
        filePicker: runtime.chatFilePicker,
        actions: _appBarActions(),
        secondaryPanel: _shellNavigation(runtime),
        debugModelEvents: runtime.appConfig.values.modelEventsLog,
        maxWidthPx: maxWidthPx,
        widthPercent: widthPercent,
        panelOrder: runtime.appConfig.values.uiPanelOrder,
        hiddenPanels: runtime.appConfig.values.uiHiddenPanels,
        seenPanels: runtime.appConfig.values.uiSeenPanels,
        onSeenChange: (seen) => _scheduleSeenSave(runtime, seen),
        panelRegistry: runtime.panelRegistry,
        panelTopHeight: runtime.appConfig.values.uiPanelTopHeight,
        panelBottomHeight: runtime.appConfig.values.uiPanelBottomHeight,
        onPanelHeightsChanged: (top, bottom) =>
            _schedulePanelHeightSave(runtime, top, bottom),
        initialCollapse: !runtime.appConfig.hasPersistedPanelLayout,
        serverStats: runtime.serverStats,
        mcpStatus: runtime.mcpStatus,
        mcpProvider: runtime.mcpProvider,
        appConfig: runtime.appConfig,
        onSoundSettingsClosed: () => unawaited(runtime.rebuildVoiceGraph()),
        accountSession: runtime.accountSession,
        serverConfigured: serverConfigured,
        serverGraphMode: voice.aiuiGraph != null,
        workingMode: workingMode,
        registrationAttempted: _registrationAttempted,
        serverConfigSync: runtime.serverConfigSync,
        onSetupServer: _openSettingsFromAccount,
        onGenerateKey: () => _createRecoveryKey(runtime),
        onRegister: () => _registerAccount(runtime),
        onOpenServerSettings: _openSettingsAdvancedServer,
        onFinishSetupKey: () => unawaited(_createSetupKey(runtime)),
        onFinishSetupRegister: () => unawaited(_finishSetupRegister(runtime)),
        onFinishSetupAnotherEmail: () =>
            unawaited(_openRegistrationForSetup(runtime)),
        onTopUp: _showTopUpStub,
        onPanelsChanged: (order, hidden) =>
            _schedulePanelSave(runtime, order, hidden),
      );
    }
    // Without a voice model the workspace keeps the non-voice panels available
    // (server account data and setup prompts) instead of the prepared demo.
    return PanelWorkspacePage(
      serverStats: runtime.serverStats,
      accountSession: runtime.accountSession,
      appConfig: runtime.appConfig,
      serverConfigured: serverConfigured,
      workingMode: workingMode,
      registrationAttempted: _registrationAttempted,
      onSetupServer: _openSettingsFromAccount,
      onGenerateKey: () => _createRecoveryKey(runtime),
      onRegister: () => _registerAccount(runtime),
      onOpenServerSettings: _openSettingsAdvancedServer,
      onFinishSetupKey: () => unawaited(_createSetupKey(runtime)),
      onFinishSetupRegister: () => unawaited(_finishSetupRegister(runtime)),
      onFinishSetupAnotherEmail: () =>
          unawaited(_openRegistrationForSetup(runtime)),
      onTopUp: _showTopUpStub,
      actions: _appBarActions(),
      secondaryPanel: _shellNavigation(runtime),
      maxWidthPx: maxWidthPx,
      widthPercent: widthPercent,
      panelOrder: runtime.appConfig.values.uiPanelOrder,
      hiddenPanels: runtime.appConfig.values.uiHiddenPanels,
      panelRegistry: runtime.panelRegistry,
      panelTopHeight: runtime.appConfig.values.uiPanelTopHeight,
      panelBottomHeight: runtime.appConfig.values.uiPanelBottomHeight,
      onPanelHeightsChanged: (top, bottom) =>
          _schedulePanelHeightSave(runtime, top, bottom),
      onPanelsChanged: (order, hidden) =>
          _schedulePanelSave(runtime, order, hidden),
    );
  }
}

/// Pending panel-layout fields awaiting the debounced write.
final class _PendingPanelLayout {
  List<String>? order;
  List<String>? hidden;
  List<String>? seen;
}

/// Reads an integer `ui.layout` setting, falling back to the schema default.
int _layoutInt(Object? value, int fallback) => value is int ? value : fallback;

/// Whether [tree] holds the JSON Pointer [pointer].
bool _pointerExists(Object? tree, String pointer) {
  Object? node = tree;
  for (final token in pointer.split('/').skip(1)) {
    if (node is Map) {
      final key = token.replaceAll('~1', '/').replaceAll('~0', '~');
      if (!node.containsKey(key)) return false;
      node = node[key];
    } else if (node is List) {
      final index = int.tryParse(token);
      if (index == null || index < 0 || index >= node.length) return false;
      node = node[index];
    } else {
      return false;
    }
  }
  return true;
}
