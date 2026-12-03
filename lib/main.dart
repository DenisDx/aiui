// aiset_flutter still imports package:flutter/material.dart (its minimum is
// Flutter 3.47), so the app uses the same Material library to keep widget
// types compatible when the library is embedded later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Entry point of the aiui client.
///
/// Stage 1 skeleton (SPEC 15): the shell exists so the build-time assembly
/// and the aiset-flutter path dependencies can be verified; feature screens
/// arrive with the later implementation steps.
void main() {
  runApp(const AiuiApp());
}

/// Root application widget.
class AiuiApp extends StatelessWidget {
  /// Creates the root application.
  const AiuiApp({super.key});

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
