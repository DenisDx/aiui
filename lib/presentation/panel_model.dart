/// The main-workspace panel model (spec_panel_view.md).
///
/// A panel has a stable [AiuiPanelDescriptor.id], a [AiuiPanelKind] that picks
/// the sizing model, a localized title, an icon and a builder. Standard panels
/// flow in the responsive grid and can be reordered; large panels are pinned
/// above or below the grid and are only height-resizable. The registry is the
/// extension seam: the built-in panels register through the same list a future
/// plugin uses.
library;

import 'dart:math' as math;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'l10n/l10n.dart';

/// Height `H` of every standard panel, in logical pixels.
const double aiuiStandardPanelHeight = 180;

/// Lowest allowed width of a standard panel (`1.5 H`).
const double aiuiStandardPanelMinWidth = aiuiStandardPanelHeight * 1.5;

/// Highest allowed width of a standard panel (`2 H`).
const double aiuiStandardPanelMaxWidth = aiuiStandardPanelHeight * 2;

/// Minimum height of a height-resizable large panel.
const double aiuiLargePanelMinHeight = 120;

/// Minimum height of the conversation (bottom large panel) during auto-resize.
///
/// The conversation floor is `max(25% of the height, this value)`; a taller
/// grid scrolls inside its slot instead of shrinking the conversation below it.
const double aiuiConversationMinHeight = 200;

/// Default height of a pinned top large panel (the debug log).
const double aiuiLargePanelDefaultHeight = 200;

/// Height of the hidden-panel header row.
const double aiuiPanelHiddenHeaderHeight = 44;

/// Fallback inter-panel gap of the pure grid helpers.
///
/// The panel host passes the theme token `spacing.panel_gap`; this value
/// matches its built-in default for callers that do not.
const double aiuiPanelGapFallback = 8;

/// Stable ids of the Stage 1 panels.
abstract final class AiuiPanelIds {
  /// Recording controls, spectrum and waveform.
  static const String record = 'record';

  /// Token usage of the current conversation turn.
  static const String tokensTurn = 'tokens_turn';

  /// Cumulative session token usage.
  static const String tokensTotal = 'tokens_total';

  /// aiui.services connection state and server-owned account data.
  static const String server = 'server';

  /// Per-account MCP tool source status.
  static const String mcp = 'mcp';

  /// Server setup prompt, shown while `server.endpoint` is empty.
  static const String serverConfig = 'server_config';

  /// Setup-completion fallback shown while a call is impossible.
  static const String finishSetup = 'finish_setup';

  /// Low/zero-balance prompt with the top-up action.
  static const String balance = 'balance';

  /// The conversation (large, pinned bottom).
  static const String chat = 'chat';

  /// The model-event log (large, pinned top).
  static const String debug = 'debug';

  /// Default standard-panel order (spec_panel_view.md §5).
  ///
  /// The setup prompt follows `server`; it registers only while its condition
  /// holds (no server endpoint), so the resolved order naturally skips it
  /// otherwise.
  static const List<String> defaultOrder = <String>[
    record,
    tokensTurn,
    tokensTotal,
    server,
    mcp,
    finishSetup,
    balance,
    serverConfig,
  ];

  /// All Stage 1 panel ids, standard first.
  static const List<String> all = <String>[...defaultOrder, debug, chat];

  /// Stage 1 standard panel ids.
  static const List<String> standard = defaultOrder;

  /// Stage 1 large panel ids.
  static const List<String> large = <String>[debug, chat];
}

/// Standard panel ids collapsed first (in order) on an initial small layout.
const List<String> initialCollapseOrder = <String>[
  AiuiPanelIds.tokensTurn,
  AiuiPanelIds.tokensTotal,
  AiuiPanelIds.mcp,
  AiuiPanelIds.record,
  AiuiPanelIds.server,
  AiuiPanelIds.balance,
];

/// The sizing model of a panel.
enum AiuiPanelKind {
  /// Fixed height, adaptive width, participates in the reorderable grid.
  standard,

  /// Full row width, user-resizable height, pinned slot.
  large,
}

/// Where a large panel is pinned relative to the standard grid.
enum AiuiPanelAnchor {
  /// Pinned above the grid (the debug log).
  top,

  /// Pinned below the grid (the conversation).
  bottom,
}

/// One panel registration.
@immutable
final class AiuiPanelDescriptor {
  /// Creates a panel descriptor.
  ///
  /// [builder] renders the panel body; the host supplies the frame, header,
  /// hide/reorder controls and sizing. [title] is resolved per build so the
  /// panel label follows the active locale.
  const AiuiPanelDescriptor({
    required this.id,
    required this.kind,
    required this.title,
    required this.icon,
    required this.builder,
    this.anchor = AiuiPanelAnchor.bottom,
  });

  /// Stable panel id persisted in `ui.panels.order` and `ui.panels.hidden`.
  final String id;

  /// Which sizing model applies.
  final AiuiPanelKind kind;

  /// Localized title shown in the header and the reopen control.
  final String Function(AppLocalizations l10n) title;

  /// Header and reopen-row icon.
  final IconData icon;

  /// Builds the panel body; the frame is supplied by the host.
  final WidgetBuilder builder;

  /// Pinned slot of a large panel; ignored for standard panels.
  final AiuiPanelAnchor anchor;

  /// Whether the panel flows in the reorderable standard grid.
  bool get isStandard => kind == AiuiPanelKind.standard;
}

/// Mutable registration list for panel descriptors (the plugin seam).
///
/// Registration is idempotent per id: registering a second descriptor with the
/// same id replaces the first, so a page rebuild never duplicates a panel.
final class AiuiPanelRegistry {
  final Map<String, AiuiPanelDescriptor> _byId =
      <String, AiuiPanelDescriptor>{};

  /// Registers [descriptor], replacing an earlier descriptor with the same id.
  void register(AiuiPanelDescriptor descriptor) {
    _byId[descriptor.id] = descriptor;
  }

  /// Registers every descriptor in [descriptors].
  void registerAll(Iterable<AiuiPanelDescriptor> descriptors) {
    for (final descriptor in descriptors) {
      register(descriptor);
    }
  }

  /// The descriptor registered under [id], or `null`.
  AiuiPanelDescriptor? byId(String id) => _byId[id];

  /// Every registered descriptor in registration order.
  List<AiuiPanelDescriptor> get descriptors =>
      List<AiuiPanelDescriptor>.unmodifiable(_byId.values);

  /// Whether no descriptor is registered.
  bool get isEmpty => _byId.isEmpty;
}

/// The resolved grid geometry of the standard panel flow.
@immutable
final class AiuiPanelGridMetrics {
  /// Creates grid metrics.
  const AiuiPanelGridMetrics({required this.panelWidth, required this.columns});

  /// Width of every standard panel in the flow.
  final double panelWidth;

  /// Number of panels placed per row when enough panels exist.
  final int columns;
}

/// Computes the standard panel width for [availableWidth].
///
/// Below the medium breakpoint the flow is a single full-width column. Above
/// it the row holds as many panels as fit while every panel stays at least
/// `1.5 H` wide; panels then stretch up to `2 H`. The gap is [gap].
AiuiPanelGridMetrics aiuiPanelGridMetrics({
  required double availableWidth,
  required double mediumMinWidth,
  double gap = aiuiPanelGapFallback,
  double height = aiuiStandardPanelHeight,
}) {
  if (availableWidth <= 0) {
    return const AiuiPanelGridMetrics(panelWidth: 0, columns: 1);
  }
  final minWidth = height * 1.5;
  final maxWidth = height * 2;
  if (availableWidth < mediumMinWidth) {
    return AiuiPanelGridMetrics(panelWidth: availableWidth, columns: 1);
  }
  final columns = math.max(
    1,
    ((availableWidth + gap) / (minWidth + gap)).floor(),
  );
  final stretched = (availableWidth - gap * (columns - 1)) / columns;
  return AiuiPanelGridMetrics(
    panelWidth: stretched.clamp(minWidth, maxWidth),
    columns: columns,
  );
}

/// Resolves the persisted order against the currently registered standard ids.
///
/// Unknown ids are dropped, duplicates are ignored, and a registered panel
/// missing from the stored order is appended (a new panel is never invisible).
List<String> resolvePanelOrder({
  required Iterable<String> storedOrder,
  required Iterable<String> standardIds,
}) {
  final known = standardIds.toSet();
  final result = <String>[];
  for (final id in storedOrder) {
    if (known.contains(id) && !result.contains(id)) result.add(id);
  }
  for (final id in standardIds) {
    if (!result.contains(id)) result.add(id);
  }
  return result;
}

/// Resolves the persisted hidden ids against the currently registered ids.
///
/// Unknown ids and duplicates are dropped so a removed plugin cannot leave a
/// dangling reopen control.
List<String> resolveHiddenPanels({
  required Iterable<String> storedHidden,
  required Iterable<String> knownIds,
}) {
  final known = knownIds.toSet();
  final result = <String>[];
  for (final id in storedHidden) {
    if (known.contains(id) && !result.contains(id)) result.add(id);
  }
  return result;
}

/// Total height of [rows] standard panels including the inter-row gaps.
double aiuiPanelGridHeight({
  required int rows,
  double height = aiuiStandardPanelHeight,
  double gap = aiuiPanelGapFallback,
}) => rows <= 0 ? 0 : rows * height + (rows - 1) * gap;
