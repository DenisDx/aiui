// The main-workspace MCP status panel: rows, icons, names, details and states.

import 'dart:async';
import 'dart:convert';

import 'package:aiui/nodes/node_qwen_live_sound_llm.dart'
    show QwenConnectionState;
import 'package:aiui/presentation/mcp_status_panel.dart';
import 'package:aiui/presentation/theme/aiui_tokens.dart';
import 'package:aiui/server/mcp_status_controller.dart';
import 'package:aiui/settings/app_config_schema.dart' show McpServerSettings;
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/mcp/mcp.dart';
import 'package:aiui/tools/secrets.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';

const Map<String, Object?> _sampleStatus = <String, Object?>{
  'ok': true,
  'servers': <Object?>[
    <String, Object?>{
      'name': 'internal',
      'label': 'internal tools',
      'address': null,
      'status': 'connected',
      'error': null,
    },
    <String, Object?>{
      'name': 'search',
      'label': null,
      'address': 'https://search.example.com/mcp',
      'status': 'failed',
      'error': <String, Object?>{
        'code': 'MCP_TIMEOUT',
        'message': 'Timed out',
        'status': 503,
      },
    },
    <String, Object?>{
      'name': 'xiaozhi',
      'label': 'xiaozhi tools',
      'address': null,
      'status': 'unknown',
      'error': null,
    },
    <String, Object?>{
      'name': 'off',
      'label': null,
      'address': 'https://off.example.com/mcp',
      'status': 'disabled',
      'error': null,
    },
    <String, Object?>{
      'name': 'pending',
      'label': null,
      'address': 'https://pending.example.com/mcp',
      'status': 'unconfigured',
      'error': null,
    },
  ],
};

McpStatusController _controller(
  FakeHttpClient http, {
  bool withOrigin = true,
}) => McpStatusController(
  resolveOrigin: () => withOrigin ? Uri.parse('https://server.test') : null,
  resolveApiToken: () => _token,
  httpClient: http,
);

/// A minimal MCP JSON-RPC handler for provider discovery tests.
HttpTransportResponse _mcpHandler(HttpTransportRequest request) {
  final body = request.body == null
      ? const <String, Object?>{}
      : jsonDecode(request.body!) as Map<String, Object?>;
  switch (body['method']) {
    case 'notifications/initialized':
      return const HttpTransportResponse(
        statusCode: 202,
        headers: <String, String>{},
        body: '',
      );
    case 'initialize':
      return jsonResponse(<String, Object?>{
        'jsonrpc': '2.0',
        'id': body['id'],
        'result': <String, Object?>{
          'protocolVersion': '2025-06-18',
          'capabilities': <String, Object?>{'tools': <String, Object?>{}},
          'serverInfo': <String, Object?>{'name': 'fake', 'version': '1'},
        },
      });
    case 'tools/list':
      return jsonResponse(<String, Object?>{
        'jsonrpc': '2.0',
        'id': body['id'],
        'result': <String, Object?>{'tools': <Object?>[]},
      });
    default:
      return errorResponse('NOT_FOUND', 'no route', status: 404);
  }
}

McpServerSettings _localServer(
  String id, {
  bool enabled = true,
  bool approved = true,
}) => McpServerSettings(
  id: id,
  enabled: enabled,
  approved: approved,
  host: '$id.example.com',
  port: 8443,
  path: '/mcp',
  tls: true,
  timeoutMs: 60000,
  allowedTools: const <String>[],
  tokenCredentialRef: null,
);

Future<void> _pump(
  WidgetTester tester,
  McpStatusController? controller, {
  List<McpServerSettings> localServers = const <McpServerSettings>[],
  McpToolProvider? mcpProvider,
  Stream<QwenConnectionState> connectionChanges =
      const Stream<QwenConnectionState>.empty(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: McpStatusPanel(
              controller: controller,
              localServers: localServers,
              mcpProvider: mcpProvider,
              connectionChanges: connectionChanges,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('rows show green/red icons, stripped names and details', (
    tester,
  ) async {
    final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
    final controller = _controller(http);
    addTearDown(controller.dispose);

    await _pump(tester, controller);

    expect(
      find.byKey(const Key('mcp-status-row-server:internal')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('mcp-status-row-server:search')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('mcp-status-row-server:xiaozhi')),
      findsOneWidget,
    );
    // Disabled/unconfigured sources are hidden.
    expect(find.byKey(const Key('mcp-status-row-server:off')), findsNothing);
    expect(
      find.byKey(const Key('mcp-status-row-server:pending')),
      findsNothing,
    );

    expect(find.text('internal tools'), findsOneWidget);
    expect(find.text('xiaozhi tools'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('mcp-status-row-server:search')),
        matching: find.text('server'),
      ),
      findsOneWidget,
    );
    final searchName = tester.widget<Text>(find.text('search.example.com/mcp'));
    expect(searchName.maxLines, 1);
    expect(searchName.overflow, TextOverflow.ellipsis);

    final panelContext = tester.element(find.byType(McpStatusPanel));
    final tokens = AiuiTokens.of(panelContext);
    final check = tester.widget<Icon>(find.byIcon(Icons.check_circle).first);
    expect(check.color, tokens.palette.success);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsNWidgets(2));
    final cancel = tester.widget<Icon>(find.byIcon(Icons.cancel).first);
    expect(cancel.color, Theme.of(panelContext).colorScheme.error);

    await tester.tap(find.byKey(const Key('mcp-status-details-server:search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mcp-status-details-dialog')), findsOneWidget);
    expect(find.text('MCP server error'), findsOneWidget);
    expect(find.text('MCP_TIMEOUT'), findsOneWidget);
    expect(find.text('Timed out'), findsOneWidget);
    expect(find.text('HTTP 503'), findsOneWidget);
  });

  testWidgets('unknown sources have no details action', (tester) async {
    final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
    final controller = _controller(http);
    addTearDown(controller.dispose);

    await _pump(tester, controller);

    expect(
      find.byKey(const Key('mcp-status-details-server:xiaozhi')),
      findsNothing,
    );
  });

  testWidgets('local servers render with a local badge and details', (
    tester,
  ) async {
    final secrets = MapSecretsProvider(const <String, String>{});
    final goodHttp = FakeHttpClient(_mcpHandler);
    final badHttp = FakeHttpClient(
      (_) => throw const HttpTransportException('offline'),
    );
    final provider = McpToolProvider(
      httpClient: goodHttp,
      secrets: secrets,
      clientFactory: (config) => McpClient(
        config: config,
        httpClient: config.id == 'bad' ? badHttp : goodHttp,
        secrets: secrets,
      ),
    );
    addTearDown(provider.dispose);
    await provider.discover(<McpServerConfig>[
      McpServerConfig(
        id: 'good',
        host: 'good.example.com',
        port: 8443,
        path: '/mcp',
        tls: true,
        approval: McpApprovalState.approved,
      ),
      McpServerConfig(
        id: 'bad',
        host: 'bad.example.com',
        port: 8443,
        path: '/mcp',
        tls: true,
        approval: McpApprovalState.approved,
      ),
    ]);
    expect(provider.connectedServers, <String>{'good'});
    final reason = provider.unavailableServers['bad'];
    expect(reason, isNotNull);

    final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
    final controller = _controller(http);
    addTearDown(controller.dispose);

    await _pump(
      tester,
      controller,
      localServers: <McpServerSettings>[
        _localServer('good'),
        _localServer('bad'),
        _localServer('off', enabled: false),
        _localServer('unapproved', approved: false),
      ],
      mcpProvider: provider,
    );

    final goodRow = find.byKey(const Key('mcp-status-row-local:good'));
    final badRow = find.byKey(const Key('mcp-status-row-local:bad'));
    expect(goodRow, findsOneWidget);
    expect(badRow, findsOneWidget);
    expect(find.byKey(const Key('mcp-status-row-local:off')), findsNothing);
    expect(
      find.byKey(const Key('mcp-status-row-local:unapproved')),
      findsNothing,
    );

    expect(find.text('good.example.com:8443'), findsOneWidget);
    expect(find.text('bad.example.com:8443'), findsOneWidget);
    expect(
      find.descendant(of: goodRow, matching: find.text('local')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: goodRow, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: badRow, matching: find.byIcon(Icons.cancel)),
      findsOneWidget,
    );
    // Local rows come before the server sources.
    expect(
      tester.getTopLeft(goodRow).dy,
      lessThan(
        tester
            .getTopLeft(find.byKey(const Key('mcp-status-row-server:internal')))
            .dy,
      ),
    );

    await tester.tap(find.byKey(const Key('mcp-status-details-local:bad')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mcp-status-details-dialog')), findsOneWidget);
    expect(find.text('mcp_server_unavailable'), findsOneWidget);
    expect(find.text(reason!), findsOneWidget);
  });

  testWidgets('not configured shows the connection hint', (tester) async {
    final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
    final controller = _controller(http, withOrigin: false);
    addTearDown(controller.dispose);

    await _pump(tester, controller);

    expect(find.text('Connect to a server to see MCP status.'), findsOneWidget);
    expect(http.requests, isEmpty);
  });

  testWidgets('a null controller shows the connection hint', (tester) async {
    await _pump(tester, null);

    expect(find.text('Connect to a server to see MCP status.'), findsOneWidget);
  });

  testWidgets('only hidden sources shows the empty hint', (tester) async {
    final http = FakeHttpClient(
      (_) => jsonResponse(<String, Object?>{
        'ok': true,
        'servers': <Object?>[
          <String, Object?>{
            'name': 'off',
            'label': null,
            'address': 'https://off.example.com/mcp',
            'status': 'disabled',
            'error': null,
          },
          <String, Object?>{
            'name': 'pending',
            'label': null,
            'address': 'https://pending.example.com/mcp',
            'status': 'unconfigured',
            'error': null,
          },
        ],
      }),
    );
    final controller = _controller(http);
    addTearDown(controller.dispose);

    await _pump(tester, controller);

    expect(find.text('No MCP servers.'), findsOneWidget);
  });

  testWidgets('a load failure offers retry', (tester) async {
    final http = FakeHttpClient(
      (_) => errorResponse('STORAGE_ERROR', 'unavailable', status: 503),
    );
    final controller = _controller(http);
    addTearDown(controller.dispose);

    await _pump(tester, controller);

    expect(find.text('Could not load MCP status.'), findsOneWidget);
    expect(find.byKey(const Key('mcp-status-retry')), findsOneWidget);
    expect(http.requests, hasLength(1));

    await tester.tap(find.byKey(const Key('mcp-status-retry')));
    await tester.pumpAndSettle();
    expect(http.requests, hasLength(2));
  });

  testWidgets('connected refreshes now and once after a delay', (tester) async {
    final http = FakeHttpClient((_) => jsonResponse(_sampleStatus));
    final controller = _controller(http);
    addTearDown(controller.dispose);
    final changes = StreamController<QwenConnectionState>.broadcast();
    addTearDown(changes.close);

    await _pump(tester, controller, connectionChanges: changes.stream);
    expect(http.requests, hasLength(1));

    changes.add(QwenConnectionState.connected);
    await tester.pumpAndSettle();
    expect(http.requests, hasLength(2));

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(http.requests, hasLength(3));

    await tester.pumpWidget(const SizedBox());
  });
}
