/// Native file dialogs over a `MethodChannel` contract.
///
/// The Flutter platform shell answers `aiui/file_picker`:
///
/// * `openConfig` → the selected absolute path, or `null` on cancel.
/// * `saveConfig` with `{name, text}` → `true` when written, `false` on cancel.
/// * `openAttachment` → the selected absolute path, or `null` on cancel.
/// * `openMusicFiles` with `{directory}` → the selected absolute paths, or
///   empty/`null` on cancel.
///
/// This package provides the Dart side and keeps the contract small; the
/// platform shell is not part of the settings foundation write scope. A missing
/// handler is treated as a cancelled dialog and never changes state.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import '../presentation/chat_backend.dart';
import 'settings_file_picker.dart';

const MethodChannel _channel = MethodChannel('aiui/file_picker');

/// Native picker backed by the platform channel.
final class NativeAppConfigFilePicker implements AppConfigFilePicker {
  /// Creates the picker.
  const NativeAppConfigFilePicker();

  @override
  bool get available => true;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) async {
    final path = await _invokeString('openConfig');
    if (path == null) return null;
    final file = File(path);
    final name = file.uri.pathSegments.isEmpty
        ? path
        : file.uri.pathSegments.last;
    try {
      // Preflight before allocating the payload.
      if (maxBytes != null && await file.length() > maxBytes) {
        return PickedConfigFile(
          name: name,
          bytes: const <int>[],
          oversized: true,
        );
      }
      return PickedConfigFile(name: name, bytes: await file.readAsBytes());
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'saveConfig',
        <String, Object?>{'name': suggestedName, 'text': text},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// Creates the native picker.
AppConfigFilePicker createPlatformAppConfigFilePicker() =>
    const NativeAppConfigFilePicker();

/// Creates the native attachment picker.
ChatFilePicker? createPlatformChatFilePicker() => _pickAttachment;

/// Creates the native multi-file/folder picker.
MultiFilePicker? createPlatformMultiFilePicker() => _pickFiles;

Future<PickedFile?> _pickAttachment() async {
  final path = await _invokeString('openAttachment');
  if (path == null) return null;
  final file = File(path);
  try {
    final bytes = await file.readAsBytes();
    return PickedFile(
      name: file.uri.pathSegments.isEmpty ? path : file.uri.pathSegments.last,
      bytes: bytes,
    );
  } on FileSystemException {
    return null;
  }
}

Future<List<PickedFile>> _pickFiles({bool directory = false}) async {
  final List<dynamic>? paths;
  try {
    paths = await _channel.invokeMethod<List<dynamic>>(
      'openMusicFiles',
      <String, Object?>{'directory': directory},
    );
  } on MissingPluginException {
    return const <PickedFile>[];
  } on PlatformException {
    return const <PickedFile>[];
  }
  if (paths == null || paths.isEmpty) return const <PickedFile>[];
  final picked = <PickedFile>[];
  for (final raw in paths) {
    if (raw is! String) continue;
    final file = File(raw);
    try {
      final bytes = await file.readAsBytes();
      picked.add(
        PickedFile(
          name: file.uri.pathSegments.isEmpty
              ? raw
              : file.uri.pathSegments.last,
          relativePath: null,
          bytes: bytes,
        ),
      );
    } on FileSystemException {
      // Skip unreadable files; the rest of the selection still uploads.
    }
  }
  return picked;
}

Future<String?> _invokeString(String method) async {
  try {
    return await _channel.invokeMethod<String>(method);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
