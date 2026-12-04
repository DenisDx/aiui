import 'dart:async';

// aiset_flutter still imports package:flutter/material.dart (its minimum is
// Flutter 3.47), so the app uses the same Material library to keep widget
// types compatible when the library is embedded later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app/bootstrap.dart';
import 'presentation/aiui_shell.dart';

/// Entry point of the aiui client.
///
/// Stage 1: the build-time plugin assembly runs at startup and the shell shows
/// the prepared-state chat demo (SPEC §13, §15 step 6b). Real node graph wiring
/// to the model and sound nodes arrives with steps 6c–7.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final runtime = await bootstrapAiui();
  runApp(AiuiApp(runtime: runtime));
}

/// Root application widget.
class AiuiApp extends StatefulWidget {
  /// Creates the root application.
  const AiuiApp({super.key, this.runtime});

  /// Assembled runtime; `null` in widget tests that only render the shell.
  final AiuiRuntime? runtime;

  @override
  State<AiuiApp> createState() => _AiuiAppState();
}

class _AiuiAppState extends State<AiuiApp> {
  @override
  void dispose() {
    final runtime = widget.runtime;
    if (runtime != null) unawaited(runtime.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'aiui',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF365FDB)),
      ),
      home: AiuiShell(runtime: widget.runtime),
    );
  }
}
