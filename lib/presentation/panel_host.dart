/// The main-workspace panel host (spec_panel_view.md).
///
/// It renders the pinned large panels ([AiuiPanelAnchor.top]/[bottom]) and the
/// responsive flow of standard panels, and owns the local interaction state:
/// reorder by dragging the header, hide with the header `×`, reopen from the
/// hidden-panel row, and resize a large panel by dragging its header. Order and
/// visibility are reported to the caller, which persists them in
/// `ui.panels`; this widget never writes configuration itself.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
import 'panel_model.dart';
import 'theme/aiui_tokens.dart';

/// The panel workspace: large slots plus the standard panel grid.
class PanelHost extends StatefulWidget {
  /// Creates the host.
  ///
  /// [panels] holds every registered descriptor; [order] lists the standard
  /// panel ids in display order; [hidden] lists hidden ids of any kind.
  /// [onReorder] and [onHiddenChange] persist the new state.
  const PanelHost({
    super.key,
    required this.panels,
    required this.order,
    required this.hidden,
    required this.onReorder,
    required this.onHiddenChange,
    this.initialTopHeight,
    this.initialBottomHeight,
    this.onHeightsChanged,
    this.initialCollapse = false,
    this.seenPanels = const <String>[],
    this.onSeenChange,
  });

  /// Registered panel descriptors (standard and large).
  final List<AiuiPanelDescriptor> panels;

  /// Standard panel ids in display order.
  final List<String> order;

  /// Hidden panel ids.
  final List<String> hidden;

  /// Called with the new standard-panel order after a drop.
  final ValueChanged<List<String>> onReorder;

  /// Called with the new hidden-id list after a hide or reopen.
  final ValueChanged<List<String>> onHiddenChange;

  /// Persisted user height of the top large panel.
  final double? initialTopHeight;

  /// Persisted user height of the bottom large panel.
  final double? initialBottomHeight;

  /// Called after a resize with the current top/bottom user heights.
  final void Function(double? top, double? bottom)? onHeightsChanged;

  /// Whether the layout is still in its initial (unpersisted) phase.
  final bool initialCollapse;

  /// Panel ids that have been visible at least once (`ui.panels.seen`).
  final List<String> seenPanels;

  /// Reports the updated seen panel ids when a visible panel is first seen.
  final ValueChanged<List<String>>? onSeenChange;

  @override
  State<PanelHost> createState() => _PanelHostState();
}

class _PanelHostState extends State<PanelHost> {
  /// User-set height of the pinned top large panel.
  double? _topHeight;

  /// User-set height of the pinned bottom large panel.
  double? _bottomHeight;

  /// Last-seen layout inputs of the previous build, used to detect a reflow
  /// and evaluate whether the bottom panel was covering the grid before it.
  double? _lastAvailableHeight;
  double? _lastGridNatural;
  double? _lastTopHeight;
  double? _lastBottomHeight;

  /// Panel ids observed visible at least once, preserved across rebuilds.
  final List<String> _seen = <String>[];

  /// Whether the initial collapse has already been triggered.
  bool _initialCollapseTriggered = false;

  @override
  void initState() {
    super.initState();
    _topHeight = widget.initialTopHeight;
    _bottomHeight = widget.initialBottomHeight;
    _addSeen(widget.seenPanels);
  }

  @override
  void didUpdateWidget(PanelHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _addSeen(widget.seenPanels);
  }

  void _addSeen(Iterable<String> ids) {
    for (final id in ids) {
      if (!_seen.contains(id)) _seen.add(id);
    }
  }

  List<AiuiPanelDescriptor> get _standard {
    final byId = <String, AiuiPanelDescriptor>{
      for (final panel in widget.panels)
        if (panel.isStandard) panel.id: panel,
    };
    final result = <AiuiPanelDescriptor>[
      for (final id in widget.order) ?byId[id],
    ];
    for (final panel in widget.panels) {
      if (panel.isStandard && !result.any((item) => item.id == panel.id)) {
        result.add(panel);
      }
    }
    return result;
  }

  AiuiPanelDescriptor? _large(AiuiPanelAnchor anchor) {
    for (final panel in widget.panels) {
      if (!panel.isStandard && panel.anchor == anchor) return panel;
    }
    return null;
  }

  bool _isHidden(String id) => widget.hidden.contains(id);

  void _hide(AiuiPanelDescriptor panel) {
    if (_isHidden(panel.id)) return;
    widget.onHiddenChange(<String>[...widget.hidden, panel.id]);
  }

  void _show(AiuiPanelDescriptor panel) {
    widget.onHiddenChange(
      widget.hidden.where((id) => id != panel.id).toList(growable: false),
    );
  }

  void _move(String draggedId, String targetId) {
    if (draggedId == targetId) return;
    final next = List<String>.from(widget.order);
    if (!next.remove(draggedId)) return;
    final index = next.indexOf(targetId);
    next.insert(index < 0 ? next.length : index, draggedId);
    widget.onReorder(next);
  }

  void _moveHidden(String draggedId, String targetId) {
    if (draggedId == targetId) return;
    final next = List<String>.from(widget.hidden);
    if (!next.remove(draggedId)) return;
    final index = next.indexOf(targetId);
    next.insert(index < 0 ? next.length : index, draggedId);
    widget.onHiddenChange(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final hidden = widget.hidden.toSet();
    final standard = _standard
        .where((panel) => !hidden.contains(panel.id))
        .toList(growable: false);
    final topLarge = _large(AiuiPanelAnchor.top);
    final bottomLarge = _large(AiuiPanelAnchor.bottom);
    final topVisible = topLarge != null && !hidden.contains(topLarge.id);
    final bottomVisible =
        bottomLarge != null && !hidden.contains(bottomLarge.id);
    final panelsById = <String, AiuiPanelDescriptor>{
      for (final panel in widget.panels) panel.id: panel,
    };
    final hiddenPanels = <AiuiPanelDescriptor>[
      for (final id in widget.hidden) ?panelsById[id],
    ];

    // The outer margin is half the inter-panel gap, so the edge-to-panel
    // distance reads as even against the panel-to-panel distance.
    final gap = tokens.spacing.panelGap;

    return Padding(
      padding: EdgeInsets.all(gap / 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;
          final availableHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : MediaQuery.sizeOf(context).height;
          final metrics = aiuiPanelGridMetrics(
            availableWidth: availableWidth,
            mediumMinWidth: tokens.layout.mediumMinWidth,
            gap: gap,
          );
          final rows = metrics.columns <= 0
              ? 0
              : (standard.length / metrics.columns).ceil();
          final gridNatural =
              (hiddenPanels.isEmpty ? 0.0 : aiuiPanelHiddenHeaderHeight) +
              aiuiPanelGridHeight(rows: rows, gap: gap);
          final newlySeen = <String>[
            for (final panel in standard)
              if (!_seen.contains(panel.id)) panel.id,
          ];
          if (newlySeen.isNotEmpty) {
            _addSeen(newlySeen);
            final onSeenChange = widget.onSeenChange;
            if (onSeenChange != null) {
              final nextSeen = List<String>.unmodifiable(_seen);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                onSeenChange(nextSeen);
              });
            }
          }
          if (!_initialCollapseTriggered &&
              widget.initialCollapse &&
              newlySeen.any(initialCollapseOrder.contains) &&
              initialCollapseOrder.where((id) => !_seen.contains(id)).length <=
                  1 &&
              availableHeight.isFinite &&
              availableHeight > 0) {
            _initialCollapseTriggered = true;
            _scheduleInitialCollapse(
              availableHeight: availableHeight,
              columns: metrics.columns,
              gap: gap,
              standard: standard,
              currentHidden: widget.hidden,
            );
          }
          const handles = 0.0;

          final topLimit = (availableHeight * 0.55).clamp(
            aiuiLargePanelMinHeight,
            availableHeight,
          );
          final topHeight = topVisible
              ? (_topHeight ?? aiuiLargePanelDefaultHeight).clamp(
                  aiuiLargePanelMinHeight,
                  topLimit,
                )
              : 0.0;

          final bottomMax = (availableHeight - topHeight - handles - 60).clamp(
            0.0,
            availableHeight,
          );
          final chatFloor = availableHeight * 0.25 > aiuiConversationMinHeight
              ? availableHeight * 0.25
              : aiuiConversationMinHeight;
          final bottomFloor = bottomMax < chatFloor ? bottomMax : chatFloor;
          final fillRemaining =
              (availableHeight - topHeight - handles - gridNatural - gap).clamp(
                bottomFloor,
                bottomMax,
              );
          // The conversation fills the rest of the workspace and never drops
          // below the 25% floor; a taller grid scrolls inside its slot.
          final bottomDefault = fillRemaining;
          final bottomHeight = bottomVisible
              ? (_bottomHeight ?? bottomDefault).clamp(bottomFloor, bottomMax)
              : 0.0;
          final gridHeight =
              (availableHeight - topHeight - bottomHeight - handles).clamp(
                0.0,
                availableHeight,
              );

          _detectReflowAutoHeight(
            availableHeight: availableHeight,
            gridNatural: gridNatural,
            topHeight: topHeight,
            bottomHeight: bottomHeight,
            gap: gap,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (topLarge != null && topVisible)
                _largeSlot(
                  descriptor: topLarge,
                  height: topHeight,
                  handleLabel: l10n.panelResize(topLarge.title(l10n)),
                  onDelta: (delta) {
                    setState(() {
                      final base = _topHeight ?? topHeight;
                      _topHeight = (base + delta).clamp(
                        aiuiLargePanelMinHeight,
                        topLimit,
                      );
                    });
                  },
                  onResizeEnd: () =>
                      widget.onHeightsChanged?.call(_topHeight, _bottomHeight),
                ),
              SizedBox(
                height: gridHeight,
                child: _buildGrid(
                  context,
                  l10n,
                  tokens,
                  hiddenPanels: hiddenPanels,
                  standard: standard,
                  panelWidth: metrics.panelWidth,
                  columns: metrics.columns,
                ),
              ),
              if (bottomLarge != null && bottomVisible)
                _largeSlot(
                  descriptor: bottomLarge,
                  height: bottomHeight,
                  handleLabel: l10n.panelResize(bottomLarge.title(l10n)),
                  onDelta: (delta) {
                    setState(() {
                      final base = _bottomHeight ?? bottomHeight;
                      _bottomHeight = (base - delta).clamp(
                        bottomFloor,
                        bottomMax,
                      );
                    });
                  },
                  onResizeEnd: () =>
                      widget.onHeightsChanged?.call(_topHeight, _bottomHeight),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Fill height for the bottom slot at the supplied layout inputs.
  ///
  /// [gap] is the inter-panel gap reserved between the grid and the bottom
  /// slot, so the conversation never sits flush against the panels.
  double _fillRemaining({
    required double availableHeight,
    required double topHeight,
    required double gridNatural,
    required double gap,
  }) {
    const handles = 0.0;
    final bottomMax = (availableHeight - topHeight - handles - 60).clamp(
      0.0,
      availableHeight,
    );
    final chatFloor = availableHeight * 0.25 > aiuiConversationMinHeight
        ? availableHeight * 0.25
        : aiuiConversationMinHeight;
    final bottomFloor = bottomMax < chatFloor ? bottomMax : chatFloor;
    return (availableHeight - topHeight - handles - gridNatural - gap).clamp(
      bottomFloor,
      bottomMax,
    );
  }

  /// Collapses collapsible standard panels in [initialCollapseOrder] once
  /// until the grid natural height fits under half the available height.
  void _scheduleInitialCollapse({
    required double availableHeight,
    required int columns,
    required double gap,
    required List<AiuiPanelDescriptor> standard,
    required List<String> currentHidden,
  }) {
    final visible = standard.map((panel) => panel.id).toSet();
    final nextHidden = List<String>.of(currentHidden);
    double gridNatural(Iterable<String> remaining) {
      final rows = columns <= 0 ? 0 : (remaining.length / columns).ceil();
      return (nextHidden.isEmpty ? 0.0 : aiuiPanelHiddenHeaderHeight) +
          aiuiPanelGridHeight(rows: rows, gap: gap);
    }

    final remaining = visible.where((id) => !nextHidden.contains(id)).toSet();
    if (gridNatural(remaining) <= availableHeight / 2) return;
    for (final id in initialCollapseOrder) {
      if (!remaining.remove(id)) continue;
      nextHidden.add(id);
      if (gridNatural(remaining) < availableHeight / 2) break;
    }
    if (nextHidden.length == currentHidden.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onHiddenChange(nextHidden);
    });
  }

  /// Reverts a dragged bottom height to auto when the window resizes or the
  /// panel set reflows, unless the grid is above half the height and the
  /// conversation was covering it before the reflow.
  void _detectReflowAutoHeight({
    required double availableHeight,
    required double gridNatural,
    required double topHeight,
    required double bottomHeight,
    required double gap,
  }) {
    final lastAvailable = _lastAvailableHeight;
    final lastGrid = _lastGridNatural;
    final lastTop = _lastTopHeight;
    final lastBottom = _lastBottomHeight;
    if (lastAvailable != null &&
        lastGrid != null &&
        lastTop != null &&
        lastBottom != null) {
      final reflow =
          lastAvailable != availableHeight || lastGrid != gridNatural;
      if (reflow) {
        final prevFill = _fillRemaining(
          availableHeight: lastAvailable,
          topHeight: lastTop,
          gridNatural: lastGrid,
          gap: gap,
        );
        final wasCovering = lastBottom > prevFill;
        final keepSticky = gridNatural > availableHeight / 2 && wasCovering;
        if (!keepSticky && _bottomHeight != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _bottomHeight == null) return;
            setState(() => _bottomHeight = null);
            widget.onHeightsChanged?.call(_topHeight, null);
          });
        }
      }
    }
    _lastAvailableHeight = availableHeight;
    _lastGridNatural = gridNatural;
    _lastTopHeight = topHeight;
    _lastBottomHeight = bottomHeight;
  }

  Widget _buildGrid(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens, {
    required List<AiuiPanelDescriptor> hiddenPanels,
    required List<AiuiPanelDescriptor> standard,
    required double panelWidth,
    required int columns,
  }) {
    final gap = tokens.spacing.panelGap;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hiddenPanels.isNotEmpty) _hiddenRow(context, l10n, hiddenPanels),
          if (standard.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: gap),
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                children: <Widget>[
                  for (final panel in standard)
                    SizedBox(
                      width: panelWidth,
                      height: aiuiStandardPanelHeight,
                      child: _panelCard(
                        context,
                        l10n,
                        tokens,
                        panel,
                        reorderable: true,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Row of reopen controls for every hidden panel.
  Widget _hiddenRow(
    BuildContext context,
    AppLocalizations l10n,
    List<AiuiPanelDescriptor> hiddenPanels,
  ) {
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: aiuiPanelHiddenHeaderHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          for (final panel in hiddenPanels)
            Padding(
              padding: EdgeInsets.only(right: tokens.spacing.extraSmall),
              child: DragTarget<String>(
                key: Key('panel-hidden-drop-${panel.id}'),
                onWillAcceptWithDetails: (details) => details.data != panel.id,
                onAcceptWithDetails: (details) =>
                    _moveHidden(details.data, panel.id),
                builder: (context, candidate, rejected) {
                  final title = panel.title(l10n);
                  final chip = Tooltip(
                    message: l10n.panelShow(title),
                    child: ActionChip(
                      key: Key('panel-show-${panel.id}'),
                      avatar: Icon(panel.icon, size: 16),
                      label: Text(title),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _show(panel),
                    ),
                  );
                  return Draggable<String>(
                    key: Key('panel-hidden-drag-${panel.id}'),
                    data: panel.id,
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    feedback: Material(
                      type: MaterialType.transparency,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: tokens.spacing.small,
                          vertical: tokens.spacing.extraSmall,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(
                            tokens.geometry.radiusSmall,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(panel.icon, size: 14),
                            SizedBox(width: tokens.spacing.extraSmall),
                            Text(title),
                          ],
                        ),
                      ),
                    ),
                    childWhenDragging: Opacity(opacity: 0.35, child: chip),
                    child: chip,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  /// The pinned large panel; its header is the vertical resize area.
  Widget _largeSlot({
    required AiuiPanelDescriptor descriptor,
    required double height,
    required String handleLabel,
    required ValueChanged<double> onDelta,
    required VoidCallback onResizeEnd,
  }) => SizedBox(
    key: Key('panel-slot-${descriptor.id}'),
    height: height,
    child: _panelCard(
      context,
      aiuiL10n(context),
      AiuiTokens.of(context),
      descriptor,
      reorderable: false,
      resizeTooltip: handleLabel,
      onResizeDelta: onDelta,
      onResizeEnd: onResizeEnd,
    ),
  );

  Widget _panelCard(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens,
    AiuiPanelDescriptor panel, {
    required bool reorderable,
    String? resizeTooltip,
    ValueChanged<double>? onResizeDelta,
    VoidCallback? onResizeEnd,
  }) {
    final title = panel.title(l10n);
    final frame = Container(
      key: Key('panel-${panel.id}'),
      decoration: BoxDecoration(
        color: tokens.palette.surface,
        borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
        border: Border.all(
          color: tokens.palette.outline.withValues(alpha: 0.45),
          width: tokens.geometry.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _header(
            context,
            l10n,
            tokens,
            panel,
            title,
            reorderable: reorderable,
            resizeTooltip: resizeTooltip,
            onResizeDelta: onResizeDelta,
            onResizeEnd: onResizeEnd,
          ),
          Expanded(child: Builder(builder: panel.builder)),
        ],
      ),
    );
    if (!reorderable) return frame;
    return DragTarget<String>(
      key: Key('panel-drop-${panel.id}'),
      onWillAcceptWithDetails: (details) => details.data != panel.id,
      onAcceptWithDetails: (details) => _move(details.data, panel.id),
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: tokens.motion.enabled
              ? const Duration(milliseconds: 120)
              : Duration.zero,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
            border: Border.all(
              color: active ? tokens.palette.primary : Colors.transparent,
              width: active ? 2 : 0,
            ),
          ),
          child: frame,
        );
      },
    );
  }

  Widget _header(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens,
    AiuiPanelDescriptor panel,
    String title, {
    required bool reorderable,
    String? resizeTooltip,
    ValueChanged<double>? onResizeDelta,
    VoidCallback? onResizeEnd,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final close = IconButton(
      key: Key('panel-hide-${panel.id}'),
      tooltip: l10n.panelHide(title),
      visualDensity: VisualDensity.compact,
      iconSize: 16,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      padding: EdgeInsets.zero,
      onPressed: () => _hide(panel),
      icon: const Icon(Icons.close),
    );

    Widget headerContent({required bool showIndicator}) => Row(
      children: <Widget>[
        Icon(panel.icon, size: 16, color: scheme.onSurfaceVariant),
        SizedBox(width: tokens.spacing.extraSmall),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        if (reorderable && showIndicator)
          Icon(
            Icons.drag_indicator,
            key: Key('panel-drag-${panel.id}'),
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
      ],
    );

    final Widget grabArea;
    if (reorderable) {
      grabArea = Expanded(
        child: Tooltip(
          message: l10n.panelDrag(title),
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: Draggable<String>(
              data: panel.id,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: Material(
                type: MaterialType.transparency,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing.small,
                    vertical: tokens.spacing.extraSmall,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(
                      tokens.geometry.radiusSmall,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(panel.icon, size: 14),
                      SizedBox(width: tokens.spacing.extraSmall),
                      Text(title),
                    ],
                  ),
                ),
              ),
              childWhenDragging: Opacity(
                opacity: 0.35,
                child: headerContent(showIndicator: false),
              ),
              child: headerContent(showIndicator: true),
            ),
          ),
        ),
      );
    } else {
      grabArea = Expanded(
        child: Tooltip(
          message: resizeTooltip ?? '',
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeUpDown,
            child: Listener(
              key: Key('panel-resize-${panel.id}'),
              behavior: HitTestBehavior.opaque,
              onPointerMove: onResizeDelta == null
                  ? null
                  : (event) => onResizeDelta(event.delta.dy),
              onPointerUp: onResizeEnd == null ? null : (_) => onResizeEnd(),
              onPointerCancel: onResizeEnd == null
                  ? null
                  : (_) => onResizeEnd(),
              child: headerContent(showIndicator: false),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 34,
      padding: EdgeInsets.only(left: tokens.spacing.small),
      decoration: BoxDecoration(
        color: tokens.palette.surfaceVariant.withValues(alpha: 0.35),
        border: Border(
          bottom: BorderSide(
            color: tokens.palette.outline.withValues(alpha: 0.3),
            width: tokens.geometry.borderWidth,
          ),
        ),
      ),
      child: Row(children: <Widget>[grabArea, close]),
    );
  }
}
