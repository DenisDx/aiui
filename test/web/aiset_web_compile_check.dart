// Compile-only check, not an application entry point.
//
// `flutter build web --target test/web/aiset_web_compile_check.dart` proves
// that aiset_flutter and the browser storage adapter compile into the Web
// target before the app imports them in a real feature (SPEC 10, 15 step 8).
// Nothing here is executed by the aiui application or by `flutter test`.

// ignore: deprecated_member_use
import 'package:aiset_flutter/aiset_flutter.dart' show AisetEditorController;
import 'package:aiset_storage_web/aiset_storage_web.dart'
    show AisetWebIndexedDbStorage;

void main() {
  // Reference both types so the compiler retains their libraries.
  final types = <Type>[AisetEditorController, AisetWebIndexedDbStorage];
  if (types.length != 2) {
    throw StateError('unreachable');
  }
}
