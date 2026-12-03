import 'package:aiui_core/aiui_core.dart';
import 'package:test/test.dart';

void main() {
  test('the core package is importable and depends on the SDK', () {
    expect(aiuiCoreVersion, isNotEmpty);
    expect(aiuiCoreSdkVersion, isNotEmpty);
  });
}
