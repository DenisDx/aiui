/// Adaptive layout helpers (SPEC §16.1).
///
/// The layout is chosen by available space, not by platform name: `compact`,
/// `medium` or `expanded` from the `ui.layout.*` breakpoints. A layout change
/// rebuilds only presentation widgets; session state, typed text and selection
/// live in widget state and controllers, so nothing reconnects or restarts.
library;

import 'dart:math' as math;

// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'theme/aiui_tokens.dart';

/// The resolved responsive data of one subtree.
@immutable
final class AiuiResponsiveData {
  /// Creates responsive data.
  const AiuiResponsiveData({
    required this.breakpoint,
    required this.width,
    required this.tokens,
  });

  /// The breakpoint chosen from [width].
  final AiuiBreakpoint breakpoint;

  /// Available width in logical pixels.
  final double width;

  /// Ambient design tokens.
  final AiuiTokens tokens;

  /// Whether the main area has a secondary panel.
  bool get hasSecondaryPanel => breakpoint != AiuiBreakpoint.compact;

  /// Whether navigation and dialogue are visible at once.
  bool get isExpanded => breakpoint == AiuiBreakpoint.expanded;
}

/// Builds [builder] with the breakpoint chosen by the available width.
class AiuiResponsiveBuilder extends StatelessWidget {
  /// Creates the builder.
  const AiuiResponsiveBuilder({super.key, required this.builder});

  /// Receives the responsive data and returns the subtree.
  final Widget Function(BuildContext context, AiuiResponsiveData data) builder;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return builder(
          context,
          AiuiResponsiveData(
            breakpoint: tokens.layout.breakpointFor(width),
            width: width,
            tokens: tokens,
          ),
        );
      },
    );
  }
}

/// Constrains [child] to the adaptive working-area width and centers it.
///
/// The width follows `ui.layout.width_percent` and `ui.layout.max_width_px`
/// (SPEC §16.4):
/// * a share of `100` uses the full viewport width;
/// * below [maxWidthPx] the viewport width is used as-is;
/// * otherwise the width is `max(maxWidthPx, viewport * widthPercent / 100)`,
///   so the pixel threshold is a floor and the share may exceed it.
///
/// When the share is in effect (a share below `100` on a viewport at least
/// [maxWidthPx] wide), a drag handle on the right edge resizes the area for
/// the current session. The override is widget-local: it is never written to
/// the configuration, so a reload or restart restores the configured width.
class AiuiContentWidth extends StatefulWidget {
  /// Creates the wrapper.
  const AiuiContentWidth({
    super.key,
    required this.child,
    this.maxWidth,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
  });

  /// Key of the right-edge resize handle (present only when it is active).
  static const Key handleKey = Key('aiui-content-width-handle');

  /// The content.
  final Widget child;

  /// Optional explicit maximum; overrides the adaptive rule when set.
  final double? maxWidth;

  /// Pixel threshold below which the full viewport width is used.
  final int maxWidthPx;

  /// Viewport share used once the viewport reaches [maxWidthPx].
  final int widthPercent;

  /// Computes the working-area width for [viewportWidth].
  ///
  /// [widthPercent] is clamped to 1..100 so malformed values cannot widen the
  /// content beyond the viewport. A share of 100 means no cap at all.
  static double effectiveWidth({
    required double viewportWidth,
    required int maxWidthPx,
    required int widthPercent,
  }) {
    final share = widthPercent.clamp(1, 100);
    if (share == 100) return viewportWidth;
    if (viewportWidth < maxWidthPx) return viewportWidth;
    return math.max(maxWidthPx.toDouble(), viewportWidth * share / 100);
  }

  @override
  State<AiuiContentWidth> createState() => _AiuiContentWidthState();
}

class _AiuiContentWidthState extends State<AiuiContentWidth> {
  /// Session-only width set by dragging; `null` uses the configured width.
  double? _overrideWidth;

  @override
  Widget build(BuildContext context) {
    if (widget.maxWidth != null) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth!),
          child: widget.child,
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final configuredWidth = AiuiContentWidth.effectiveWidth(
          viewportWidth: viewportWidth,
          maxWidthPx: widget.maxWidthPx,
          widthPercent: widget.widthPercent,
        );
        // The percent branch only caps the area when the share is below 100
        // and the viewport has reached the pixel threshold.
        final resizable =
            widget.widthPercent.clamp(1, 100) != 100 &&
            viewportWidth >= widget.maxWidthPx;
        final floor = widget.maxWidthPx.toDouble();
        final width = resizable
            ? (_overrideWidth ?? configuredWidth).clamp(floor, viewportWidth)
            : configuredWidth;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: Stack(
              children: <Widget>[
                widget.child,
                if (resizable)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    child: _RightEdgeResizeHandle(
                      onDelta: (delta) {
                        setState(() {
                          final base = _overrideWidth ?? configuredWidth;
                          _overrideWidth = (base + delta).clamp(
                            floor,
                            viewportWidth,
                          );
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Thin vertical drag strip on the right edge of the working area.
class _RightEdgeResizeHandle extends StatelessWidget {
  const _RightEdgeResizeHandle({required this.onDelta});

  /// Receives the horizontal drag delta in logical pixels.
  final ValueChanged<double> onDelta;

  static const double _hitWidth = 12;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        key: AiuiContentWidth.handleKey,
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) => onDelta(details.delta.dx),
        child: SizedBox(
          width: _hitWidth,
          child: Center(
            child: Container(
              width: 2,
              height: double.infinity,
              color: tokens.palette.outline.withValues(alpha: 0.6),
            ),
          ),
        ),
      ),
    );
  }
}

/// Constrains conversation content to `ui.layout.conversation_max_width`.
///
/// When `ui.layout.width_percent` is `100` the working area already spans the
/// viewport ([AiuiContentWidth] applies no cap), so the conversation follows it
/// instead of leaving the configured conversation margins (SPEC §16.4). Below
/// `100` the conversation stays capped and centered inside the working area.
class AiuiConversationWidth extends StatelessWidget {
  /// Creates the wrapper.
  const AiuiConversationWidth({
    super.key,
    required this.child,
    this.widthPercent = 100,
  });

  /// The conversation content.
  final Widget child;

  /// The working-area share in force; `100` means no conversation cap.
  final int widthPercent;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    if (widthPercent.clamp(1, 100) == 100) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: tokens.layout.conversationMaxWidth,
        ),
        child: child,
      ),
    );
  }
}
