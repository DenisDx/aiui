import 'dart:io';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:test/test.dart';

/// Returns direct constructions of replaceable service types in [source].
///
/// This is the PLG-08 mechanism (SPEC 11.6): the core may only obtain a
/// replaceable type from the registry. It uses the analyzer's *resolved* AST,
/// so import prefixes and aliases are handled, and comments/strings cannot be
/// mistaken for code. A construction inside a constructor or factory body is
/// the implementation declaration point, not a use site, and is allowed.
///
/// The list of protected names is [replaceableServiceTypeNames] in `aiui_sdk`.
/// A new service implementation is covered automatically because the scanner
/// matches the constructed type's supertypes as well: constructing
/// `RouterImpl` is detected whenever `Router` is protected. Add the public
/// interface name to that list when a new replaceable service lands. The only
/// intentional extension hook is the same declaration-context exemption used
/// by the implementation factory; a future composition root must construct
/// standard implementations inside a constructor/factory body rather than at
/// an arbitrary use site.
Future<List<String>> findDirectConstructionsInDirectory(String path) async {
  final directory = Directory(path).absolute;
  final collection = AnalysisContextCollection(
    includedPaths: <String>[directory.path],
  );
  try {
    final violations = <String>[];
    for (final context in collection.contexts) {
      for (final file in context.contextRoot.analyzedFiles()) {
        if (!file.endsWith('.dart')) continue;
        final result = await context.currentSession.getResolvedUnit(file);
        if (result is! ResolvedUnitResult) continue;
        result.unit.accept(
          _ConstructionVisitor(
            replaceableServiceTypeNames.toSet(),
            result.lineInfo,
            file,
            violations,
          ),
        );
      }
    }
    return violations;
  } finally {
    await collection.dispose();
  }
}

final class _ConstructionVisitor extends RecursiveAstVisitor<void> {
  _ConstructionVisitor(
    this.replaceableNames,
    this.lineInfo,
    this.path,
    this.violations,
  );

  final Set<String> replaceableNames;
  final LineInfo lineInfo;
  final String path;
  final List<String> violations;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Construction inside a constructor or factory body is where the standard
    // implementation is declared, not a registry use site.
    if (node.thisOrAncestorOfType<ConstructorDeclaration>() == null) {
      _check(node.staticType, node.offset);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitConstructorReference(ConstructorReference node) {
    // A constructor tear-off is a construction capability even without an
    // immediate call site.
    if (node.thisOrAncestorOfType<ConstructorDeclaration>() == null) {
      final element = node.constructorName.type.element;
      _check(
        element is InterfaceElement ? element.thisType : null,
        node.offset,
      );
    }
    super.visitConstructorReference(node);
  }

  void _check(DartType? type, int offset) {
    final element = type?.element;
    if (element == null) return;
    final names = <String>{element.name ?? ''};
    if (element is InterfaceElement) {
      for (final supertype in element.allSupertypes) {
        names.add(supertype.element.name ?? '');
      }
    }
    final matches = names.intersection(replaceableNames);
    if (matches.isEmpty) return;
    final line = lineInfo.getLocation(offset).lineNumber;
    violations.add(
      '$path:$line: uses ${element.name} '
      '(replaceable ${(matches.toList()..sort()).first})',
    );
  }
}

void main() {
  group('PLG-08 resolved-AST scan', () {
    late Directory probe;

    setUp(() {
      probe = Directory(
        'build/plg08_probe_${DateTime.now().microsecondsSinceEpoch}',
      );
      probe.createSync(recursive: true);
      File('${probe.path}/probe.dart').writeAsStringSync('''
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/aiui_core.dart' as core;

Graph _graph() => throw UnimplementedError();
Node _node(String id) => throw UnimplementedError();

Object? direct() => Router(graph: _graph(), nodeProvider: _node);
Object? prefixed() => core.Router(graph: _graph(), nodeProvider: _node);
void statement() {
  Router(graph: _graph(), nodeProvider: _node);
}

typedef RouterAlias = Router;
Object? typeAlias() => RouterAlias(graph: _graph(), nodeProvider: _node);

final tearOff = Router.new;
Object? viaTearOff({required Graph graph, required Node Function(String) nodeProvider}) =>
    tearOff(graph: graph, nodeProvider: nodeProvider);

// Comments and strings must not be mistaken for code.
const note = 'Router(graph: _graph(), nodeProvider: _node)';

final class Wrapper {
  // The implementation declaration point is allowed.
  factory Wrapper() => Router(graph: _graph(), nodeProvider: _node);
}
''');
    });

    tearDown(() {
      if (probe.existsSync()) probe.deleteSync(recursive: true);
    });

    test(
      'detects direct, prefixed, aliased and expression-statement construction',
      () async {
        final violations = await findDirectConstructionsInDirectory(probe.path);

        expect(violations, hasLength(5), reason: violations.join('\n'));
        expect(
          violations.where((item) => item.contains('probe.dart:')),
          hasLength(5),
        );
      },
    );
  });

  test('core sources never construct replaceable types directly', () async {
    final coreLib = Directory('lib').existsSync()
        ? Directory('lib')
        : Directory('packages/aiui_core/lib');
    expect(coreLib.existsSync(), isTrue);

    final violations = await findDirectConstructionsInDirectory(coreLib.path);

    expect(
      violations,
      isEmpty,
      reason:
          'the core must obtain replaceable services from the registry '
          '(SPEC 11.6, PLG-08)',
    );
  });
}
