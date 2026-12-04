/// Native secrets source: the process environment plus an optional `.env`.
///
/// The file path is `AIUI_ENV_FILE`, else `.env` in the current directory.
/// Process-environment values win over file values. Values are never logged or
/// included in tool results; only the names are public.
library;

import 'dart:io';

import 'dotenv.dart';
import 'secrets.dart';

/// Builds the native provider from the environment and the `.env` file.
SecretsProvider createPlatformSecretsProvider() {
  final values = <String, String>{};
  final override = Platform.environment['AIUI_ENV_FILE'];
  final file = (override != null && override.trim().isNotEmpty)
      ? File(override)
      : File('${Directory.current.path}${Platform.pathSeparator}.env');
  try {
    if (file.existsSync()) {
      values.addAll(parseDotEnv(file.readAsStringSync()));
    }
  } on Object {
    // An unreadable .env is treated as absent; the environment still works.
  }
  values.addAll(Platform.environment);
  return EnvironmentSecretsProvider(values);
}
