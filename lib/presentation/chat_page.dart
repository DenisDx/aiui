/// Thin chat widgets (SPEC §9.2, §17.1, SEP-01, §16).
///
/// Widgets render [ChatPresentationModel] state and call its typed commands.
/// They contain no network, audio, agent-loop or permission logic. Spacing,
/// colours and typography come from [AiuiTokens]; every user-visible string
/// comes from ARB (SPEC §16.5); the layout is chosen by available space
/// (SPEC §16.1).
library;

// aiset_flutter still imports package:flutter/material.dart (Flutter 3.47
// minimum); aiui keeps the same Material library for type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'aiui_layout.dart';
import 'chat_backend.dart';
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
    this.recordingPanel,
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

  /// Always-visible strip above the conversation (the voice recording panel).
  final Widget? recordingPanel;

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
  final TextEditingController _input = TextEditingController();
  String? _shownConfirmation;

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onModelChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncConfirmation());
  }

  @override
  void didUpdateWidget(ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.model, widget.model)) {
      oldWidget.model.removeListener(_onModelChanged);
      widget.model.addListener(_onModelChanged);
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModelChanged);
    _input.dispose();
    super.dispose();
  }

  void _onModelChanged() {
    if (!mounted) return;
    setState(() {});
    _syncConfirmation();
  }

  /// Shows the dialog for a new pending confirmation; never twice for one id.
  void _syncConfirmation() {
    if (!mounted) return;
    final pending = widget.model.pendingConfirmation;
    if (pending == null) {
      _shownConfirmation = null;
      return;
    }
    if (pending.callId == _shownConfirmation) return;
    _shownConfirmation = pending.callId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _presentConfirmation(pending);
    });
  }

  Future<void> _presentConfirmation(PendingChatConfirmation pending) async {
    if (!mounted) return;
    if (widget.model.pendingConfirmation?.callId != pending.callId) return;
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
        ),
        title: Text(l10n.chatConfirmationRequired),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(pending.tool, style: Theme.of(context).textTheme.titleSmall),
            SizedBox(height: tokens.spacing.small),
            Text(pending.target),
          ],
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('chat-confirm-reject'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.actionReject),
          ),
          FilledButton(
            key: const Key('chat-confirm-allow'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.actionAllow),
          ),
        ],
      ),
    );
    if (allow == null || !mounted) return;
    widget.model.respondConfirmation(pending.callId, allow: allow);
  }

  void _send() {
    final text = _input.text;
    final hadAttachments = widget.model.stagedAttachments.isNotEmpty;
    widget.model.sendText(text);
    if (text.trim().isNotEmpty || hadAttachments) _input.clear();
  }

  Future<void> _pickAttachment() async {
    final picker = widget.filePicker;
    if (picker == null) return;
    final file = await picker();
    if (file == null || !mounted) return;
    widget.model.attach(file);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: widget.actions),
      body: SafeArea(
        child: AiuiResponsiveBuilder(
          builder: (context, data) {
            final conversation = _buildConversation(context, data);
            if (!data.isExpanded) return conversation;
            final tokens = data.tokens;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  child: _ChatSecondaryPanel(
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

  Widget _buildConversation(BuildContext context, AiuiResponsiveData data) {
    final tokens = data.tokens;
    final staged = widget.model.stagedAttachments;
    return AiuiContentWidth(
      maxWidthPx: widget.maxWidthPx,
      widthPercent: widget.widthPercent,
      child: AiuiConversationWidth(
        child: Column(
          children: <Widget>[
            if (widget.recordingPanel != null) widget.recordingPanel!,
            Expanded(child: _buildMessages(context)),
            if (staged.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing.small,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        aiuiL10n(context).chatStagedAttachments(staged.length),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      SizedBox(height: tokens.spacing.extraSmall),
                      Wrap(
                        spacing: tokens.spacing.small,
                        runSpacing: tokens.spacing.extraSmall,
                        children: <Widget>[
                          for (final entry in staged)
                            InputChip(
                              label: Text(entry.name),
                              onDeleted: () =>
                                  widget.model.removeStaged(entry.id),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            _buildComposer(context),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages(BuildContext context) {
    final items = widget.model.items;
    final tokens = AiuiTokens.of(context);
    if (items.isEmpty) {
      final theme = Theme.of(context);
      final l10n = aiuiL10n(context);
      return Center(
        child: Padding(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.forum_outlined,
                size: tokens.spacing.extraLarge * 2,
                color: tokens.palette.onSurfaceVariant.withValues(alpha: 0.7),
              ),
              SizedBox(height: tokens.spacing.small),
              Text(
                l10n.chatNoMessages,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: tokens.spacing.extraSmall),
              Text(
                l10n.chatTypeMessage,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.palette.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    return SelectionArea(
      child: ListView.builder(
        padding: EdgeInsets.all(tokens.spacing.medium * tokens.density.scale),
        itemCount: items.length,
        itemBuilder: (context, index) => _ChatItemTile(item: items[index]),
      ),
    );
  }

  Widget _buildComposer(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final canAttach = widget.filePicker != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.palette.surface,
        border: BorderDirectional(
          top: BorderSide(
            color: tokens.palette.outline.withValues(alpha: 0.4),
            width: tokens.geometry.borderWidth,
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          tokens.spacing.small,
          tokens.spacing.extraSmall,
          tokens.spacing.small,
          tokens.spacing.small,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            IconButton(
              key: const Key('chat-attach'),
              tooltip: l10n.chatAttach,
              onPressed: canAttach ? _pickAttachment : null,
              icon: const Icon(Icons.attach_file),
            ),
            Expanded(
              child: TextField(
                key: const Key('chat-input'),
                controller: _input,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: l10n.chatTypeMessage,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing.small,
                    vertical: tokens.spacing.small,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const Key('chat-stop'),
              tooltip: l10n.chatStopAnswer,
              onPressed: widget.model.cancel,
              icon: const Icon(Icons.stop_circle_outlined),
            ),
            IconButton.filled(
              key: const Key('chat-send'),
              tooltip: l10n.chatSend,
              onPressed: _send,
              icon: const Icon(Icons.send),
            ),
          ],
        ),
      ),
    );
  }
}

/// The secondary panel shown in the expanded layout (SPEC §16.1).
class _ChatSecondaryPanel extends StatelessWidget {
  const _ChatSecondaryPanel({required this.model, this.navigation});

  final ChatPresentationModel model;
  final Widget? navigation;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final pending = model.pendingConfirmation == null ? 0 : 1;
    return ListView(
      padding: EdgeInsets.all(tokens.spacing.medium),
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
    );
  }
}

/// One dialog entry rendered with design tokens and ARB strings.
class _ChatItemTile extends StatelessWidget {
  const _ChatItemTile({required this.item});

  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AiuiTokens.of(context);
    final l10n = aiuiL10n(context);
    final timestamp = tokens.conversation.showTimestamps
        ? Padding(
            padding: EdgeInsets.only(bottom: tokens.spacing.extraSmall),
            child: Text(
              formatTimestamp(context, item.createdAt),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : null;
    switch (item) {
      case ChatUserMessageItem(:final text, :final fileNames):
        return Semantics(
          label: l10n.a11yUserMessage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              ?timestamp,
              _Bubble(
                alignment: Alignment.centerRight,
                color: theme.colorScheme.primaryContainer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (text.isNotEmpty) Text(text),
                    for (final name in fileNames)
                      Text(
                        l10n.chatAttachment(name),
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      case ChatAssistantMessageItem(
        :final text,
        :final complete,
        :final cancelled,
      ):
        return Semantics(
          label: l10n.a11yAssistantMessage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ?timestamp,
              _Bubble(
                alignment: Alignment.centerLeft,
                color: theme.colorScheme.surfaceContainerHighest,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(text.isEmpty ? '…' : text),
                    if (!complete && !cancelled)
                      Text(
                        l10n.chatStreaming,
                        style: theme.textTheme.bodySmall,
                      ),
                    if (cancelled)
                      Text(
                        l10n.chatCancelled,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      case ChatTranscriptItem(:final text, :final isFinal):
        return Semantics(
          label: l10n.a11yUserMessage,
          child: _Bubble(
            alignment: Alignment.centerLeft,
            color: theme.colorScheme.secondaryContainer,
            child: Text(
              isFinal
                  ? l10n.chatTranscript(text)
                  : l10n.chatTranscriptPartial(text),
              style: theme.textTheme.bodySmall,
            ),
          ),
        );
      case ChatToolStatusItem(
        :final tool,
        :final state,
        :final text,
        :final isError,
      ):
        return Semantics(
          label: l10n.a11yToolStatus,
          child: ListTile(
            dense: true,
            leading: Icon(
              isError ? Icons.error_outline : Icons.build_outlined,
              color: isError ? theme.colorScheme.error : null,
            ),
            title: Text(l10n.chatToolStatus(tool, localizedState(l10n, state))),
            subtitle: text == null ? null : Text(text),
          ),
        );
      case ChatTaskItem(:final taskId, :final state, :final tool):
        final localized = localizedState(l10n, state);
        return ListTile(
          dense: true,
          leading: const Icon(Icons.task_outlined),
          title: Text(
            tool == null
                ? l10n.chatTaskNoTool(localized)
                : l10n.chatTask(tool, localized),
          ),
          subtitle: Text(taskId),
        );
      case ChatConfirmationItem(:final tool, :final target, :final resolved):
        return ListTile(
          dense: true,
          leading: Icon(
            resolved ? Icons.check_circle_outline : Icons.shield_outlined,
          ),
          title: Text(l10n.chatConfirmation(tool)),
          subtitle: Text(target),
          trailing: resolved ? Text(l10n.chatAnswered) : null,
        );
      case ChatErrorItem(:final code, :final text):
        return Semantics(
          label: l10n.a11yErrorMessage,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
            title: Text(text.isEmpty ? l10n.chatSessionError : text),
            subtitle: tokens.conversation.showTechnicalDetails
                ? Text(l10n.chatErrorCode(code))
                : null,
          ),
        );
    }
  }
}

/// A left/right aligned message bubble.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.alignment,
    required this.color,
    required this.child,
  });

  final Alignment alignment;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return Align(
      alignment: alignment,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: tokens.spacing.extraSmall),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.medium,
          vertical: tokens.spacing.small,
        ),
        constraints: BoxConstraints(
          maxWidth: tokens.layout.conversationMaxWidth * 0.65,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
        ),
        child: child,
      ),
    );
  }
}
