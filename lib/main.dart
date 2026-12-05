import 'dart:async';

// aiset_flutter still imports package:flutter/material.dart (its minimum is
// Flutter 3.47), so the app uses the same Material library to keep widget
// types compatible when the library is embedded later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_sdk/aiui_sdk.dart' show ThemeBrightness;

import 'app/bootstrap.dart';
import 'presentation/aiui_shell.dart';
import 'presentation/l10n/l10n.dart';
import 'presentation/theme/aiui_theme_provider.dart';
import 'presentation/theme/aiui_tokens.dart';

/// Entry point of the aiui client.
///
/// The build-time plugin assembly runs at startup and the shell shows the
/// prepared-state chat demo (SPEC §13, §15 step 6b). Real node graph wiring to
/// the model and sound nodes arrives with steps 6c–7. Appearance and UI
/// language come from the one `AppConfig` and are applied live (SPEC §16).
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

class _AiuiAppState extends State<AiuiApp> with WidgetsBindingObserver {
  AiuiTokens _lightTokens = AiuiTokens.builtIn(ThemeBrightness.light);
  AiuiTokens _darkTokens = AiuiTokens.builtIn(ThemeBrightness.dark);
  late ThemeData _lightTheme;
  late ThemeData _darkTheme;
  int _resolveEpoch = 0;
  bool _localeNoticeDismissed = false;
  Locale? _lockedSystemLocale;
  late List<Locale> _systemLocales;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _systemLocales = WidgetsBinding.instance.platformDispatcher.locales;
    _lightTheme = _lightTokens.toThemeData(Brightness.light);
    _darkTheme = _darkTokens.toThemeData(Brightness.dark);
    final editor = widget.runtime?.appConfig.controller?.editor;
    editor?.addListener(_onConfigurationChanged);
    _resolveThemes();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime?.appConfig.controller?.editor.removeListener(
      _onConfigurationChanged,
    );
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    final next = locales ?? WidgetsBinding.instance.platformDispatcher.locales;
    if (!mounted) return;
    setState(() => _systemLocales = next);
  }

  void _onConfigurationChanged() {
    if (!mounted) return;
    _localeNoticeDismissed = false;
    setState(() {});
    unawaited(_resolveThemes());
  }

  /// Recomputes tokens for both brightnesses without interrupting the session.
  ///
  /// A failure keeps the last working token set (SPEC §16.4); the one
  /// `AppConfig` remains authoritative for the next attempt.
  Future<void> _resolveThemes() async {
    final runtime = widget.runtime;
    if (runtime == null) return;
    final epoch = ++_resolveEpoch;
    final values = runtime.appConfig.values;
    final userUi = _storedUi(runtime);
    final resolver = AiuiThemeResolver(runtime.registry);
    try {
      final light = await resolver.resolve(
        values: values,
        brightness: ThemeBrightness.light,
        userUi: userUi,
      );
      final dark = await resolver.resolve(
        values: values,
        brightness: ThemeBrightness.dark,
        userUi: userUi,
      );
      if (!mounted || epoch != _resolveEpoch) return;
      setState(() {
        _lightTokens = light;
        _darkTokens = dark;
        _lightTheme = light.toThemeData(Brightness.light);
        _darkTheme = dark.toThemeData(Brightness.dark);
      });
    } on Object {
      // Keep the last working tokens.
    }
  }

  /// The explicitly stored `ui` subtree, or `null` when no document is open.
  ///
  /// Descriptor defaults are intentionally excluded: they must not override a
  /// selected theme preset (SPEC §16.3 resolution order).
  Map<String, Object?>? _storedUi(AiuiRuntime runtime) {
    final stored = runtime.appConfig.controller?.editor.snapshot?.storedTree;
    if (stored is Map) {
      final ui = stored['ui'];
      if (ui is Map) {
        return <String, Object?>{
          for (final entry in ui.entries)
            if (entry.key is String) entry.key as String: entry.value,
        };
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final values = runtime?.appConfig.values;
    final themeMode = themeModeFrom(values?.uiThemeMode ?? 'system');
    final resolved = values == null
        ? const ResolvedLocale(
            locale: Locale('en'),
            unsupportedManual: false,
            followsSystem: true,
          )
        : resolveUiLocale(values, _systemLocales);
    final locale =
        values != null &&
            values.uiLocalizationMode == 'system' &&
            !values.uiFollowSystemChanges
        ? (_lockedSystemLocale ??= resolved.locale)
        : resolved.locale;
    if (values != null &&
        values.uiLocalizationMode == 'system' &&
        values.uiFollowSystemChanges) {
      _lockedSystemLocale = null;
    }
    final platformBrightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final brightness = resolveBrightness(themeMode, platformBrightness);
    final activeTokens = brightness == Brightness.dark
        ? _darkTokens
        : _lightTokens;
    final l10n = lookupAppLocalizations(locale);
    final reduceMotion =
        activeTokens.motion.respectSystemReducedMotion &&
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations;
    return MaterialApp(
      onGenerateTitle: (_) => l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: themeMode,
      themeAnimationDuration: reduceMotion
          ? Duration.zero
          : activeTokens.scaledDuration(kThemeAnimationDuration),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) {
        var content = child ?? const SizedBox.shrink();
        if (!activeTokens.typography.respectSystemTextScaling) {
          final media = MediaQuery.of(context);
          content = MediaQuery(
            data: media.copyWith(textScaler: TextScaler.noScaling),
            child: content,
          );
        }
        if (resolved.unsupportedManual && !_localeNoticeDismissed) {
          content = _LocaleFallbackNotice(
            message: l10n.settingsUnsupportedLocale(
              values?.uiSelectedLocale ?? locale.toLanguageTag(),
            ),
            onDismiss: () => setState(() => _localeNoticeDismissed = true),
            child: content,
          );
        }
        return content;
      },
      home: AiuiShell(runtime: widget.runtime),
    );
  }
}

/// A visible fallback notice for an unsupported manual locale (I18N-03).
class _LocaleFallbackNotice extends StatelessWidget {
  const _LocaleFallbackNotice({
    required this.message,
    required this.onDismiss,
    required this.child,
  });

  final String message;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Material(
          color: Theme.of(context).colorScheme.errorContainer,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: aiuiL10n(context).actionClose,
                    onPressed: onDismiss,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
