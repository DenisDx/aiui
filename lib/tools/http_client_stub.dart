/// Fallback for platforms without a selected HTTP client backend.
library;

import 'http_client.dart';

/// Returns a client that fails explicitly on send.
///
/// Assembling the built-in tool set must not fail on a platform without a
/// network backend: a memory-only build never sends a request (N4B-03). The
/// failure is deferred to [UnavailableHttpClient.send].
HttpClientPort createPlatformHttpClient() => const UnavailableHttpClient();
