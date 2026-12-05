/// The `get_current_time` demo tool (SPEC §12.4, DEMO-05).
///
/// The tool is a normal `request`-mode registration: the ContextBuilder inserts
/// the enabled declarations into the initial request, the model calls it through
/// the router, and the runtime emits `tool.status`/`tool.result`. The clock is
/// injectable so tests are deterministic. A `timezone` argument accepts `utc`,
/// `z` or a UTC offset such as `+02:00`; a fixed IANA database is deliberately
/// not bundled.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Tool declaration of the demo time tool.
const ToolSpec demoTimeToolSpec = ToolSpec(
  name: 'get_current_time',
  description:
      'Return the current system time. The optional timezone argument accepts '
      'UTC, Z or a UTC offset such as +02:00 or -0530.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'timezone': <String, Object?>{
        'type': 'string',
        'description': 'UTC, Z or a UTC offset (for example +02:00).',
      },
    },
    'additionalProperties': false,
  },
  mode: ToolMode.request,
);

/// Returns the demo time tool handler over [clock].
ToolHandler demoTimeToolHandler(DateTime Function() clock) => (call) async {
  final raw = call.arguments['timezone'];
  if (raw != null && raw is! String) {
    throw const FormatException('timezone must be a string');
  }
  final timezone = raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
  final reference = clock();
  final offset = timezone == null
      ? reference.timeZoneOffset
      : _parseOffset(timezone);
  final utc = reference.toUtc();
  final shifted = utc.add(offset);
  final wallClock = _withoutZoneSuffix(shifted.toIso8601String());
  final label = timezone == null
      ? _formatOffset(offset)
      : (offset == Duration.zero ? 'UTC' : _formatOffset(offset));
  return <String, Object?>{
    'iso8601': '$wallClock$label',
    'timezone': label,
    'epoch_ms': shifted.millisecondsSinceEpoch,
  };
};

Duration _parseOffset(String timezone) {
  final normalized = timezone.trim().toUpperCase();
  if (normalized == 'UTC' || normalized == 'Z' || normalized == 'GMT') {
    return Duration.zero;
  }
  final match = RegExp(r'^([+-])(\d{1,2})(?::?(\d{2}))?$')
      .firstMatch(normalized);
  if (match == null) {
    throw FormatException(
      'invalid timezone "$timezone"; expected UTC, Z or an offset like +02:00',
    );
  }
  final hours = int.parse(match.group(2)!);
  final minutes = int.parse(match.group(3) ?? '0');
  if (hours > 14 || minutes > 59) {
    throw FormatException('timezone offset "$timezone" is out of range');
  }
  final offset = Duration(hours: hours, minutes: minutes);
  return match.group(1) == '-' ? -offset : offset;
}

String _formatOffset(Duration offset) {
  if (offset == Duration.zero) return '+00:00';
  final sign = offset.isNegative ? '-' : '+';
  final absolute = offset.abs();
  final hours = absolute.inHours.toString().padLeft(2, '0');
  final minutes = absolute.inMinutes.remainder(60).toString().padLeft(2, '0');
  return '$sign$hours:$minutes';
}

String _withoutZoneSuffix(String iso) =>
    iso.endsWith('Z') ? iso.substring(0, iso.length - 1) : iso;
