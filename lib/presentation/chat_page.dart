/// Thin chat widgets (SPEC §9.2, §17.1, SEP-01).
///
/// Widgets render [ChatPresentationModel] state and call its typed commands.
/// They contain no network, audio, agent-loop or permission logic. Material
/// defaults are used as-is; design tokens, adaptive layout and localization
/// arrive in step 9.
library;

// aiset_flutter still imports package:flutter/material.dart (Flutter 3.47
// minimum); aiui keeps the same Material library for type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'chat_backend.dart';
import 'chat_presentation_model.dart';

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
  });

  /// Presentation state and commands.
  final ChatPresentationModel model;

  /// Platform file-selection seam.
  final ChatFilePicker? filePicker;

  /// App-bar title.
  final String title;

  /// Extra app-bar actions (the application menu).
  final List<Widget> actions;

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
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Confirmation required'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(pending.tool, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Text(pending.target),
          ],
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('chat-confirm-reject'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Reject'),
          ),
          FilledButton(
            key: const Key('chat-confirm-allow'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Allow'),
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
    final staged = widget.model.stagedAttachments;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: widget.actions),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(child: _buildMessages(context)),
            if (staged.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final entry in staged)
                        InputChip(
                          label: Text(entry.name),
                          onDeleted: () => widget.model.removeStaged(entry.id),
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
    if (items.isEmpty) {
      return const Center(child: Text('No messages yet'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (context, index) => _ChatItemTile(item: items[index]),
    );
  }

  Widget _buildComposer(BuildContext context) {
    final canAttach = widget.filePicker != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          IconButton(
            key: const Key('chat-attach'),
            tooltip: 'Attach a file',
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
              decoration: const InputDecoration(
                hintText: 'Type a message',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          IconButton(
            key: const Key('chat-stop'),
            tooltip: 'Stop the current answer',
            onPressed: widget.model.cancel,
            icon: const Icon(Icons.stop_circle_outlined),
          ),
          IconButton.filled(
            key: const Key('chat-send'),
            tooltip: 'Send',
            onPressed: _send,
            icon: const Icon(Icons.send),
          ),
        ],
      ),
    );
  }
}

/// One dialog entry rendered with Material defaults.
class _ChatItemTile extends StatelessWidget {
  const _ChatItemTile({required this.item});

  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    switch (item) {
      case ChatUserMessageItem(:final text, :final fileNames):
        return _Bubble(
          alignment: Alignment.centerRight,
          color: theme.colorScheme.primaryContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (text.isNotEmpty) Text(text),
              for (final name in fileNames)
                Text('Attachment: $name', style: theme.textTheme.bodySmall),
            ],
          ),
        );
      case ChatAssistantMessageItem(
        :final text,
        :final complete,
        :final cancelled,
      ):
        return _Bubble(
          alignment: Alignment.centerLeft,
          color: theme.colorScheme.surfaceContainerHighest,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(text.isEmpty ? '…' : text),
              if (!complete && !cancelled)
                Text('streaming…', style: theme.textTheme.bodySmall),
              if (cancelled)
                Text('cancelled', style: theme.textTheme.bodySmall),
            ],
          ),
        );
      case ChatTranscriptItem(:final text, :final isFinal):
        return _Bubble(
          alignment: Alignment.centerLeft,
          color: theme.colorScheme.secondaryContainer,
          child: Text(
            isFinal ? 'Transcript: $text' : 'Transcript (partial): $text',
            style: theme.textTheme.bodySmall,
          ),
        );
      case ChatToolStatusItem(
        :final tool,
        :final state,
        :final text,
        :final isError,
      ):
        return ListTile(
          dense: true,
          leading: Icon(
            isError ? Icons.error_outline : Icons.build_outlined,
            color: isError ? theme.colorScheme.error : null,
          ),
          title: Text('$tool: $state'),
          subtitle: text == null ? null : Text(text),
        );
      case ChatTaskItem(:final taskId, :final state, :final tool):
        return ListTile(
          dense: true,
          leading: const Icon(Icons.task_outlined),
          title: Text('Task ${tool ?? ''}: $state'),
          subtitle: Text(taskId),
        );
      case ChatConfirmationItem(:final tool, :final target, :final resolved):
        return ListTile(
          dense: true,
          leading: Icon(
            resolved ? Icons.check_circle_outline : Icons.shield_outlined,
          ),
          title: Text('Confirmation: $tool'),
          subtitle: Text(target),
          trailing: resolved ? const Text('answered') : null,
        );
      case ChatErrorItem(:final code, :final text):
        return ListTile(
          dense: true,
          leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
          title: Text(text),
          subtitle: Text(code),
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
    return Align(
      alignment: alignment,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
    );
  }
}
