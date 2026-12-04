/// Web platform: the origin the application was loaded from.
///
/// `Uri.base` is the document base URI in Flutter Web (the page URL, including
/// the scheme, host and non-default port). Deriving the origin here avoids a
/// `dart:js_interop` dependency for a value the platform already exposes.
library;

/// Origin of the loaded page, or `null` for a non-HTTP(S) context.
Uri? get defaultWebOrigin {
  final base = Uri.base;
  if (base.scheme != 'http' && base.scheme != 'https') return null;
  if (base.host.isEmpty) return null;
  return Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
  );
}
