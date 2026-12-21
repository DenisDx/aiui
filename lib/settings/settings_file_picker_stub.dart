/// Fallback file dialogs: no platform handler is compiled.
library;

import '../presentation/chat_backend.dart';
import 'settings_file_picker.dart';

/// Returns an explicitly unavailable configuration picker.
AppConfigFilePicker createPlatformAppConfigFilePicker() =>
    const UnavailableAppConfigFilePicker('no platform file dialog');

/// No chat picker is available.
ChatFilePicker? createPlatformChatFilePicker() => null;

/// No multi-file picker is available.
MultiFilePicker? createPlatformMultiFilePicker() => null;
