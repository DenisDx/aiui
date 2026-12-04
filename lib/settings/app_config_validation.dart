/// One effective-candidate validator for startup, editor apply and import.
///
/// A draft or an incoming document is validated **after** descriptor defaults
/// and plugin mount layers are applied. Validating the raw stored tree gives
/// both kinds of wrong answer (SPEC §10.4):
///
/// * a false rejection when a value is supplied by a descriptor default or a
///   plugin layer (for example a Qwen provider with a default credential
///   reference), and
/// * a false acceptance when a cross-field rule is contradicted by a default
///   the draft leaves in place (for example a session duration budget with the
///   default per-call timeout above it).
///
/// The same [AppConfigEffectiveValidator] instance is used by
/// [AppConfigRuntime.open] for the initial load, by the aiset pre-commit probe
/// for editor apply, and by the import preview/commit path.
library;

import 'package:aiset_core/aiset_core.dart';

import 'app_config_schema.dart';

/// The result of validating one effective candidate.
final class AppConfigEffectiveValidation {
  /// Creates a validation result.
  const AppConfigEffectiveValidation({
    required this.issues,
    required this.effectiveRoot,
  });

  /// Semantic issues; empty means valid.
  final List<AppConfigIssue> issues;

  /// The effective root the rules ran against.
  final Object? effectiveRoot;

  /// Whether no rule was violated.
  bool get valid => issues.isEmpty;

  /// The issues in the transport-neutral aiset shape.
  List<AisetIssue> get aisetIssues => List<AisetIssue>.unmodifiable(
    issues.map(
      (issue) => AisetIssue(
        rule: issue.code,
        path: issue.path,
        message: issue.message,
      ),
    ),
  );
}

/// Pointers of nodes the descriptor preserves as inert extensions.
///
/// The descriptor is compiled with an `additional_children` hole on object
/// nodes, so [DescriptorNode.nodeAt] cannot distinguish a declared field from
/// a preserved extension. This walk follows the explicitly declared
/// `children`/array item shape only and reports each preserved pointer. It is
/// used by the import review to display what `ImportUnknownNodes.keep` retains.
List<String> appConfigExtensionPointers(
  CompiledDescriptor descriptor,
  Object? tree,
) {
  final pointers = <String>[];
  void walk(DescriptorNode node, Object? value, String pointer) {
    if (value is Map) {
      final children = node.children ?? const <String, DescriptorNode>{};
      for (final entry in value.entries) {
        final key = '${entry.key}';
        final childPointer =
            '${pointer == '/' ? '' : pointer}/${_escapePointer(key)}';
        final child = children[key];
        if (child == null) {
          pointers.add(childPointer);
        } else {
          walk(child, entry.value, childPointer);
        }
      }
    } else if (value is List) {
      final item = node.itemNode;
      if (item == null) return;
      for (var index = 0; index < value.length; index++) {
        walk(item, value[index], '$pointer/$index');
      }
    }
  }

  walk(descriptor.root, tree, '');
  return List<String>.unmodifiable(pointers);
}

String _escapePointer(String token) =>
    token.replaceAll('~', '~0').replaceAll('/', '~1');

/// Applies descriptor defaults and plugin layers, then runs aiui cross-field
/// rules over the effective candidate.
final class AppConfigEffectiveValidator {
  /// Creates a validator over one registered document.
  const AppConfigEffectiveValidator({
    required this.registration,
    required this.includeBraveTools,
  });

  /// The registered document (descriptor, layers and resolver).
  final AisetDocumentRegistration registration;

  /// Whether the Brave branches are part of the schema.
  final bool includeBraveTools;

  /// Validates [storedRoot] as a candidate for the stored document.
  AppConfigEffectiveValidation validateStored(Object? storedRoot) {
    final layered = applyMountLayers(storedRoot, registration.layers);
    final resolution = buildEffective(
      layered.tree,
      registration.descriptor.root,
      registration.resolver,
    );
    if (resolution.issues.any(
      (issue) => issue.severity == ResolutionSeverity.error,
    )) {
      return AppConfigEffectiveValidation(
        issues: <AppConfigIssue>[
          for (final issue in resolution.issues)
            if (issue.severity == ResolutionSeverity.error)
              AppConfigIssue(
                path: issue.path,
                code: issue.rule,
                message: issue.message,
              ),
        ],
        effectiveRoot: resolution.value,
      );
    }
    final issues = AppConfigSchema.validateMap(
      resolution.value,
      includeBraveTools: includeBraveTools,
    );
    return AppConfigEffectiveValidation(
      issues: issues,
      effectiveRoot: resolution.value,
    );
  }

  /// The aiset pre-commit probe.
  ///
  /// A non-null [Rejection] vetoes the commit, so an invalid draft writes
  /// nothing and the previous effective values stay in force.
  Object? probe(Object? before, Object? after, List<String> changedPaths) {
    final validation = validateStored(after);
    if (validation.valid) return null;
    return Rejection(
      validation.aisetIssues,
      message:
          'The configuration violates ${validation.issues.length} validity '
          'rule(s); nothing was written.',
    );
  }
}
