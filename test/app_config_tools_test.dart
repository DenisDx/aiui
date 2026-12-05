import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/settings/app_config_tools.dart';
import 'package:aiui/tools/mcp/mcp_config.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MCP server settings map to unapproved runtime servers', () {
    final values = AppConfigValues.fromRoot(<String, Object?>{
      'schema_version': 1,
      'tools': <String, Object?>{
        'mcp': <String, Object?>{
          'servers': <Object?>[
            <String, Object?>{
              'id': 'search',
              'host': 'mcp.example',
              'port': 8443,
              'path': '/mcp',
              'tls': true,
              'timeout_ms': 5000,
              'token_credential_ref': 'MCP_SEARCH_TOKEN',
              'allowed_tools': <Object?>['find'],
            },
          ],
        },
        'budgets': <String, Object?>{
          'per_tool': <String, Object?>{
            'mcp.search': <String, Object?>{'max_result_bytes': 4096},
          },
        },
      },
    });

    final servers = mcpServersFrom(values);
    expect(servers, hasLength(1));
    final server = servers.single;
    expect(server.id, 'search');
    expect(server.endpointUri.toString(), 'https://mcp.example:8443/mcp');
    expect(server.tokenSecretName, 'MCP_SEARCH_TOKEN');
    expect(server.allowedTools, <String>['find']);
    expect(server.timeout, const Duration(seconds: 5));
    expect(server.maxResponseBytes, 4096);
    expect(server.approval, McpApprovalState.unapproved);
    expect(server.connectable, isFalse);
  });

  test('an enabled server requires a host; a disabled one does not', () {
    final enabled = AppConfigSchema.validateMap(<String, Object?>{
      'tools': <String, Object?>{
        'mcp': <String, Object?>{
          'servers': <Object?>[
            <String, Object?>{'id': 'a', 'host': '', 'enabled': true},
          ],
        },
      },
    }, includeBraveTools: true);
    expect(enabled.map((issue) => issue.code), contains('invalid_setting'));

    final disabled = AppConfigSchema.validateMap(<String, Object?>{
      'tools': <String, Object?>{
        'mcp': <String, Object?>{
          'servers': <Object?>[
            <String, Object?>{'id': 'a', 'host': '', 'enabled': false},
          ],
        },
      },
    }, includeBraveTools: true);
    expect(disabled, isEmpty);
  });

  test('tool enable flags and budgets are read per tool', () {
    final values = AppConfigValues.fromRoot(<String, Object?>{
      'tools': <String, Object?>{
        'web_search': <String, Object?>{'enabled': false},
        'memory_write': <String, Object?>{'confirmation': false},
        'budgets': <String, Object?>{
          'defaults': <String, Object?>{'max_calls_per_minute': 10},
          'per_tool': <String, Object?>{
            'web_fetch': <String, Object?>{'max_calls_per_minute': 2},
          },
        },
      },
    });

    expect(values.builtinEnabled['web_search'], isFalse);
    expect(values.builtinEnabled['memory_read'], isTrue);
    expect(values.memoryWriteConfirmation, isFalse);
    expect(values.budgetFor('other').maxCallsPerMinute, 10);
    expect(values.budgetFor('web_fetch').maxCallsPerMinute, 2);
  });

  test('effective per-tool budgets map to the core ToolBudget', () {
    final values = AppConfigValues.fromRoot(<String, Object?>{
      'tools': <String, Object?>{
        'budgets': <String, Object?>{
          'defaults': <String, Object?>{'max_calls_per_minute': 10},
          'per_tool': <String, Object?>{
            'web_fetch': <String, Object?>{
              'max_calls_per_minute': 2,
              'max_calls_per_session': 5,
              'max_duration_ms': 60000,
              'max_volume_bytes': 4096,
              'max_concurrent_calls': 2,
              'timeout_ms': 5000,
              'max_result_bytes': 2048,
            },
          },
        },
      },
    });
    final resolver = AppConfigToolBudgetResolver(() => values);

    final override = resolver.budgetFor('web_fetch');
    expect(override.maxCallsPerMinute, 2);
    expect(override.maxCallsPerSession, 5);
    expect(override.maxDurationMs, 60000);
    expect(override.maxVolumeBytes, 4096);
    expect(override.maxConcurrentCalls, 2);
    expect(override.callTimeout, const Duration(seconds: 5));
    expect(override.maxResultBytes, 2048);

    final fallback = resolver.budgetFor('other');
    expect(fallback.maxCallsPerMinute, 10);
    expect(fallback.maxCallsPerSession, 0);
    expect(fallback.maxConcurrentCalls, 1);
    expect(fallback.callTimeout, const Duration(seconds: 30));
    expect(fallback.maxResultBytes, 1048576);
  });

  test('a per-tool budget inherits unspecified defaults fields', () {
    final values = AppConfigValues.fromRoot(<String, Object?>{
      'tools': <String, Object?>{
        'budgets': <String, Object?>{
          'defaults': <String, Object?>{
            'max_calls_per_minute': 10,
            'max_duration_ms': 5000,
            'timeout_ms': 1000,
          },
          'per_tool': <String, Object?>{
            'web_fetch': <String, Object?>{'max_duration_ms': 9000},
          },
        },
      },
    });
    final budget = AppConfigToolBudgetResolver(() => values)
        .budgetFor('web_fetch');

    expect(budget.maxCallsPerMinute, 10);
    expect(budget.maxDurationMs, 9000);
    expect(budget.callTimeout, const Duration(seconds: 1));
    expect(budget.maxConcurrentCalls, 1);
  });

  test('policies.confirm_side_effects gates the memory write confirmation', () {
    final off = AppConfigValues.fromRoot(<String, Object?>{
      'policies': <String, Object?>{'confirm_side_effects': false},
    });
    expect(builtinToolsConfigFrom(off).memoryWriteConfirmation, isFalse);

    final on = AppConfigValues.fromRoot(<String, Object?>{});
    expect(builtinToolsConfigFrom(on).memoryWriteConfirmation, isTrue);
  });

  test(
    'Brave settings are absent on Web and a Web document cannot add them',
    () {
      final values = AppConfigValues.fromRoot(
        AppConfigSchema.defaults(includeBraveTools: false),
        includeBraveTools: false,
      );
      expect(values.builtinEnabled.keys, isNot(contains('web_search')));
      expect(values.builtinEnabled.keys, isNot(contains('web_fetch')));
      expect(values.mcpServers, isEmpty);

      final issues = AppConfigSchema.validateMap(
        AppConfigSchema.defaults(includeBraveTools: true),
        includeBraveTools: false,
      );
      expect(issues.map((issue) => issue.code), contains('platform_policy'));
    },
  );

  test('the budget defaults are valid and bounded', () {
    final descriptor = compileDescriptor(
      AppConfigSchema.descriptorSource(includeBraveTools: true),
    );
    final defaults = AppConfigSchema.defaults(includeBraveTools: true);
    final tools = defaults['tools']! as Map<String, Object?>;
    final budgets = tools['budgets']! as Map<String, Object?>;
    final perTool = budgets['per_tool']! as Map<String, Object?>;
    perTool['web_search'] = <String, Object?>{
      'max_calls_per_minute': 30,
      'max_calls_per_session': 300,
      'max_duration_ms': 60000,
      'max_volume_bytes': 1048576,
      'max_concurrent_calls': 2,
      'timeout_ms': 10000,
      'max_result_bytes': 65536,
    };
    final outcome = validateDocument(defaults, descriptor.root);
    expect(outcome.valid, isTrue, reason: outcome.issues.toString());
  });
}
