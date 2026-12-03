import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the aiui packages resolve by path and are importable', () {
    expect(aiuiSdkVersion, isNotEmpty);
    expect(aiuiCoreSdkVersion, aiuiSdkVersion);
  });
}
