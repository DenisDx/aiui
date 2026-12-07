/// The dialog screen (SPEC §9.2, §17.1, SEP-01, §16).
///
/// The page supplies the application frame (app bar, adaptive secondary panel)
/// around [ChatConversation]. The conversation widget itself is shared with the
/// `chat` large panel of the main workspace, so both render identical content.
library;

// aiset_flutter still imports package:flutter/material.dart (Flutter 3.47
// minimum); aiui keeps the same Material library for type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'aiui_layout.dart';
import 'chat_backend.dart';
import 'chat_conversation.dart';
import 'chat_presentation_model.dart';
import 'l10n/l10n.dart';
import 'theme/aiui_tokens.dart';

/// The dialog screen: messages, statuses, composer and confirmation dialog.
class ChatPage extends StatefulWidget {
  /// Creates the chat page over [model].
  ///
  /// [filePicker] is the application seam for choosing a file; when `null` the
  /// attach button is disabled. [title] is the app-bar label.
  const ChatPage({
    super.key,
    required this.model,
    this.filePicker,
    this.title = 'aiui',
    this.actions = const <Widget>[],
    this.secondaryPanel,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
  });

  /// Presentation state and commands.
  final ChatPresentationModel model;

  /// Platform file-selection seam.
  final ChatFilePicker? filePicker;

  /// App-bar title.
  final String title;

  /// Extra app-bar actions (the application menu).
  final List<Widget> actions;

  /// Navigation/actions shown in the expanded secondary panel (SPEC §16.1).
  final Widget? secondaryPanel;

  /// Pixel threshold of the adaptive working area (SPEC §16.4).
  final int maxWidthPx;

  /// Viewport share of the adaptive working area (SPEC §16.4).
  final int widthPercent;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  /// Page-owned composer controller so a layout change cannot drop typed text.
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: widget.actions),
      body: SafeArea(
        child: AiuiResponsiveBuilder(
          builder: (context, data) {
            final conversation = ChatConversation(
              model: widget.model,
              filePicker: widget.filePicker,
              maxWidthPx: widget.maxWidthPx,
              widthPercent: widget.widthPercent,
              controller: _input,
            );
            if (!data.isExpanded) return conversation;
            final tokens = data.tokens;
            return Row(
              // The secondary panel wraps its content height; the conversation
              // keeps the full height.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: conversation),
                Container(
                  key: const Key('chat-secondary-panel'),
                  width: tokens.layout.secondaryPanelWidth,
                  decoration: BoxDecoration(
                    color: tokens.palette.surfaceVariant.withValues(
                      alpha: 0.35,
                    ),
                    border: BorderDirectional(
                      start: BorderSide(
                        color: tokens.palette.outline.withValues(alpha: 0.4),
                        width: tokens.geometry.borderWidth,
                      ),
                    ),
                  ),
                  child: ChatSecondaryPanel(
                    model: widget.model,
                    navigation: widget.secondaryPanel,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The secondary panel shown in the expanded layout (SPEC §16.1).
///
/// Public so the main workspace can show the same conversation details beside
/// the panel host.
class ChatSecondaryPanel extends StatelessWidget {
  /// Creates the secondary panel.
  const ChatSecondaryPanel({super.key, required this.model, this.navigation});

  final ChatPresentationModel model;
  final Widget? navigation;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final pending = model.pendingConfirmation == null ? 0 : 1;
    // The panel hugs its content instead of stretching to the window height,
    // so a short details list does not leave a large empty block below it.
    // It still scrolls when the navigation and details outgrow the viewport.
    return SingleChildScrollView(
      padding: EdgeInsets.all(tokens.spacing.medium),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (navigation != null) ...<Widget>[
            navigation!,
            Divider(height: tokens.spacing.large),
          ],
          Text(
            l10n.chatSecondaryPanelTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: tokens.spacing.medium),
          Text(l10n.chatMessageCount(model.items.length)),
          SizedBox(height: tokens.spacing.small),
          Text(l10n.chatPendingConfirmations(pending)),
        ],
      ),
    );
  }
}
