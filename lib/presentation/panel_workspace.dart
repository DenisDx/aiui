/// The no-voice main workspace.
///
/// When the production voice graph is unavailable the shell shows this page
/// instead of a chat: the same [`PanelHost`] over the shared non-voice panel
/// set ([buildNonVoicePanels]) — the server account panel and the setup
/// prompts — with the same adaptive width, app-bar actions and secondary
/// navigation panel as the voice page. The panel set is rebuilt from the live
/// [AccountSession], so a newly created recovery key or a changed server
/// endpoint makes the corresponding prompt appear or disappear.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/account_session.dart';
import '../auth/recovery_key_store.dart';
import '../server/server_stats_controller.dart';
import 'aiui_layout.dart';
import 'l10n/l10n.dart';
import 'non_voice_panels.dart';
import 'panel_host.dart';
import 'panel_model.dart';

/// Main screen with only the non-voice panels.
class PanelWorkspacePage extends StatefulWidget {
  /// Creates the workspace.
  ///
  /// [serverConfigured] reflects a non-empty `server.endpoint`; [onSetupServer]
  /// and [onCreateKey] open the configuration and the new-user flow. The
  /// recovery-key prompt is driven by [accountSession] (the store check is
  /// asynchronous); it is hidden while [accountSession] is `null` because no
  /// account exists to create a key for.
  const PanelWorkspacePage({
    super.key,
    this.serverStats,
    this.accountSession,
    this.recoveryKeyStore,
    this.serverConfigured = true,
    this.onSetupServer,
    this.onCreateKey,
    this.actions = const <Widget>[],
    this.secondaryPanel,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
    this.panelOrder = const <String>[],
    this.hiddenPanels = const <String>[],
    this.panelRegistry,
    this.onPanelsChanged,
  });

  /// Injected server account loader.
  final ServerStatsController? serverStats;

  /// The account session that gates the recovery-key prompt.
  final AccountSession? accountSession;

  /// Recovery-key store handed to the create-key flow by the caller.
  final RecoveryKeyStore? recoveryKeyStore;

  /// Whether `server.endpoint` is set.
  final bool serverConfigured;

  /// Opens the server configuration.
  final VoidCallback? onSetupServer;

  /// Opens the new-user flow.
  final VoidCallback? onCreateKey;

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

  @override
  State<PanelWorkspacePage> createState() => _PanelWorkspacePageState();
}

class _PanelWorkspacePageState extends State<PanelWorkspacePage> {
  /// Placeholder listenable for a runtime without an account session.
  final ChangeNotifier _noChanges = ChangeNotifier();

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

  @override
  void dispose() {
    _noChanges.dispose();
    super.dispose();
  }

  /// Seeds the local layout from the persisted values; ids are resolved
  /// against the currently registered panels at build time.
  void _syncPanelState() {
    _order = widget.panelOrder;
    _hidden = widget.hiddenPanels;
  }

  /// Builds the descriptor list for the current account/server state.
  List<AiuiPanelDescriptor> _descriptors() {
    final registry = AiuiPanelRegistry()
      ..registerAll(
        widget.panelRegistry?.descriptors ?? const <AiuiPanelDescriptor>[],
      );
    registry.registerAll(
      buildNonVoicePanels(
        serverStats: widget.serverStats,
        accountSession: widget.accountSession,
        recoveryKeyStore: widget.recoveryKeyStore,
        serverConfigured: widget.serverConfigured,
        hasRecoveryKey: widget.accountSession?.hasRecoveryKey ?? true,
        onSetupServer: widget.onSetupServer ?? () {},
        onCreateKey: widget.onCreateKey ?? () {},
      ),
    );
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
    final l10n = aiuiL10n(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.appTitle), actions: widget.actions),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.accountSession ?? _noChanges,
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
