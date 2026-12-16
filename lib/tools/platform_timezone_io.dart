/// Native platform: the host's current time zone name.
library;

/// Native time zone name from `DateTime.now().timeZoneName`, or empty when the
/// platform does not report one (the wrapper falls back to `UTC`).
String get deviceTimezone {
  try {
    return DateTime.now().timeZoneName;
  } on Object {
    return '';
  }
}
