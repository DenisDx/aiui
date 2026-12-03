import 'dart:async';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// An implementation of [Router] written in a separate library.
///
/// This file is the external-implementability proof for P3-01: `Router` is an
/// `abstract interface class`, not `final`/`sealed`, so the core and plugins
/// can provide their own implementation.
final class _ExternalRouter implements Router {
  @override
  RouterMetrics get metrics => throw UnimplementedError();

  @override
  bool get isIdle => true;

  @override
  RouterSession openSession(String sid, {int epoch = 0}) =>
      throw UnimplementedError();

  @override
  Future<void> waitForSessionDrain(String sid) => Future<void>.value();

  @override
  RouterSession? session(String sid) => null;

  @override
  List<RouterSession> get sessions => const <RouterSession>[];

  @override
  bool closeSession(String sid) => false;

  @override
  bool publishEvent(EventPacket event) => false;

  @override
  RouterIngressResult receive(Packet packet, {String? fromPort}) =>
      const RouterIngressResult(RouterIngressStatus.dropped, null);

  @override
  Future<void> flush() => Future<void>.value();
}

/// A plugin-style wrapper over another [Router].
final class _WrappingRouter implements Router {
  _WrappingRouter(this.base);

  final Router base;

  @override
  RouterMetrics get metrics => base.metrics;

  @override
  bool get isIdle => base.isIdle;

  @override
  RouterSession openSession(String sid, {int epoch = 0}) =>
      base.openSession(sid, epoch: epoch);

  @override
  Future<void> waitForSessionDrain(String sid) => base.waitForSessionDrain(sid);

  @override
  RouterSession? session(String sid) => base.session(sid);

  @override
  List<RouterSession> get sessions => base.sessions;

  @override
  bool closeSession(String sid) => base.closeSession(sid);

  @override
  bool publishEvent(EventPacket event) => base.publishEvent(event);

  @override
  RouterIngressResult receive(Packet packet, {String? fromPort}) =>
      base.receive(packet, fromPort: fromPort);

  @override
  Future<void> flush() => base.flush();
}

Graph _emptyGraph() => Graph(
  nodes: const <GraphNodeSpec>[],
  connections: const <GraphConnection>[],
  kinds: const <String, NodeKindDescriptor>{},
  subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
);

void main() {
  test('Router is externally implementable and replaceable', () {
    final registry = AiuiRegistryImpl(logChains: false);
    registry.registerStandardService<Router>(() => _ExternalRouter());
    registry.overrideService<Router>(
      (base) => _WrappingRouter(base),
      priority: 10,
    );
    registry.freeze();

    final resolved = registry.services.get<Router>();

    expect(resolved, isA<_WrappingRouter>());
    expect((resolved as _WrappingRouter).base, isA<_ExternalRouter>());
  });

  test('the Router factory still builds the standard implementation', () {
    final router = Router(
      graph: _emptyGraph(),
      nodeProvider: (id) => throw UnimplementedError(),
    );

    expect(router, isA<Router>());
    expect(router, isA<RouterImpl>());
    expect(router.isIdle, isTrue);
  });
}
