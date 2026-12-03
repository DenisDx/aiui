/// Bridge from plugin registry failures to non-fatal `session.error` events
/// (SPEC 11.5, PLG-07; step3 review F-01).
///
/// [AiuiRegistryImpl] reports hook exceptions/timeouts through an injected
/// [RegistryErrorReporter]. This adapter publishes a non-fatal `session.error`
/// through the router when the failure carries a session id; failures without
/// a session (global hooks such as `ui.theme`) are only logged. The event
/// payload carries identifiers and the failure kind, never the hook input or
/// the exception message, which may contain sensitive data (SPEC 13).
library;

import 'dart:developer' as developer;

import 'package:aiui_sdk/aiui_sdk.dart';

import 'diagnostics.dart';
import 'router.dart';

/// Clock used for the published event timestamp.
typedef RegistryErrorClock = int Function();

int _systemClock() => DateTime.now().millisecondsSinceEpoch;

/// Publishes [RegistryError] failures as non-fatal `session.error` events.
final class RegistryErrorSessionReporter {
  /// Creates a reporter.
  ///
  /// [router] is a late-bound accessor because the router may be injected
  /// after the registry is constructed. A failure without a reachable router
  /// or session is logged and dropped safely; it never stops the session.
  RegistryErrorSessionReporter({
    required this._router,
    this._diagnostics,
    RegistryErrorClock? clock,
    void Function(String message)? log,
  }) : _clock = clock ?? _systemClock,
       _log = log ?? _defaultLog;

  final Router? Function() _router;
  final RouterDiagnosticSink? _diagnostics;
  final RegistryErrorClock _clock;
  final void Function(String message) _log;

  /// Handles one registry failure.
  void call(RegistryError error) {
    final summary = _summary(error);
    final sid = error.sid;
    if (sid == null) {
      _log(summary);
      return;
    }
    final router = _router();
    if (router == null) {
      _log('$summary (no router to publish session.error)');
      return;
    }
    final session = router.session(sid);
    if (session == null) {
      _log('$summary (session "$sid" is not open)');
      return;
    }

    final published = router.publishEvent(
      EventPacket(
        sid: sid,
        ttl: 16,
        epoch: session.epoch,
        seq: 0,
        ts: _clock(),
        src: routerSourceId,
        producerId: error.pluginId,
        kind: EventKinds.sessionError,
        payload: <String, Object?>{
          'code': RouterDiagnosticCodes.registryHookFailure,
          'fatal': false,
          'plugin_id': error.pluginId,
          'point': error.point,
          'origin': error.origin.name,
          'failure': error.kind.name,
          if (error.epoch != null) 'hook_epoch': error.epoch,
          if (error.seq != null) 'hook_seq': error.seq,
        },
      ),
    );
    if (!published) {
      _log('$summary (session.error was not published)');
      return;
    }
    _diagnostics?.onDiagnostic(
      RouterDiagnostic(
        level: RouterDiagnosticLevel.warning,
        code: RouterDiagnosticCodes.registryHookFailure,
        message: summary,
        sid: sid,
        epoch: session.epoch,
        seq: error.seq,
      ),
    );
  }

  /// Stable failure summary without hook inputs or exception text (SPEC 13).
  static String _summary(RegistryError error) =>
      '${error.kind.name} in ${error.origin.name} plugin "${error.pluginId}" '
      'at "${error.point}"';

  static void _defaultLog(String message) {
    developer.log(message, name: 'aiui.plugin');
  }
}
