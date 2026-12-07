/// Read-only display of a 12-word recovery phrase (proposal T4).
///
/// The widget renders numbered words for direct transcription. It never logs
/// the phrase and holds no reference beyond the widget lifetime; callers load
/// the words from `RecoveryKeyStore` for exactly one modal (SPEC §14).
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';

/// Copies [phrase] to the system clipboard and reports the result.
///
/// The phrase is never logged. A clipboard failure (for example a non-secure
/// origin, where `navigator.clipboard` is undefined) is surfaced to the user
/// with instructions to select and copy the words manually; it never fails
/// silently.
Future<void> copyMnemonicPhrase(BuildContext context, String phrase) async {
  var copied = false;
  try {
    await Clipboard.setData(ClipboardData(text: phrase));
    copied = true;
  } on Object {
    copied = false;
  }
  if (!context.mounted) return;
  final l10n = aiuiL10n(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(copied ? l10n.accountCopied : l10n.accountCopyUnavailable),
    ),
  );
}

/// Numbered word grid used by the new-user and show-key windows.
///
/// Words are laid out in a deterministic left-to-right, top-to-bottom grid.
/// Each chip is a separate semantics container with an explicit ordinal sort
/// key, so assistive technology reads the phrase in order 1..12 regardless of
/// the geometry of the wrapping layout.
class MnemonicWordsView extends StatelessWidget {
  /// Creates the word grid.
  const MnemonicWordsView({super.key, required this.words});

  /// Words in phrase order.
  final List<String> words;

  /// The minimum width of one word cell before the grid drops a column.
  static const double _minCellWidth = 140;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return SelectionArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final spacing = tokens.spacing.small;
          final available = constraints.maxWidth;
          final columns = available.isFinite
              ? ((available + spacing) / (_minCellWidth + spacing))
                    .floor()
                    .clamp(1, 4)
              : 4;
          final rows = <Widget>[];
          for (var start = 0; start < words.length; start += columns) {
            if (start > 0) rows.add(SizedBox(height: spacing));
            rows.add(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var offset = 0; offset < columns; offset++) ...<Widget>[
                    if (offset > 0) SizedBox(width: spacing),
                    Expanded(
                      child: start + offset < words.length
                          ? _MnemonicWordChip(
                              index: start + offset,
                              word: words[start + offset],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          );
        },
      ),
    );
  }
}

class _MnemonicWordChip extends StatelessWidget {
  const _MnemonicWordChip({required this.index, required this.word});

  final int index;
  final String word;

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    return Semantics(
      container: true,
      sortKey: OrdinalSortKey(index.toDouble()),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.small,
          vertical: tokens.spacing.extraSmall,
        ),
        decoration: BoxDecoration(
          color: tokens.palette.surfaceVariant,
          borderRadius: BorderRadius.circular(tokens.geometry.radiusSmall),
        ),
        child: Text(
          '${index + 1}. $word',
          key: ValueKey<String>('mnemonic-word-$index'),
          style: TextStyle(
            fontFamily: 'monospace',
            color: tokens.palette.onSurfaceVariant,
            fontSize: tokens.typography.monospaceSize,
          ),
        ),
      ),
    );
  }
}
