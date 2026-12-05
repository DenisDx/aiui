/// Adaptive layout helpers (SPEC §16.1).
///
/// The layout is chosen by available space, not by platform name: `compact`,
/// `medium` or `expanded` from the `ui.layout.*` breakpoints. A layout change
/// rebuilds only presentation widgets; session state, typed text and selection
/// live in widget state and controllers, so nothing reconnects or restarts.
library;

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

/// Constrains [child] to the content maximum width and centers it when wide.
class AiuiContentWidth extends StatelessWidget {
  /// Creates the wrapper.
  const AiuiContentWidth({super.key, required this.child, this.maxWidth});

  /// The content.
  final Widget child;

  /// Optional explicit maximum; defaults to `ui.layout.content_max_width`.
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth ?? tokens.layout.contentMaxWidth,
        ),
        child: child,
      ),
    );
  }
}

/// Constrains conversation content to `ui.layout.conversation_max_width`.
class AiuiConversationWidth extends StatelessWidget {
  /// Creates the wrapper.
  const AiuiConversationWidth({super.key, required this.child});

  /// The conversation content.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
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
