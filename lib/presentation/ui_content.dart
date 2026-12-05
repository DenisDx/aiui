/// ONE checked adapter between the SDK's opaque UI content and Flutter widgets
/// (H3-03, SPEC §11.6/§11.8).
///
/// The plugin SDK stays Flutter-free and returns `Object?` from screens and
/// slots. This adapter is the single place that validates the content type and
/// contains builder failures, so call sites do not repeat ad-hoc casts.
library;

import 'dart:developer' as developer;

// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
import 'theme/aiui_tokens.dart';

/// Builds [builder] and returns a Flutter widget.
///
/// - A [Widget] result is returned as is.
/// - A `null` result returns [fallback] when supplied.
/// - A non-widget result and a thrown builder error become a localized
///   [UiContentError] panel instead of crashing the shell.
///
/// [debugLabel] names the route/slot in the diagnostic panel and the developer
/// log; it is technical metadata, not localizable text.
Widget buildUiContent(
  BuildContext context,
  Object? Function() builder, {
  Widget? fallback,
  String? debugLabel,
  String logName = 'aiui.presentation',
}) {
  Object? content;
  try {
    content = builder();
  } catch (error, stackTrace) {
    developer.log(
      'UI builder for "$debugLabel" failed: $error',
      name: logName,
      error: error,
      stackTrace: stackTrace,
    );
    return UiContentError(
      message: aiuiL10n(context).uiContentBuilderFailed,
      detail: debugLabel,
    );
  }
  if (content is Widget) return content;
  if (content == null) {
    return fallback ??
        UiContentError(
          message: aiuiL10n(context).uiContentUnavailable,
          detail: debugLabel,
        );
  }
  developer.log(
    'UI builder for "$debugLabel" returned ${content.runtimeType}, not a '
    'Widget',
    name: logName,
  );
  return UiContentError(
    message: aiuiL10n(context).uiContentNotWidget,
    detail: debugLabel,
  );
}

/// The localized placeholder shown when a plugin screen/slot cannot be used.
class UiContentError extends StatelessWidget {
  /// Creates the error panel.
  const UiContentError({super.key, required this.message, this.detail});

  /// Localized explanation.
  final String message;

  /// Optional technical label (route or slot name).
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(tokens.spacing.large),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.extension_off_outlined,
              size: tokens.spacing.extraLarge + tokens.spacing.small,
              color: theme.colorScheme.error,
              semanticLabel: message,
            ),
            SizedBox(height: tokens.spacing.medium),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            if (detail != null) ...<Widget>[
              SizedBox(height: tokens.spacing.small),
              SelectableText(
                detail!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
