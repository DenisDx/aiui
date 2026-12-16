/// The no-voice main workspace.
///
/// When the production voice graph is unavailable the shell shows this page
/// instead of a chat: the same [`PanelHost`] over the shared non-voice panel
/// set ([buildNonVoicePanels]) — the server account panel and the setup prompt
/// — with the same adaptive width, app-bar actions and secondary navigation
/// panel as the voice page. The panel set is rebuilt from the live
/// [AccountSession], so a changed account state or server endpoint switches the
/// corresponding prompt.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/account_session.dart';
import '../server/server_stats_controller.dart';
import '../settings/app_config_runtime.dart';
import 'aiui_layout.dart';
import 'non_voice_panels.dart';
import 'panel_host.dart';
import 'panel_model.dart';

/// Main screen with only the non-voice panels.
class PanelWorkspacePage extends StatefulWidget {
  /// Creates the workspace.
  ///
  /// [serverConfigured] reflects a non-empty `server.endpoint`; [onSetupServer],
  /// [onGenerateKey] and [onRegister] open the configuration, the new-user flow
  /// and e-mail registration. The `server` panel's prompt follows
  /// [accountSession].
  const PanelWorkspacePage({
    super.key,
    this.serverStats,
    this.accountSession,
    this.appConfig,
    this.serverConfigured = true,
    this.workingMode = AiuiWorkingMode.serverFull,
    this.registrationAttempted = false,
    this.onSetupServer,
    this.onGenerateKey,
    this.onRegister,
    this.onOpenServerSettings,
    this.onFinishSetupKey,
    this.onFinishSetupRegister,
    this.onFinishSetupAnotherEmail,
    this.onTopUp,
    this.actions = const <Widget>[],
    this.secondaryPanel,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
    this.panelOrder = const <String>[],
    this.hiddenPanels = const <String>[],
    this.panelRegistry,
    this.onPanelsChanged,
    this.panelTopHeight,
    this.panelBottomHeight,
    this.onPanelHeightsChanged,
  });

  /// Injected server account loader.
  final ServerStatsController? serverStats;

  /// The account session that drives the `server` panel's no-token prompt.
  final AccountSession? accountSession;

  /// Main configuration supplying the display name shown in the app bar.
  final AppConfigRuntime? appConfig;

  /// Whether `server.endpoint` is set.
  final bool serverConfigured;

  /// The working mode detected from the authored graph.
  final AiuiWorkingMode workingMode;

  /// Whether a registration was already attempted in this session.
  final bool registrationAttempted;

  /// Opens the server configuration.
  final VoidCallback? onSetupServer;

  /// Opens the new-user flow.
  final VoidCallback? onGenerateKey;

  /// Opens the e-mail registration dialog.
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

  /// Extra app-bar actions (the application menu).
  final List<Widget> actions;

  /// Navigation shown in the expanded secondary panel.
  final Widget? secondaryPanel;

  /// Pixel threshold of the adaptive working area (`ui.layout.max_width_px`).
  final int maxWidthPx;

  /// Viewport share of the adaptive working area (`ui.layout.width_percent`).
  final int widthPercent;

  /// Persisted standard-panel order (`ui.panels.order`).
  final List<String> panelOrder;

  /// Persisted hidden panel ids (`ui.panels.hidden`).
  final List<String> hiddenPanels;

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

  @override
  State<PanelWorkspacePage> createState() => _PanelWorkspacePageState();
}

class _PanelWorkspacePageState extends State<PanelWorkspacePage> {
  List<String> _order = const <String>[];
  List<String> _hidden = const <String>[];

  @override
  void initState() {
    super.initState();
    _syncPanelState();
  }

  @override
  void didUpdateWidget(PanelWorkspacePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameList(oldWidget.panelOrder, widget.panelOrder) ||
        !_sameList(oldWidget.hiddenPanels, widget.hiddenPanels)) {
      _syncPanelState();
    }
  }

  /// Seeds the local layout from the persisted values; ids are resolved
  /// against the currently registered panels at build time.
  void _syncPanelState() {
    _order = widget.panelOrder;
    _hidden = widget.hiddenPanels;
  }

  /// Whether the server token is available from the stats controller or the
  /// account session.
  bool get _hasToken =>
      (widget.serverStats?.hasToken ?? false) ||
      widget.accountSession?.apiToken != null;

  /// Whether a call cannot work in the active mode.
  bool get _callImpossible => isCallImpossible(
    workingMode: widget.workingMode,
    serverConfigured: widget.serverConfigured,
    hasToken: _hasToken,
  );

  /// Builds the descriptor list for the current account/server state.
  List<AiuiPanelDescriptor> _descriptors() {
    final nonVoice = buildNonVoicePanels(
      serverStats: widget.serverStats,
      accountSession: widget.accountSession,
      serverConfigured: widget.serverConfigured,
      onSetupServer: widget.onSetupServer ?? () {},
      onGenerateKey: widget.onGenerateKey ?? () {},
      onRegister: widget.onRegister ?? () {},
      onOpenServerSettings: widget.onOpenServerSettings,
      workingMode: widget.workingMode,
      registrationAttempted: widget.registrationAttempted,
      lowBalanceThresholdMicro: widget.appConfig?.values.lowBalanceThresholdMicro,
      onFinishSetupKey: widget.onFinishSetupKey,
      onFinishSetupRegister: widget.onFinishSetupRegister,
      onFinishSetupAnotherEmail: widget.onFinishSetupAnotherEmail,
      onTopUp: widget.onTopUp,
    );
    // A call-impossible workspace shows only the finish-setup panel, not
    // plugin panels.
    if (_callImpossible) return nonVoice;
    final registry = AiuiPanelRegistry()
      ..registerAll(
        widget.panelRegistry?.descriptors ?? const <AiuiPanelDescriptor>[],
      );
    registry.registerAll(nonVoice);
    return registry.descriptors;
  }

  void _onReorder(List<String> order, List<String> hidden) {
    setState(() => _order = order);
    widget.onPanelsChanged?.call(order, hidden);
  }

  void _onHiddenChange(List<String> order, List<String> hidden) {
    setState(() => _hidden = hidden);
    widget.onPanelsChanged?.call(order, hidden);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.appConfig?.applicationName ?? 'Aiui';
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: widget.actions),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable?>[
            widget.accountSession,
            widget.serverStats,
          ]),
          builder: (context, _) {
            final panels = _descriptors();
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
                  ),
                );
                if (!data.isExpanded) return workspace;
                final tokens = data.tokens;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: workspace),
                    Container(
                      key: const Key('workspace-secondary-panel'),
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
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all(tokens.spacing.medium),
                        child: widget.secondaryPanel ?? const SizedBox.shrink(),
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
