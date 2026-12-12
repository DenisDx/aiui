// Standalone account registration helper for live interop testing.
//
// Generates a fresh 12-word recovery mnemonic and registers it with the aiui
// services server under the given email. The recovery key is written to
// `local_test_account.json` (a `local_` file, gitignored) and is NEVER printed;
// stdout carries only the public identifier and the server outcome.
//
// Usage: dart run tool/create_account.dart [email]

import 'dart:convert';
import 'dart:io';

import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/mnemonic.dart';
import 'package:aiui/tools/http_client_io.dart';

Future<void> main(List<String> args) async {
  final email = args.isNotEmpty ? args.first : 'test@mail.fake';
  final origin = Uri.parse('http://192.168.1.111:28083');

  final words = generateMnemonic();
  final mnemonic = mnemonicToString(words);
  final keys = AuthKeySet.fromMnemonic(mnemonic);
  final client = AuthClient(origin: origin, httpClient: const IoHttpClient());

  final attempt = await client.register(keys, email);
  final identifier = attempt.identifier;

  stdout.writeln('email: $email');
  stdout.writeln('identifier: $identifier');
  stdout.writeln('algorithm: ${attempt.algorithm}');
  stdout.writeln('outcome: ${attempt.outcome.code.wire}');

  final record = <String, String>{
    'email': email,
    'identifier': identifier,
    'mnemonic': mnemonic,
  };
  await File('local_test_account.json')
      .writeAsString('${jsonEncode(record)}\n');
  stdout.writeln('saved: local_test_account.json');
}
