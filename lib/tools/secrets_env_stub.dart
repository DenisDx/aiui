/// Fallback secrets source for unknown platforms.
library;

import 'secrets.dart';

/// Returns an empty provider when no platform source is available.
SecretsProvider createPlatformSecretsProvider() => const EmptySecretsProvider();
