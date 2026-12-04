import 'package:aiui/storage/app_data_directory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Linux honours XDG_DATA_HOME', () {
    expect(
      resolveAppDataDirectory(
        operatingSystem: 'linux',
        environment: const <String, String>{'XDG_DATA_HOME': '/data'},
        homeDirectory: '/home/user',
      ),
      '/data/aiui',
    );
  });

  test('Linux falls back to ~/.local/share', () {
    expect(
      resolveAppDataDirectory(
        operatingSystem: 'linux',
        environment: const <String, String>{'HOME': '/home/user'},
      ),
      '/home/user/.local/share/aiui',
    );
  });

  test('macOS uses Application Support', () {
    expect(
      resolveAppDataDirectory(
        operatingSystem: 'macos',
        environment: const <String, String>{'HOME': '/Users/user'},
      ),
      '/Users/user/Library/Application Support/aiui',
    );
  });

  test('Windows uses APPDATA and a backslash separator', () {
    expect(
      resolveAppDataSubdirectory(
        'tasks',
        operatingSystem: 'windows',
        environment: const <String, String>{
          'APPDATA': r'C:\Users\user\AppData',
        },
      ),
      r'C:\Users\user\AppData\aiui\tasks',
    );
  });

  test('Android derives the package-private files directory, never temp', () {
    final path = resolveAppDataDirectory(
      operatingSystem: 'android',
      environment: const <String, String>{},
      cacheDirectory: '/data/user/0/hk.emertech.aiui/cache',
    );
    expect(path, '/data/user/0/hk.emertech.aiui/files/aiui');
    expect(path, isNot(contains('/cache')));
  });

  test('the last resort is process-relative, never system temp', () {
    final path = resolveAppDataDirectory(
      operatingSystem: 'linux',
      environment: const <String, String>{},
      currentDirectory: '/work/app',
    );
    expect(path, '/work/app/.aiui');
    expect(path, isNot(contains('tmp')));
  });

  test('task and memory subdirectories stay separate', () {
    final tasks = resolveAppDataSubdirectory(
      'tasks',
      operatingSystem: 'linux',
      environment: const <String, String>{'HOME': '/home/user'},
    );
    final memory = resolveAppDataSubdirectory(
      'memory',
      operatingSystem: 'linux',
      environment: const <String, String>{'HOME': '/home/user'},
    );
    expect(tasks, '/home/user/.local/share/aiui/tasks');
    expect(memory, '/home/user/.local/share/aiui/memory');
  });
}
