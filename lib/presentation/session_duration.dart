/// Shared formatting of the live voice-session duration.
library;

/// Formats [duration] as `mm:ss` (minutes may exceed 59).
String formatSessionDuration(Duration duration) {
  final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final minutes = (total ~/ 60).toString().padLeft(2, '0');
  final seconds = (total % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
