/// Fallback recovery-key storage selection.
library;

import 'recovery_key_store.dart';

/// Throws because no recovery-key storage backend is available here.
RecoveryKeyStore createPlatformRecoveryKeyStore({String? filePath}) {
  throw UnsupportedError(
    'no recovery-key storage backend is available for this platform; inject a '
    'RecoveryKeyBackend',
  );
}
