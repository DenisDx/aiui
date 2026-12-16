/// Inline sentence with one tappable link segment.
///
/// The link is underlined and accent-coloured only while [onTap] is set; with
/// no callback the same wording renders as plain text, so a host that cannot
/// wire the action never shows a dead link.
library;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/aiui_tokens.dart';

/// Sentence built from [prefix] + [link] + [suffix].
class LinkText extends StatefulWidget {
  /// Creates the sentence.
  const LinkText({
    super.key,
    required this.prefix,
    required this.link,
    required this.onTap,
    this.suffix = '',
    this.style,
  });

  /// Text before the link, including its trailing space.
  final String prefix;

  /// Link wording that triggers [onTap].
  final String link;

  /// Text after the link, such as closing punctuation.
  final String suffix;

  /// Invoked when the link is tapped; `null` renders plain text.
  final VoidCallback? onTap;

  /// Base text style; the link overrides colour and decoration.
  final TextStyle? style;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  TapGestureRecognizer? _recognizer;

  @override
  void initState() {
    super.initState();
    _syncRecognizer();
  }

  @override
  void didUpdateWidget(LinkText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onTap != widget.onTap) _syncRecognizer();
  }

  @override
  void dispose() {
    _recognizer?.dispose();
    super.dispose();
  }

  void _syncRecognizer() {
    _recognizer?.dispose();
    _recognizer = widget.onTap == null
        ? null
        : (TapGestureRecognizer()..onTap = widget.onTap);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final linkStyle = TextStyle(
      color: tokens.palette.primary,
      decoration: TextDecoration.underline,
      decorationColor: tokens.palette.primary,
      fontWeight: FontWeight.w600,
    );
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(text: widget.prefix),
          TextSpan(
            text: widget.link,
            style: _recognizer == null ? null : linkStyle,
            recognizer: _recognizer,
          ),
          TextSpan(text: widget.suffix),
        ],
      ),
      style: widget.style,
    );
  }
}
