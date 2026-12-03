/// JSON-compatible, deeply immutable values for tool arguments.
///
/// Tool arguments cross several pipeline stages (validation, hooks, the
/// confirmation dialog, handler execution). They are deep-copied and frozen at
/// the boundary so a model, hook or UI alias cannot change the payload after it
/// was validated or shown to the user (step4a-review C4-03).
///
/// The representation is restricted to the JSON data model: `null`, `bool`,
/// finite `int`/`double`, `String`, `List` and `Map<String, Object?>`. Anything
/// else (including cyclic or excessively deep structures) is rejected and the
/// call is refused instead of being executed with unvalidated data.
library;

/// Maximum nesting depth accepted for tool arguments.
const int maxToolJsonDepth = 64;

/// Returns a deeply immutable copy of [value], or `null` when [value] is not a
/// JSON-compatible value.
///
/// Maps and lists are copied into unmodifiable containers. Cycles and values
/// nested deeper than [maxToolJsonDepth] are rejected.
Object? freezeJsonValue(Object? value, {int maxDepth = maxToolJsonDepth}) {
  final result = _freeze(value, 0, maxDepth, <Object>[]);
  return result.ok ? result.value : null;
}

/// Returns a deeply immutable copy of [value] when it is a JSON object, or
/// `null` when it is not a JSON-compatible object.
Map<String, Object?>? freezeJsonObject(
  Object? value, {
  int maxDepth = maxToolJsonDepth,
}) {
  final frozen = freezeJsonValue(value, maxDepth: maxDepth);
  if (frozen is Map<String, Object?>) return frozen;
  return null;
}

final class _FreezeResult {
  const _FreezeResult(this.ok, this.value);

  final bool ok;
  final Object? value;
}

_FreezeResult _freeze(
  Object? value,
  int depth,
  int maxDepth,
  List<Object> ancestors,
) {
  if (depth > maxDepth) return const _FreezeResult(false, null);
  if (value == null || value is bool || value is String) {
    return _FreezeResult(true, value);
  }
  if (value is int) return _FreezeResult(true, value);
  if (value is double) {
    return value.isFinite
        ? _FreezeResult(true, value)
        : const _FreezeResult(false, null);
  }
  if (value is List) {
    if (!_enter(value, ancestors)) return const _FreezeResult(false, null);
    final items = <Object?>[];
    for (final item in value) {
      final frozen = _freeze(item, depth + 1, maxDepth, ancestors);
      if (!frozen.ok) {
        _leave(value, ancestors);
        return const _FreezeResult(false, null);
      }
      items.add(frozen.value);
    }
    _leave(value, ancestors);
    return _FreezeResult(true, List<Object?>.unmodifiable(items));
  }
  if (value is Map) {
    if (!_enter(value, ancestors)) return const _FreezeResult(false, null);
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) {
        _leave(value, ancestors);
        return const _FreezeResult(false, null);
      }
      final frozen = _freeze(entry.value, depth + 1, maxDepth, ancestors);
      if (!frozen.ok) {
        _leave(value, ancestors);
        return const _FreezeResult(false, null);
      }
      result[key] = frozen.value;
    }
    _leave(value, ancestors);
    return _FreezeResult(true, Map<String, Object?>.unmodifiable(result));
  }
  return const _FreezeResult(false, null);
}

/// Tracks the current recursion path by identity to detect cycles.
bool _enter(Object container, List<Object> ancestors) {
  for (final ancestor in ancestors) {
    if (identical(ancestor, container)) return false;
  }
  ancestors.add(container);
  return true;
}

void _leave(Object container, List<Object> ancestors) {
  if (ancestors.isNotEmpty && identical(ancestors.last, container)) {
    ancestors.removeLast();
  }
}
