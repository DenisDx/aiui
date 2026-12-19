/// The conversation view (SPEC §9.2, §17.1, SEP-01, §16).
///
/// [ChatConversation] renders [ChatPresentationModel] state and calls its typed
/// commands. It contains no network, audio, agent-loop or permission logic.
/// Spacing, colours and typography come from [AiuiTokens]; every user-visible
/// string comes from ARB (SPEC §16.5); the width follows the working-area
/// settings (SPEC §16.1). It is reused by the standalone [ChatPage] and by the
/// `chat` large panel of the main workspace.
library;

import 'dart:async';
import 'dart:math' as math;

// aiset_flutter still imports package:flutter/material.dart (Flutter 3.47
// minimum); aiui keeps the same Material library for type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyEvent,
        KeyRepeatEvent,
        KeyUpEvent,
        LogicalKeyboardKey;

import 'aiui_layout.dart';
import 'chat_backend.dart';
import 'chat_presentation_model.dart';
import 'l10n/l10n.dart';
import 'theme/aiui_tokens.dart';

/// The messages, staged attachments and composer of the conversation.
class ChatConversation extends StatefulWidget {
  /// Creates the conversation.
  ///
  /// [filePicker] is the application seam for choosing a file; when `null` the
  /// attach button is disabled. [codexChoices], [selectedCodexId] and
  /// [onCodexSelected] add the "change codex" radio menu before the attach
  /// button; the menu appears when a callback and at least one choice exist.
  const ChatConversation({
    super.key,
    required this.model,
    this.filePicker,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
    this.applyContentWidth = true,
    this.controller,
    this.codexChoices = const <({String id, String description})>[],
    this.selectedCodexId,
    this.onCodexSelected,
    this.composerKey,
  });

  /// Presentation state and commands.
  final ChatPresentationModel model;

  /// Platform file-selection seam.
  final ChatFilePicker? filePicker;

  /// Codexes offered by the composer's "change codex" menu.
  final List<({String id, String description})> codexChoices;

  /// The persisted selection shown with a checkmark in the codex menu.
  final String? selectedCodexId;

  /// Switches the live sessions to the selected codex; `null` hides the menu.
  final Future<void> Function(String codexId)? onCodexSelected;

  /// Key the host attaches to the composer so it can position a SnackBar above
  /// the input row (which otherwise sits at the very bottom).
  final GlobalKey? composerKey;

  /// Pixel threshold of the adaptive working area (SPEC §16.4).
  final int maxWidthPx;

  /// Viewport share of the adaptive working area (SPEC §16.4).
  final int widthPercent;

  /// Whether this widget applies `ui.layout.width_percent`/`max_width_px`.
  ///
  /// The main workspace already wraps the whole panel host in
  /// [AiuiContentWidth], so the chat panel disables the duplicate wrapper (and
  /// its nested resize handle).
  final bool applyContentWidth;

  /// Optional composer controller owned by the host page.
  ///
  /// Supplying it keeps typed text when the adaptive layout moves the
  /// conversation to another subtree (SPEC §16.1); when omitted the widget owns
  /// and disposes its controller.
  final TextEditingController? controller;

  @override
  State<ChatConversation> createState() => _ChatConversationState();
}

class _ChatConversationState extends State<ChatConversation> {
  TextEditingController? _fallbackInput;
  String? _shownConfirmation;

  /// Composer height chosen by dragging the top handle, or `null` for auto.
  double? _manualComposerHeight;

  /// Measured natural composer height at the start of a drag (the floor).
  double? _autoComposerHeight;

  /// Measures the input box while it is in auto-height mode.
  final GlobalKey _composerInputKey = GlobalKey();

  TextEditingController get _input =>
      widget.controller ?? (_fallbackInput ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onModelChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncConfirmation());
  }

  @override
  void didUpdateWidget(ChatConversation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.model, widget.model)) {
      oldWidget.model.removeListener(_onModelChanged);
      widget.model.addListener(_onModelChanged);
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModelChanged);
    _fallbackInput?.dispose();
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

  /// Enter sends; Alt+Enter and Shift+Enter insert a newline.
  ///
  /// Handled on the focus ancestor so the key event is consumed before the
  /// multiline [TextField] receives it as text input.
  KeyEventResult _onComposerKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // Holding Enter must not repeat a send or fall through to a newline.
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed || keyboard.isShiftPressed) {
      _insertNewline();
    } else {
      // Plain Enter, Ctrl+Enter and Cmd+Enter all send.
      _send();
    }
    return KeyEventResult.handled;
  }

  /// Replaces the selection (or caret) with a newline and moves the caret
  /// after it.
  void _insertNewline() {
    final value = _input.value;
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    _input.value = value.copyWith(
      text: text.replaceRange(start, end, '\n'),
      selection: TextSelection.collapsed(offset: start + 1),
      composing: TextRange.empty,
    );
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
    final tokens = AiuiTokens.of(context);
    final staged = widget.model.stagedAttachments;
    final conversation = AiuiConversationWidth(
      widthPercent: widget.widthPercent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final panelHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : MediaQuery.sizeOf(context).height;
          return Column(
            children: <Widget>[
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
                          aiuiL10n(context)
                              .chatStagedAttachments(staged.length),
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
              _buildComposer(context, panelHeight),
            ],
          );
        },
      ),
    );
    if (!widget.applyContentWidth) return conversation;
    return AiuiContentWidth(
      maxWidthPx: widget.maxWidthPx,
      widthPercent: widget.widthPercent,
      child: conversation,
    );
  }

  Widget _buildMessages(BuildContext context) {
    final items = widget.model.items;
    final tokens = AiuiTokens.of(context);
    if (items.isEmpty) {
      final theme = Theme.of(context);
      final l10n = aiuiL10n(context);
      return Center(
        child: SingleChildScrollView(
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
        ),
      );
    }
    final pinnedNote = widget.model.pinnedNote;
    // Wide screens keep the readable conversation width (SPEC §16.1): the
    // list is capped and centred instead of spreading bubbles to the window
    // edges. The list is reversed so a short conversation sits on the
    // composer rather than leaving dead space above it, and the newest item
    // stays in view while an answer streams. The pinned note banner sits
    // above the list so it never scrolls away.
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: tokens.layout.conversationMaxWidth,
        ),
        child: Column(
          children: <Widget>[
            if (pinnedNote != null) _PinnedNoteBanner(text: pinnedNote.text),
            Expanded(
              child: SelectionArea(
                child: ListView.builder(
                  key: const Key('chat-message-list'),
                  reverse: true,
                  padding: EdgeInsets.all(
                    tokens.spacing.medium * tokens.density.scale,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) =>
                      _ChatItemTile(item: items[items.length - 1 - index]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(BuildContext context, double panelHeight) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final canAttach = widget.filePicker != null;
    final autoLimit = panelHeight * 0.3;
    final maxDrag = math.max(
      0.0,
      math.min(panelHeight * 0.9, panelHeight - 50),
    );
    final manual = _manualComposerHeight;
    final expanded = manual != null;
    final constraints = manual == null
        ? BoxConstraints(maxHeight: autoLimit)
        : BoxConstraints.tightFor(height: manual.clamp(0.0, maxDrag));
    return DecoratedBox(
      key: widget.composerKey,
      decoration: BoxDecoration(
        color: tokens.palette.surface,
        border: BorderDirectional(
          top: BorderSide(
            color: tokens.palette.outline.withValues(alpha: 0.4),
            width: tokens.geometry.borderWidth,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _composerResizeHandle(context, panelHeight),
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.small,
              tokens.spacing.extraSmall,
              tokens.spacing.small,
              tokens.spacing.small,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (widget.onCodexSelected != null &&
                    widget.codexChoices.isNotEmpty) ...<Widget>[
                  PopupMenuButton<String>(
                    key: const Key('chat-codex'),
                    tooltip: l10n.chatChangeCodex,
                    icon: const Icon(Icons.person),
                    onSelected: (id) {
                      final onSelected = widget.onCodexSelected;
                      if (onSelected != null) unawaited(onSelected(id));
                    },
                    itemBuilder: (context) => <PopupMenuEntry<String>>[
                      for (final choice in widget.codexChoices)
                        CheckedPopupMenuItem<String>(
                          value: choice.id,
                          checked: choice.id == widget.selectedCodexId,
                          child: Text(
                            choice.description.isEmpty
                                ? choice.id
                                : '${choice.id} — ${choice.description}',
                          ),
                        ),
                    ],
                  ),
                  SizedBox(width: tokens.spacing.small),
                ],
                IconButton(
                  key: const Key('chat-attach'),
                  tooltip: l10n.chatAttach,
                  onPressed: canAttach ? _pickAttachment : null,
                  icon: const Icon(Icons.attach_file),
                ),
                SizedBox(width: tokens.spacing.small),
                Expanded(
                  child: KeyedSubtree(
                    key: _composerInputKey,
                    child: Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: _onComposerKeyEvent,
                      child: ConstrainedBox(
                        constraints: constraints,
                        child: TextField(
                          key: const Key('chat-input'),
                          controller: _input,
                          minLines: expanded ? null : 1,
                          maxLines: null,
                          expands: expanded,
                          textAlignVertical: TextAlignVertical.top,
                          textInputAction: TextInputAction.newline,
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
                    ),
                  ),
                ),
                SizedBox(width: tokens.spacing.small),
                // Stop is only meaningful while an answer streams; hiding it
                // when idle gives the composer back its width on a phone.
                if (widget.model.isResponseStreaming)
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
        ],
      ),
    );
  }

  /// Thin drag strip on the composer's top edge.
  Widget _composerResizeHandle(BuildContext context, double panelHeight) {
    final tokens = AiuiTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        key: const Key('chat-composer-resize'),
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => _captureAutoComposerHeight(context),
        onVerticalDragUpdate: (details) =>
            _resizeComposer(details.delta.dy, panelHeight),
        onVerticalDragEnd: (_) => _finishComposerResize(),
        onVerticalDragCancel: _finishComposerResize,
        child: SizedBox(
          height: 10,
          child: Center(
            child: Container(
              width: 40,
              height: 2,
              color: tokens.palette.outline.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }

  void _captureAutoComposerHeight(BuildContext context) {
    final box =
        _composerInputKey.currentContext?.findRenderObject() as RenderBox?;
    final tokens = AiuiTokens.of(context);
    final textDirection = Directionality.of(context);
    final style = Theme.of(context).textTheme.bodyLarge;
    double estimatedContentHeight() {
      if (box == null || !box.hasSize) return 0;
      final painter =
          TextPainter(
            text: TextSpan(
              text: _input.text.isEmpty ? ' ' : _input.text,
              style: style,
            ),
            textDirection: textDirection,
          )..layout(
            maxWidth: math.max(
              1.0,
              box.size.width - tokens.spacing.small * 2 - 2,
            ),
          );
      return painter.height + tokens.spacing.small * 2 + 2;
    }

    if (_manualComposerHeight == null) {
      if (box != null && box.hasSize) _autoComposerHeight = box.size.height;
      return;
    }
    // While manually constrained the box height is the manual height, so the
    // text's own height is estimated to keep the drag floor at the content.
    final estimate = estimatedContentHeight();
    if (estimate > 0) _autoComposerHeight = estimate;
  }

  void _resizeComposer(double delta, double panelHeight) {
    final auto = _autoComposerHeight;
    if (auto == null) return;
    final maxDrag = math.max(
      auto,
      math.min(panelHeight * 0.9, panelHeight - 50),
    );
    final base = _manualComposerHeight ?? auto;
    final next = (base - delta).clamp(auto, maxDrag);
    if ((next - base).abs() < 0.01) return;
    setState(() => _manualComposerHeight = next);
  }

  void _finishComposerResize() {
    final auto = _autoComposerHeight;
    final manual = _manualComposerHeight;
    if (auto != null && manual != null && manual <= auto + 0.5) {
      setState(() => _manualComposerHeight = null);
    }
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
          // The status belongs next to the confirmation it describes. A
          // `trailing` slot would push it to the far edge of a wide list, so
          // the title is a shrink-wrapped run instead.
          title: Wrap(
            spacing: tokens.spacing.small,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(l10n.chatConfirmation(tool)),
              if (resolved)
                Text(
                  l10n.chatAnswered,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          subtitle: Text(target),
        );
      case ChatNoteItem(:final text):
        return Container(
          margin: EdgeInsets.symmetric(vertical: tokens.spacing.extraSmall),
          padding: EdgeInsets.all(tokens.spacing.small),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.5,
            ),
            borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
            border: Border.all(
              color: theme.colorScheme.tertiary,
              width: tokens.geometry.borderWidth,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.sticky_note_2_outlined,
                size: 18,
                color: theme.colorScheme.tertiary,
              ),
              SizedBox(width: tokens.spacing.small),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.chatNote,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: tokens.spacing.extraSmall),
                    Text(text),
                  ],
                ),
              ),
            ],
          ),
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

/// The latest note, shown above the message list until another note replaces
/// it.
class _PinnedNoteBanner extends StatelessWidget {
  const _PinnedNoteBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AiuiTokens.of(context);
    final l10n = aiuiL10n(context);
    final inset = tokens.spacing.medium * tokens.density.scale;
    return Container(
      key: const Key('chat-pinned-note'),
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(
        inset,
        inset,
        inset,
        tokens.spacing.extraSmall,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.medium,
        vertical: tokens.spacing.small,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
        border: Border.all(
          color: theme.colorScheme.tertiary,
          width: tokens.geometry.borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.push_pin_outlined,
            size: 18,
            color: theme.colorScheme.onTertiaryContainer,
          ),
          SizedBox(width: tokens.spacing.small),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.chatNote,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: tokens.spacing.extraSmall),
                Text(text),
              ],
            ),
          ),
        ],
      ),
    );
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
