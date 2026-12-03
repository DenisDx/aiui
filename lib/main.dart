import 'dart:async';

// aiset_flutter still imports package:flutter/material.dart (its minimum is
// Flutter 3.47), so the app uses the same Material library to keep widget
// types compatible when the library is embedded later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app/bootstrap.dart';

/// Entry point of the aiui client.
///
/// Stage 1 skeleton (SPEC 15): the build-time plugin assembly runs at startup
/// and the shell exists so the assembly and the aiset-flutter path
/// dependencies can be verified; feature screens arrive with later steps.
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
      home: const AiuiPlaceholderPage(),
    );
  }
}

/// Placeholder home screen until the presentation layer is implemented.
class AiuiPlaceholderPage extends StatelessWidget {
  /// Creates the placeholder screen.
  const AiuiPlaceholderPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('aiui')),
      body: const Center(child: Text('aiui')),
    );
  }
}
