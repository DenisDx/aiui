import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_tools.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:flutter_test/flutter_test.dart';

AppConfigBootstrapOptions _memory({bool includeBraveTools = true}) =>
    AppConfigBootstrapOptions.memory(includeBraveTools: includeBraveTools);

void main() {
  test('the resolver reads only AIUI_ configuration names', () {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_WORKSPACE_ID': 'ws-test',
        'DASHSCOPE_API_KEY': 'dummy-dashscope',
        'BRAVE_API_KEY': 'dummy-brave',
        'OTHER_SETTING': 'not-a-config-variable',
      }),
    );

    expect(resolver.lookup('AIUI_QWEN_WORKSPACE_ID').value, 'ws-test');
    // A secret has no AIUI_ prefix, so it never enters the resolver layers and
    // cannot be reached through `${...}` substitution.
    expect(resolver.lookup('DASHSCOPE_API_KEY').value, isEmpty);
    expect(resolver.lookup('BRAVE_API_KEY').value, isEmpty);
    expect(resolver.lookup('OTHER_SETTING').value, isEmpty);
    expect(
      resolver.presence(<String>['DASHSCOPE_API_KEY', 'BRAVE_API_KEY']),
      <String, bool>{'DASHSCOPE_API_KEY': false, 'BRAVE_API_KEY': false},
    );
  });

  test('filterConfigEnvironment drops every non-AIUI_ name', () {
    final filtered = filterConfigEnvironment(<String, String>{
      'AIUI_QWEN_REGION': 'cn-beijing',
      'DASHSCOPE_API_KEY': 'dummy',
      'BRAVE_API_KEY': 'dummy',
    });

    expect(filtered, <String, String>{'AIUI_QWEN_REGION': 'cn-beijing'});
  });

  test('inline defaults apply when a variable is unset', () {
    final resolver = buildAppConfigResolver(MapSecretsProvider());

    expect(
      resolver
          .lookup('AIUI_QWEN_REGION', inlineDefault: 'ap-southeast-1')
          .value,
      'ap-southeast-1',
    );
    expect(resolver.lookup('AIUI_QWEN_REGION').value, isEmpty);
  });

  test('Qwen values resolve from the injected environment', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_ENABLED': 'true',
        'AIUI_QWEN_WORKSPACE_ID': 'ws-env',
        'AIUI_QWEN_REGION': 'cn-beijing',
        'AIUI_QWEN_MODEL': 'qwen-audio-4.0-realtime-preview',
        'AIUI_QWEN_VOICE': 'Cherry',
      }),
    );
    final runtime = await AppConfigRuntime.open(_memory(), resolver: resolver);
    addTearDown(runtime.dispose);

    expect(
      runtime.available,
      isTrue,
      reason: '${runtime.failureCode}: ${runtime.failureMessage}',
    );
    final qwen = runtime.values.qwen;
    expect(qwen.enabled, isTrue);
    expect(qwen.workspaceId, 'ws-env');
    expect(qwen.region, 'cn-beijing');
    expect(qwen.model, 'qwen-audio-4.0-realtime-preview');
    expect(qwen.voice, 'Cherry');
  });

  test('an arbitrary model id is accepted and stays enabled', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_ENABLED': 'true',
        'AIUI_QWEN_WORKSPACE_ID': 'ws-env',
        'AIUI_QWEN_MODEL': 'qwen-audio-9.9-experimental',
      }),
    );
    final runtime = await AppConfigRuntime.open(_memory(), resolver: resolver);
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    final qwen = qwenConfigFrom(runtime.values);
    expect(qwen, isNotNull);
    expect(qwen!.model, 'qwen-audio-9.9-experimental');
    expect(qwen.modelIsVerified, isFalse);
  });

  test('AIUI_QWEN_BASE_URL reaches the Qwen connection', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_ENABLED': 'true',
        'AIUI_QWEN_WORKSPACE_ID': 'ws-env',
        'AIUI_QWEN_BASE_URL': 'wss://proxy.example.test',
      }),
    );
    final runtime = await AppConfigRuntime.open(_memory(), resolver: resolver);
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.values.qwen.baseUrl, 'wss://proxy.example.test');
    final qwen = qwenConfigFrom(runtime.values);
    expect(qwen, isNotNull);
    expect(qwen!.upstreamUri.host, 'proxy.example.test');
    expect(qwen.upstreamUri.scheme, 'wss');
    expect(qwen.upstreamUri.path, '/api-ws/v1/realtime');
    expect(
      qwen.upstreamUri.queryParameters['model'],
      'qwen3.8-omni-flash-realtime',
    );
    expect(qwen.dialect, QwenDialect.realtime);
  });

  test('an enabled Realtime Qwen with a workspace resolves the endpoint',
      () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_ENABLED': 'true',
        'AIUI_QWEN_WORKSPACE_ID': 'ws-env',
      }),
    );
    final runtime = await AppConfigRuntime.open(_memory(), resolver: resolver);
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.values.qwen.model, qwenDefaultModel);
    final qwen = qwenConfigFrom(runtime.values);
    expect(qwen, isNotNull);
    expect(qwen!.dialect, QwenDialect.realtime);
    expect(qwen.upstreamUri.host, 'ws-env.ap-southeast-1.maas.aliyuncs.com');
    expect(qwen.upstreamUri.path, '/api-ws/v1/realtime');
  });

  test(
    'an enabled Realtime Qwen without a workspace id fails validation',
    () async {
      final resolver = buildAppConfigResolver(
        MapSecretsProvider(<String, String>{'AIUI_QWEN_ENABLED': 'true'}),
      );
      final runtime = await AppConfigRuntime.open(
        _memory(),
        resolver: resolver,
      );
      addTearDown(runtime.dispose);

      expect(runtime.available, isFalse);
      expect(runtime.failureCode, 'invalid_setting_config');
      expect(
        runtime.issues.map((issue) => issue.path),
        contains('/providers/qwen/workspace_id'),
      );
    },
  );

  test(
    'an enabled Live Qwen without a workspace id fails validation',
    () async {
      final resolver = buildAppConfigResolver(
        MapSecretsProvider(<String, String>{
          'AIUI_QWEN_ENABLED': 'true',
          'AIUI_QWEN_MODEL': qwenLiveModel,
        }),
      );
      final runtime = await AppConfigRuntime.open(
        _memory(),
        resolver: resolver,
      );
      addTearDown(runtime.dispose);

      expect(runtime.available, isFalse);
      expect(runtime.failureCode, 'invalid_setting_config');
      expect(
        runtime.issues.map((issue) => issue.path),
        contains('/providers/qwen/workspace_id'),
      );
    },
  );

  test(
    'memory mode ignores the ambient environment without a resolver',
    () async {
      final runtime = await AppConfigRuntime.open(_memory());
      addTearDown(runtime.dispose);

      expect(
        runtime.available,
        isTrue,
        reason: '${runtime.failureCode}: ${runtime.failureMessage}',
      );
      expect(runtime.values.qwen.enabled, isFalse);
      expect(runtime.values.qwen.workspaceId, isEmpty);
    },
  );

  test('unset variables keep the built-in Qwen defaults', () async {
    final runtime = await AppConfigRuntime.open(
      _memory(),
      resolver: buildAppConfigResolver(MapSecretsProvider()),
    );
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    final qwen = runtime.values.qwen;
    expect(qwen.enabled, isFalse);
    expect(qwen.workspaceId, isEmpty);
    expect(qwen.region, 'ap-southeast-1');
    expect(qwen.model, qwenDefaultModel);
    expect(qwen.baseUrl, isNull);
    expect(qwen.voice, isNull);
  });

  test('empty values fall back to the inline defaults', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_REGION': '',
        'AIUI_QWEN_MODEL': '',
      }),
    );
    final runtime = await AppConfigRuntime.open(_memory(), resolver: resolver);
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.values.qwen.region, 'ap-southeast-1');
    expect(runtime.values.qwen.model, qwenDefaultModel);
  });

  test('Brave country and language resolve on native', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_BRAVE_COUNTRY': 'DE',
        'AIUI_BRAVE_LANGUAGE': 'de',
      }),
    );
    final runtime = await AppConfigRuntime.open(
      _memory(includeBraveTools: true),
      resolver: resolver,
    );
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.values.braveCountry, 'DE');
    expect(runtime.values.braveLanguage, 'de');
  });

  test('Brave variables are ignored when the descriptor omits Brave', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_BRAVE_COUNTRY': 'DE',
        'AIUI_BRAVE_LANGUAGE': 'de',
      }),
    );
    final runtime = await AppConfigRuntime.open(
      _memory(includeBraveTools: false),
      resolver: resolver,
    );
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.values.bravePresent, isFalse);
    final export = await runtime.controller!.export();
    expect(export.sourceText, isNot(contains('web_search')));
  });

  test('a stored value wins over the environment', () async {
    final resolver = buildAppConfigResolver(
      MapSecretsProvider(<String, String>{
        'AIUI_QWEN_REGION': 'cn-beijing',
        'AIUI_QWEN_WORKSPACE_ID': 'ws-env',
      }),
    );
    final runtime = await AppConfigRuntime.open(
      AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(
          initialText: '''
{ schema_version: 1,
  providers: { qwen: { region: 'ap-southeast-1', workspace_id: 'ws-doc' } } }
''',
        ),
      ),
      resolver: resolver,
    );
    addTearDown(runtime.dispose);

    expect(runtime.available, isTrue, reason: runtime.failureMessage);
    expect(runtime.values.qwen.region, 'ap-southeast-1');
    expect(runtime.values.qwen.workspaceId, 'ws-doc');
  });
}
