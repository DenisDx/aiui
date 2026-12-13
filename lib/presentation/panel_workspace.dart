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
import 'aiui_layout.dart';
import 'l10n/l10n.dart';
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
    this.serverConfigured = true,
    this.onSetupServer,
    this.onGenerateKey,
    this.onRegister,
    this.onOpenServerSettings,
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

  /// Whether `server.endpoint` is set.
  final bool serverConfigured;

  /// Opens the server configuration.
  final VoidCallback? onSetupServer;

  /// Opens the new-user flow.
  final VoidCallback? onGenerateKey;

  /// Opens the e-mail registration dialog.
  final VoidCallback? onRegister;

  /// Opens Settings advanced with the Server settings section.
  final VoidCallback? onOpenServerSettings;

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
        serverConfigured: widget.serverConfigured,
        onSetupServer: widget.onSetupServer ?? () {},
        onGenerateKey: widget.onGenerateKey ?? () {},
        onRegister: widget.onRegister ?? () {},
        onOpenServerSettings: widget.onOpenServerSettings,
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
