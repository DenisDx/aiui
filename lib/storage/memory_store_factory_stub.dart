/// Fallback for platforms without a selected memory-store backend.
library;

import 'package:aiui_core/aiui_core.dart';

/// Throws because no platform memory-store backend is available.
MemoryStore createPlatformMemoryStore() {
  throw UnsupportedError(
    'no persistent memory store backend is available for this platform; '
    'inject a MemoryStore into bootstrapAiui',
  );
}
