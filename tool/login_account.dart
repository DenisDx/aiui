// Standalone login helper for live interop testing.
//
// Reads the recovery mnemonic from `local_test_account.json` (written by
// `create_account.dart`), performs a token login against the aiui services
// server, fetches the account balance, and stores the API token back into the
// local record. The token is NEVER printed; stdout carries only the identifier,
// the login outcome and the account envelope.

import 'dart:convert';
import 'dart:io';

import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/tools/http_client_io.dart';

Future<void> main() async {
  final record =
      jsonDecode(await File('local_test_account.json').readAsString())
          as Map<String, dynamic>;
  final mnemonic = record['mnemonic'] as String;
  final email = record['email'] as String;

  final keys = AuthKeySet.fromMnemonic(mnemonic);
  final client = AuthClient(
    origin: Uri.parse('http://192.168.1.111:28083'),
    httpClient: const IoHttpClient(),
  );

  final attempt = await client.login(keys);
  final outcome = attempt.outcome;
  stdout.writeln('identifier: ${attempt.identifier}');
  stdout.writeln('login outcome: ${outcome.code.wire}');
  if (outcome is! AuthTokenOutcome) {
    exitCode = 1;
    return;
  }
  final token = outcome.token;

  final http = HttpClient();
  final req = await http.getUrl(
    Uri.parse('http://192.168.1.111:28083/api/v1/account'),
  );
  req.headers.set('Authorization', 'Bearer $token');
  final resp = await req.close();
  final body = await resp.transform(utf8.decoder).join();

  record['email'] = email;
  record['token'] = token;
  await File('local_test_account.json').writeAsString('${jsonEncode(record)}\n');

  stdout.writeln('account: $body');
  stdout.writeln('saved token to local_test_account.json');
  http.close();
}
