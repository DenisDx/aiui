/// Device time zone name for the default `application.timezone` value.
///
/// Native builds use `DateTime.now().timeZoneName`; Web resolves the browser's
/// IANA zone through `Intl.DateTimeFormat().resolvedOptions().timeZone` and
/// falls back to `UTC` when unavailable. The conditional import keeps
/// `dart:js_interop` out of native builds.
library;

import 'platform_timezone_stub.dart'
    if (dart.library.io) 'platform_timezone_io.dart'
    if (dart.library.js_interop) 'platform_timezone_web.dart'
    as platform;

/// Best-effort device time zone name, never empty.
String deviceTimezone() {
  final value = platform.deviceTimezone.trim();
  return value.isEmpty ? 'UTC' : value;
}
