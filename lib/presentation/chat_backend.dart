/// Typed contracts between the chat presentation layer and its backend.
///
/// The presentation model calls [ChatCommandSink] methods; the core-runtime
/// side (the `screen_chat` node) implements them and turns each call into a
/// typed packet (SPEC §9.2, §17.1). [ChatBackend] adds the display-event stream
/// the model subscribes to. Widgets depend only on the presentation model.
library;

import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';

/// A file selected in the UI: its display name and raw bytes.
///
/// The platform file dialog is an application seam; the demo and tests provide
/// prepared values, so this layer never touches a file system or network.
final class PickedFile {
  /// Creates a picked file.
  PickedFile({
    required this.name,
    required this.bytes,
    this.mime,
    this.relativePath,
  });

  /// Name shown to the user (not part of the wire attachment).
  final String name;

  /// Path relative to the picked folder (POSIX `/`-separated), when known.
  final String? relativePath;

  /// Raw file content.
  final Uint8List bytes;

  /// MIME type supplied by the picker, when known.
  final String? mime;
}

/// Selects one file in the UI, or returns `null` when cancelled.
///
/// The platform implementation is an application seam: the demo and tests
/// inject prepared pickers, so the presentation layer itself performs no file
/// system or network access (SEP-01).
typedef ChatFilePicker = Future<PickedFile?> Function();

/// Typed dialog commands sent from the presentation layer to the runtime.
abstract interface class ChatCommandSink {
  /// Sends typed [text], optionally with [attachments] inside `text.input`.
  ///
  /// Returns `false` when the command was rejected (for example an empty
  /// message with no attachments).
  bool sendText(String text, {List<Attachment> attachments = const []});

  /// Emits `attachment.added` for an attachment without accompanying text.
  bool attach(Attachment attachment);

  /// Emits the `cancel` command (stop button / barge-in request).
  bool cancel();

  /// Answers a pending confirmation; returns `false` when it is not owned.
  bool respondConfirmation(String callId, {required bool allow});
}

/// A backend that accepts typed commands and publishes display events.
abstract interface class ChatBackend implements ChatCommandSink {
  /// Events to display (`text.*`, `transcript.*`, `tool.status`, `task.*`,
  /// `confirmation.required`, `session.error`, ...).
  Stream<EventPacket> get displayEvents;
}

/// Builds a wire [Attachment] from a picked file.
///
/// [id] must be unique within the message. The name is view-only; the wire
/// attachment carries MIME type, size and inline bytes.
Attachment attachmentFromPickedFile(String id, PickedFile file) {
  final bytes = Uint8List.fromList(file.bytes);
  return Attachment(
    id: id,
    mime: file.mime ?? _mimeForName(file.name),
    size: bytes.length,
    data: bytes,
  );
}

/// Minimal MIME guess from a file extension; unknown types are binary.
String _mimeForName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return 'application/octet-stream';
  switch (name.substring(dot + 1).toLowerCase()) {
    case 'txt':
      return 'text/plain';
    case 'md':
      return 'text/markdown';
    case 'json':
      return 'application/json';
    case 'csv':
      return 'text/csv';
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'webp':
      return 'image/webp';
    case 'pdf':
      return 'application/pdf';
    case 'wav':
      return 'audio/wav';
    case 'mp3':
      return 'audio/mpeg';
    default:
      return 'application/octet-stream';
  }
}
