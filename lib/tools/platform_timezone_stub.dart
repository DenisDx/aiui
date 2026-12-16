/// Unknown platform fallback for the device time zone.
library;

/// Unknown platforms report no zone; the wrapper falls back to `UTC`.
String get deviceTimezone => '';
