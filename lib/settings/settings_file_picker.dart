/// Platform file dialogs for configuration save/load and chat attachments.
///
/// The interfaces are injectable and cancellation-safe: `null`/`false` means
/// the user cancelled and nothing changed. The Web implementation uses a
/// browser file input for open and a user-initiated download for save. The
/// native implementation is a `MethodChannel` contract (`aiui/file_picker`)
/// that the platform shell must answer; when no handler is installed the picker
/// reports itself unavailable rather than pretending a dialog opened.
library;

import '../presentation/chat_backend.dart';
import 'settings_file_picker_stub.dart'
    if (dart.library.io) 'settings_file_picker_io.dart'
    if (dart.library.js_interop) 'settings_file_picker_web.dart'
    as platform;

/// A file chosen for configuration import.
final class PickedConfigFile {
  /// Creates a picked configuration file.
  ///
  /// [oversized] is set when the platform reported a size above the limit
  /// passed to [AppConfigFilePicker.openConfig] and therefore did not read the
  /// payload: [bytes] is empty in that case.
  const PickedConfigFile({
    required this.name,
    required this.bytes,
    this.mime,
    this.oversized = false,
  });

  /// Display name; never a storage path.
  final String name;

  /// Raw bytes, checked for UTF-8 by the controller.
  final List<int> bytes;

  /// Browser/OS supplied MIME type, when known.
  final String? mime;

  /// Whether the file was refused before its payload was read.
  final bool oversized;
}

/// Opens and saves configuration files.
abstract interface class AppConfigFilePicker {
  /// Whether the platform dialog is usable.
  bool get available;

  /// Opens a configuration file, or returns `null` when cancelled/unavailable.
  ///
  /// [maxBytes], when supplied, is a preflight limit: the platform reports an
  /// oversized file as [PickedConfigFile.oversized] without reading it.
  Future<PickedConfigFile?> openConfig({int? maxBytes});

  /// Saves [text]; returns `false` when cancelled/unavailable.
  ///
  /// The controller exports before calling this; a `false` result never changes
  /// the revision or active settings.
  Future<bool> saveText({required String suggestedName, required String text});
}

/// A picker that reports every dialog as unavailable.
final class UnavailableAppConfigFilePicker implements AppConfigFilePicker {
  /// Creates the unavailable picker.
  const UnavailableAppConfigFilePicker([this.reason = 'not available']);

  /// Human-readable reason.
  final String reason;

  @override
  bool get available => false;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) async => null;

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async => false;
}

/// Creates the platform configuration picker.
AppConfigFilePicker createPlatformAppConfigFilePicker() =>
    platform.createPlatformAppConfigFilePicker();

/// Creates the platform chat attachment picker, or `null` when the platform
/// dialog is unavailable.
///
/// The attach button enablement is a step 8b UI concern; this function returns
/// `null` rather than a picker that silently does nothing.
ChatFilePicker? createPlatformChatFilePicker() =>
    platform.createPlatformChatFilePicker();

/// Selects multiple files (or a whole directory) in the UI.
///
/// Returns an empty list when cancelled. When [directory] is true the platform
/// picks a folder and returns every file under it (recursively); otherwise it
/// returns the individually selected files.
typedef MultiFilePicker = Future<List<PickedFile>> Function({bool directory});

/// Creates the platform multi-file picker, or `null` when unavailable.
MultiFilePicker? createPlatformMultiFilePicker() =>
    platform.createPlatformMultiFilePicker();
