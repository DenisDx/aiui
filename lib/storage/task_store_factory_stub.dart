/// Fallback for platforms without a selected task-store backend.
library;

import 'package:aiui_core/aiui_core.dart';

/// Throws because no platform task-store backend is available.
TaskStore createPlatformTaskStore() {
  throw UnsupportedError(
    'no persistent task store backend is available for this platform; '
    'inject a TaskStore into bootstrapAiui',
  );
}
