/// Web secrets source: no process environment is exposed to the browser.
///
/// A Web deployment must inject the secrets it is allowed to use (the Qwen and
/// Brave keys live on the same-origin proxy in the approved Web policy). The
/// default is empty, never a hidden key embedded in the bundle.
library;

import 'secrets.dart';

/// Returns an empty provider on Web.
SecretsProvider createPlatformSecretsProvider() => const EmptySecretsProvider();
