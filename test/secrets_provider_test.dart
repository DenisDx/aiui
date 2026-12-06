import 'package:aiui/tools/dotenv.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseDotEnv reads values, quotes, export and comments', () {
    final values = parseDotEnv('''
# comment
BRAVE_API_KEY=plain-value
export DASHSCOPE_API_KEY="line\\nvalue"
EMPTY=
QUOTED='single value'
WITH_COMMENT=value # trailing
INVALID LINE
''');
    expect(values['BRAVE_API_KEY'], 'plain-value');
    expect(values['DASHSCOPE_API_KEY'], 'line\nvalue');
    expect(values['EMPTY'], '');
    expect(values['QUOTED'], 'single value');
    expect(values['WITH_COMMENT'], 'value');
    expect(values.keys, isNot(contains('INVALID LINE')));
  });

  test('later duplicate keys win', () {
    expect(parseDotEnv('A=1\nA=2'), <String, String>{'A': '2'});
  });

  test('credential refs map canonical names to configured references', () {
    final base = MapSecretsProvider(<String, String>{
      'CUSTOM_BRAVE': 'dummy-brave-value',
      'BRAVE_API_KEY': 'fallback-value',
    });
    final provider = CredentialRefSecretsProvider(base, <String, String>{
      'BRAVE_API_KEY': 'CUSTOM_BRAVE',
    });

    expect(provider.lookup('BRAVE_API_KEY'), 'dummy-brave-value');
    expect(provider.lookup('MISSING'), isNull);
  });

  test('a configured but empty reference falls back to the canonical name', () {
    final base = MapSecretsProvider(<String, String>{
      'BRAVE_API_KEY': 'fallback-value',
    });
    final provider = CredentialRefSecretsProvider(base, <String, String>{
      'BRAVE_API_KEY': 'EMPTY_REF',
    });

    expect(provider.lookup('BRAVE_API_KEY'), 'fallback-value');
  });

  test('the server API token uses its configured reference', () {
    final base = MapSecretsProvider(<String, String>{
      'CUSTOM_SERVER': 'dummy-server-token',
    });
    final provider = CredentialRefSecretsProvider(base, <String, String>{
      SecretNames.serverApiToken: 'CUSTOM_SERVER',
    });

    expect(provider.lookup(SecretNames.serverApiToken), 'dummy-server-token');
  });

  test('providers never render secret values through toString', () {
    final provider = EnvironmentSecretsProvider(<String, String>{
      'BRAVE_API_KEY': 'dummy-secret-value',
    });
    expect(provider.toString(), isNot(contains('dummy-secret-value')));
    expect(
      CredentialRefSecretsProvider(provider, <String, String>{
        'BRAVE_API_KEY': 'OTHER',
      }).toString(),
      isNot(contains('dummy-secret-value')),
    );
  });

  test('overlay overrides the base and keeps fallbacks', () {
    final base = MapSecretsProvider(<String, String>{
      'BRAVE_API_KEY': 'env-brave',
      'DASHSCOPE_API_KEY': 'env-dash',
    });
    final provider = OverlaySecretsProvider(base, <String, String>{
      'BRAVE_API_KEY': 'debug-brave',
      'DASHSCOPE_API_KEY': '',
    });

    expect(provider.lookup('BRAVE_API_KEY'), 'debug-brave');
    // An empty override is not a value; the base still answers.
    expect(provider.lookup('DASHSCOPE_API_KEY'), 'env-dash');
    expect(provider.lookup('MISSING'), isNull);
    expect(provider.toString(), isNot(contains('debug-brave')));
    expect(provider.toString(), isNot(contains('env-brave')));
  });
}
