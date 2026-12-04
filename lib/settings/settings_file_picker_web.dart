/// Browser file dialogs: a file input for open and a download for save.
///
/// `cancel` on the input is not an error: the future completes with `null` and
/// no state changes. The save path is a user-initiated download, as SPEC §10.3
/// requires on Web; there is no browser save-path dialog to cancel.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../presentation/chat_backend.dart';
import 'settings_file_picker.dart';

/// Web picker over a temporary `<input type="file">`.
final class WebAppConfigFilePicker implements AppConfigFilePicker {
  /// Creates the picker.
  const WebAppConfigFilePicker();

  @override
  bool get available => true;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) => _open(
    accept: '.json5,.json,.jsonc,application/json,text/plain',
    maxBytes: maxBytes,
  );

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async {
    final blob = web.Blob(
      <JSAny>[text.toJS].toJS,
      web.BlobPropertyBag(type: 'application/json5;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = suggestedName
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    // Revoke after the browser has started the download.
    Future<void>.delayed(const Duration(seconds: 1), () {
      web.URL.revokeObjectURL(url);
    });
    return true;
  }
}

/// Creates the Web picker.
AppConfigFilePicker createPlatformAppConfigFilePicker() =>
    const WebAppConfigFilePicker();

/// Creates the Web attachment picker.
ChatFilePicker? createPlatformChatFilePicker() => _pickAttachment;

Future<PickedFile?> _pickAttachment() async {
  final picked = await _open(accept: '');
  if (picked == null) return null;
  return PickedFile(
    name: picked.name,
    mime: picked.mime,
    bytes: Uint8List.fromList(picked.bytes),
  );
}

Future<PickedConfigFile?> _open({required String accept, int? maxBytes}) {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..style.display = 'none';
  web.document.body?.append(input);
  final completer = Completer<PickedConfigFile?>();
  var finished = false;

  void finish(PickedConfigFile? value) {
    if (finished) return;
    finished = true;
    input.remove();
    if (!completer.isCompleted) completer.complete(value);
  }

  input.onchange = ((JSAny? _) {
    final files = input.files;
    if (files == null || files.length == 0) {
      finish(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      finish(null);
      return;
    }
    if (maxBytes != null && file.size > maxBytes) {
      // The browser already knows the size; do not allocate the payload.
      finish(
        PickedConfigFile(
          name: file.name,
          bytes: const <int>[],
          mime: file.type.isEmpty ? null : file.type,
          oversized: true,
        ),
      );
      return;
    }
    file
        .arrayBuffer()
        .toDart
        .then((buffer) {
          finish(
            PickedConfigFile(
              name: file.name,
              mime: file.type.isEmpty ? null : file.type,
              bytes: buffer.toDart.asUint8List(),
            ),
          );
        })
        .catchError((Object _) {
          finish(null);
        });
  }).toJS;
  input.oncancel = ((JSAny? _) {
    finish(null);
  }).toJS;
  input.click();
  return completer.future;
}
