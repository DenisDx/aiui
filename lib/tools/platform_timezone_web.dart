/// Web platform: the browser's resolved IANA time zone.
///
/// Uses `Intl.DateTimeFormat().resolvedOptions().timeZone` through
/// `dart:js_interop`; any failure falls back to `UTC` in the wrapper.
library;

import 'dart:js_interop';

@JS('Intl.DateTimeFormat')
extension type _DateTimeFormat._(JSObject _) implements JSObject {
  external factory _DateTimeFormat();
  external _ResolvedDateTimeFormatOptions resolvedOptions();
}

extension type _ResolvedDateTimeFormatOptions._(JSObject _) implements JSObject {
  external String get timeZone;
}

/// Browser IANA time zone name, or empty when unavailable.
String get deviceTimezone {
  try {
    return _DateTimeFormat().resolvedOptions().timeZone.trim();
  } on Object {
    return '';
  }
}
