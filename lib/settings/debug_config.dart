/// Debug-only configuration helpers (SPEC_.md debug amendments 2026-12-05).
///
/// Raw secrets and a local debug server URL must never affect a release build.
/// [debugConfigEnabled] is the single build-level switch: `true` in debug and
/// test builds, `false` in release. A host or test may still override it through
/// `AppConfigBootstrapOptions.debugMode` to prove the release behavior.
library;

import 'package:flutter/foundation.dart' show kDebugMode;

/// Whether debug-only configuration (`debug`, `debug_secrets`) is active.
bool get debugConfigEnabled => kDebugMode;

/// Parses `debug.server_base_url` into an origin URI.
///
/// Accepts only an absolute `http://` or `https://` URL with no path, query or
/// fragment (for example `http://localhost:8081`). An empty, malformed or
/// unsupported value returns `null`, so the caller keeps the same-origin
/// behavior (fail-closed).
Uri? parseDebugServerOrigin(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (uri.path.isNotEmpty && uri.path != '/') return null;
  if (uri.hasQuery || uri.hasFragment) return null;
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  );
}
