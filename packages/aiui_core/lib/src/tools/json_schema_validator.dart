/// Minimal JSON Schema validation of tool arguments (SPEC 7.10, 7.2).
///
/// Tool declarations carry a JSON Schema `parameters` object. The full 2020-12
/// vocabulary is out of scope for Stage 1: this validator supports the subset
/// below and **fails explicitly** when a schema uses any other validation
/// keyword, so a tool is never executed without the intended validation.
///
/// Supported validation keywords:
/// `type` (string or list of strings), `properties`, `required`,
/// `additionalProperties` (boolean or schema), `items` (single schema),
/// `enum`, `const`, `minimum`, `maximum`, `exclusiveMinimum`,
/// `exclusiveMaximum`, `minLength`, `maxLength`, `pattern`, `minItems`,
/// `maxItems`, `uniqueItems`, `minProperties`, `maxProperties`, and the
/// composition keywords `allOf`, `anyOf`, `oneOf` plus local `$ref` resolution
/// through `#/$defs/...`, `#/definitions/...` and arbitrary local JSON
/// Pointers.
///
/// Annotations that do not affect validation are ignored: `$schema`, `$id`,
/// `$anchor`, `$comment`, `title`, `description`, `default`, `examples`,
/// `deprecated`, `readOnly`, `writeOnly`, `format` (annotation only; formats
/// are NOT asserted). `$defs`/`definitions` are containers whose subschemas
/// are validated as declarations and can be referenced.
///
/// External `$ref`s and every other assertion keyword remain unsupported and
/// fail explicitly, so a tool is never executed without the intended
/// validation.
///
/// Values are compared structurally. Issue messages name the path and the
/// violated rule and never include the offending value, which may be sensitive
/// (SPEC 13).
library;

/// Raised when arguments do not satisfy the tool schema.
final class ToolArgumentException implements Exception {
  /// Creates a validation failure for [tool].
  ToolArgumentException(this.tool, List<String> issues)
    : issues = List<String>.unmodifiable(issues);

  /// Tool name.
  final String tool;

  /// Human-readable issue descriptions without argument values.
  final List<String> issues;

  @override
  String toString() =>
      'tool "$tool" arguments are invalid: ${issues.join('; ')}';
}

/// Raised when a tool schema uses a construct outside the supported subset.
///
/// The call is refused rather than executed without validation (SPEC 7.10).
final class UnsupportedToolSchemaException implements Exception {
  /// Creates a failure for [tool] at schema [path].
  UnsupportedToolSchemaException(this.tool, this.path, this.keyword);

  /// Tool name.
  final String tool;

  /// JSON path of the unsupported construct.
  final String path;

  /// Unsupported keyword or construct.
  final String keyword;

  @override
  String toString() =>
      'tool "$tool" schema at $path uses unsupported construct "$keyword"';
}

/// Validates tool arguments against a JSON Schema subset (SPEC 7.10).
final class ToolArgumentValidator {
  /// Creates a validator.
  const ToolArgumentValidator();

  static const Set<String> _ignoredKeywords = <String>{
    r'$schema',
    r'$id',
    r'$anchor',
    r'$comment',
    'title',
    'description',
    'default',
    'examples',
    'deprecated',
    'readOnly',
    'writeOnly',
    'format',
  };

  static const Set<String> _supportedKeywords = <String>{
    'type',
    'properties',
    'required',
    'additionalProperties',
    'items',
    'enum',
    'const',
    'minimum',
    'maximum',
    'exclusiveMinimum',
    'exclusiveMaximum',
    'minLength',
    'maxLength',
    'pattern',
    'minItems',
    'maxItems',
    'uniqueItems',
    'minProperties',
    'maxProperties',
    'allOf',
    'anyOf',
    'oneOf',
    r'$ref',
    r'$defs',
    'definitions',
  };

  /// Validates [arguments] against [schema].
  ///
  /// The whole schema tree is checked for unsupported constructs and malformed
  /// keyword declarations first, independently of the argument values: a
  /// schema that declares `uniqueItems: "yes"` or `type: null` is refused even
  /// when the corresponding value is absent (step4a-review R4-06). Only then
  /// are the rules applied to [arguments].
  ///
  /// Throws [ToolArgumentException] when a rule is violated and
  /// [UnsupportedToolSchemaException] when the schema is outside the supported
  /// subset.
  void validate(
    String tool,
    Map<String, Object?> schema,
    Map<String, Object?> arguments,
  ) {
    _checkSchemaDeclarations(tool, schema, schema, r'$', 0, <String>{});
    final issues = <String>[];
    _validate(tool, schema, schema, arguments, r'$', issues);
    if (issues.isNotEmpty) throw ToolArgumentException(tool, issues);
  }

  /// Validates every keyword declaration in the schema tree (R4-06).
  ///
  /// Runs before instance checks, so declarations are verified even when the
  /// argument has no value at the corresponding path. Annotation keywords are
  /// ignored as before. [root] is the complete schema, used to resolve local
  /// `$ref`s; [visitingRefs] stops a recursive reference from being checked
  /// twice in one branch.
  void _checkSchemaDeclarations(
    String tool,
    Object? root,
    Object? schema,
    String path,
    int depth,
    Set<String> visitingRefs,
  ) {
    if (depth > 64) {
      throw UnsupportedToolSchemaException(tool, path, 'schema nesting');
    }
    if (schema is bool) return;
    if (schema is! Map) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        'non-object schema (${schema.runtimeType})',
      );
    }
    final map = _stringKeyed(tool, schema, path);
    for (final keyword in map.keys) {
      if (_ignoredKeywords.contains(keyword)) continue;
      if (!_supportedKeywords.contains(keyword)) {
        throw UnsupportedToolSchemaException(tool, path, keyword);
      }
    }

    if (map.containsKey('type')) {
      _checkTypeDeclaration(tool, map['type'], path);
    }

    if (map.containsKey('properties')) {
      final properties = map['properties'];
      if (properties is! Map) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'properties (not an object)',
        );
      }
      final propertySchemas = _stringKeyed(
        tool,
        properties,
        '$path.properties',
      );
      for (final entry in propertySchemas.entries) {
        _checkSchemaDeclarations(
          tool,
          root,
          entry.value,
          '$path.${entry.key}',
          depth + 1,
          visitingRefs,
        );
      }
    }

    if (map.containsKey('required')) {
      final required = map['required'];
      if (required is! List || required.any((item) => item is! String)) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'required (not a list of strings)',
        );
      }
    }

    if (map.containsKey('additionalProperties')) {
      final additional = map['additionalProperties'];
      if (additional is Map) {
        _checkSchemaDeclarations(
          tool,
          root,
          additional,
          '$path.*',
          depth + 1,
          visitingRefs,
        );
      } else if (additional is! bool) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'additionalProperties (not a boolean or schema)',
        );
      }
    }

    if (map.containsKey('items')) {
      final items = map['items'];
      if (items is Map || items is bool) {
        _checkSchemaDeclarations(
          tool,
          root,
          items,
          '$path[]',
          depth + 1,
          visitingRefs,
        );
      } else {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'items (not a schema)',
        );
      }
    }

    for (final keyword in const <String>['allOf', 'anyOf', 'oneOf']) {
      if (!map.containsKey(keyword)) continue;
      final branches = map[keyword];
      if (branches is! List || branches.isEmpty) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          '$keyword (not a non-empty list of schemas)',
        );
      }
      for (var index = 0; index < branches.length; index++) {
        _checkSchemaDeclarations(
          tool,
          root,
          branches[index],
          '$path.$keyword[$index]',
          depth + 1,
          visitingRefs,
        );
      }
    }

    for (final keyword in const <String>[r'$defs', 'definitions']) {
      if (!map.containsKey(keyword)) continue;
      final definitions = map[keyword];
      if (definitions is! Map) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          '$keyword (not an object of schemas)',
        );
      }
      final entries = _stringKeyed(tool, definitions, '$path.$keyword');
      for (final entry in entries.entries) {
        _checkSchemaDeclarations(
          tool,
          root,
          entry.value,
          '$path.$keyword.${entry.key}',
          depth + 1,
          visitingRefs,
        );
      }
    }

    if (map.containsKey(r'$ref')) {
      final ref = map[r'$ref'];
      if (ref is! String) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          r'$ref (not a string)',
        );
      }
      final resolved = _resolveRef(tool, root, ref, path);
      if (visitingRefs.add(ref)) {
        _checkSchemaDeclarations(
          tool,
          root,
          resolved,
          '$path<ref>',
          depth + 1,
          visitingRefs,
        );
        visitingRefs.remove(ref);
      }
    }

    if (map.containsKey('enum')) {
      final enumValues = map['enum'];
      if (enumValues is! List) {
        throw UnsupportedToolSchemaException(tool, path, 'enum (not a list)');
      }
    }

    if (map.containsKey('uniqueItems') && map['uniqueItems'] is! bool) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        'uniqueItems (not a boolean)',
      );
    }

    for (final keyword in const <String>[
      'minimum',
      'maximum',
      'exclusiveMinimum',
      'exclusiveMaximum',
    ]) {
      if (!map.containsKey(keyword)) continue;
      final value = map[keyword];
      if (value is! num || (value is double && !value.isFinite)) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          '$keyword (not a finite number)',
        );
      }
    }

    for (final keyword in const <String>[
      'minLength',
      'maxLength',
      'minItems',
      'maxItems',
      'minProperties',
      'maxProperties',
    ]) {
      if (!map.containsKey(keyword)) continue;
      final value = map[keyword];
      if (value is! int || value < 0) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          '$keyword (not a non-negative integer)',
        );
      }
    }

    if (map.containsKey('pattern')) {
      final pattern = map['pattern'];
      if (pattern is! String) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'pattern (not a string)',
        );
      }
      try {
        RegExp(pattern);
      } on FormatException {
        throw UnsupportedToolSchemaException(tool, path, 'pattern (invalid)');
      }
    }
  }

  void _validate(
    String tool,
    Object? root,
    Object? schema,
    Object? value,
    String path,
    List<String> issues, [
    int depth = 0,
  ]) {
    if (depth > 256) {
      // Fail closed on a recursive schema without a base case or absurdly deep
      // data; never accept a value that could not be fully validated.
      throw UnsupportedToolSchemaException(tool, path, 'schema recursion');
    }
    if (schema is bool) {
      if (!schema) issues.add('$path: no value is allowed here');
      return;
    }
    if (schema is! Map) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        'non-object schema (${schema.runtimeType})',
      );
    }
    final map = _stringKeyed(tool, schema, path);
    for (final keyword in map.keys) {
      if (_ignoredKeywords.contains(keyword)) continue;
      if (!_supportedKeywords.contains(keyword)) {
        throw UnsupportedToolSchemaException(tool, path, keyword);
      }
    }

    // Composition keywords apply regardless of a type keyword.
    final ref = map[r'$ref'];
    if (ref != null) {
      if (ref is! String) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          r'$ref (not a string)',
        );
      }
      _validate(
        tool,
        root,
        _resolveRef(tool, root, ref, path),
        value,
        path,
        issues,
        depth + 1,
      );
    }
    final allOf = map['allOf'];
    if (allOf is List) {
      for (final branch in allOf) {
        _validate(tool, root, branch, value, path, issues, depth + 1);
      }
    }
    final anyOf = map['anyOf'];
    if (anyOf is List) {
      final matches = anyOf
          .where(
            (branch) =>
                _schemaMatches(tool, root, branch, value, path, depth + 1),
          )
          .length;
      if (matches == 0) {
        issues.add('$path: does not match any allowed schema');
      }
    }
    final oneOf = map['oneOf'];
    if (oneOf is List) {
      final matches = oneOf
          .where(
            (branch) =>
                _schemaMatches(tool, root, branch, value, path, depth + 1),
          )
          .length;
      if (matches != 1) {
        issues.add('$path: must match exactly one allowed schema');
      }
    }

    final type = map['type'];
    if (type != null) {
      _checkTypeDeclaration(tool, type, path);
      if (!_matchesType(type, value)) {
        issues.add('$path: expected ${_describeType(type)}');
        // A type mismatch makes the remaining type-specific rules meaningless.
        return;
      }
    }

    if (map.containsKey('const') && !_deepEquals(value, map['const'])) {
      issues.add('$path: value is not the allowed constant');
    }

    final enumValues = map['enum'];
    if (enumValues != null) {
      if (enumValues is! List) {
        throw UnsupportedToolSchemaException(tool, path, 'enum (not a list)');
      }
      if (!enumValues.any((candidate) => _deepEquals(value, candidate))) {
        issues.add('$path: value is not one of the allowed values');
      }
    }

    if (value is num) {
      _validateNumber(tool, map, value, path, issues);
    }
    if (value is String) {
      _validateString(tool, map, value, path, issues);
    }
    if (value is List) {
      _validateList(tool, root, map, value, path, issues, depth);
    }
    if (value is Map) {
      _validateObject(tool, root, map, value, path, issues, depth);
    }
  }

  /// Whether [value] satisfies one composition branch.
  bool _schemaMatches(
    String tool,
    Object? root,
    Object? schema,
    Object? value,
    String path,
    int depth,
  ) {
    final branchIssues = <String>[];
    _validate(tool, root, schema, value, path, branchIssues, depth);
    return branchIssues.isEmpty;
  }

  /// Resolves a local JSON-Pointer `$ref` against [root].
  ///
  /// Only same-document references (`#`, `#/$defs/name`, `#/definitions/name`
  /// and arbitrary local pointers) are supported. External references and
  /// unresolvable pointers fail explicitly: a tool is never executed with a
  /// schema that could not be fully resolved.
  Object? _resolveRef(String tool, Object? root, String ref, String path) {
    if (!ref.startsWith('#')) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        r'$ref (external reference)',
      );
    }
    final pointer = ref.substring(1);
    if (pointer.isEmpty) return root;
    if (!pointer.startsWith('/')) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        r'$ref (invalid JSON Pointer)',
      );
    }
    Object? current = root;
    for (final rawSegment in pointer.substring(1).split('/')) {
      final String segment;
      try {
        segment = Uri.decodeComponent(rawSegment)
            .replaceAll('~1', '/')
            .replaceAll('~0', '~');
      } on ArgumentError {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          r'$ref (invalid JSON Pointer escape)',
        );
      }
      if (current is Map) {
        if (!current.containsKey(segment)) {
          throw UnsupportedToolSchemaException(
            tool,
            path,
            r'$ref (unresolved reference)',
          );
        }
        current = current[segment];
      } else if (current is List) {
        final index = int.tryParse(segment);
        if (index == null || index < 0 || index >= current.length) {
          throw UnsupportedToolSchemaException(
            tool,
            path,
            r'$ref (unresolved reference)',
          );
        }
        current = current[index];
      } else {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          r'$ref (unresolved reference)',
        );
      }
    }
    if (current == null) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        r'$ref (unresolved reference)',
      );
    }
    return current;
  }

  void _validateNumber(
    String tool,
    Map<String, Object?> schema,
    num value,
    String path,
    List<String> issues,
  ) {
    if (!value.isFinite) {
      issues.add('$path: number must be finite');
    }
    final minimum = _numberKeyword(tool, schema, 'minimum', path);
    if (minimum != null && value < minimum) {
      issues.add('$path: value is below the minimum');
    }
    final maximum = _numberKeyword(tool, schema, 'maximum', path);
    if (maximum != null && value > maximum) {
      issues.add('$path: value is above the maximum');
    }
    final exclusiveMinimum = _numberKeyword(
      tool,
      schema,
      'exclusiveMinimum',
      path,
    );
    if (exclusiveMinimum != null && value <= exclusiveMinimum) {
      issues.add('$path: value is not above the exclusive minimum');
    }
    final exclusiveMaximum = _numberKeyword(
      tool,
      schema,
      'exclusiveMaximum',
      path,
    );
    if (exclusiveMaximum != null && value >= exclusiveMaximum) {
      issues.add('$path: value is not below the exclusive maximum');
    }
  }

  void _validateString(
    String tool,
    Map<String, Object?> schema,
    String value,
    String path,
    List<String> issues,
  ) {
    final minLength = _intKeyword(tool, schema, 'minLength', path);
    if (minLength != null && value.length < minLength) {
      issues.add('$path: string is shorter than $minLength characters');
    }
    final maxLength = _intKeyword(tool, schema, 'maxLength', path);
    if (maxLength != null && value.length > maxLength) {
      issues.add('$path: string is longer than $maxLength characters');
    }
    final pattern = schema['pattern'];
    if (pattern != null) {
      if (pattern is! String) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'pattern (not a string)',
        );
      }
      final RegExp expression;
      try {
        expression = RegExp(pattern);
      } on FormatException {
        throw UnsupportedToolSchemaException(tool, path, 'pattern (invalid)');
      }
      if (!expression.hasMatch(value)) {
        issues.add('$path: string does not match the required pattern');
      }
    }
  }

  void _validateList(
    String tool,
    Object? root,
    Map<String, Object?> schema,
    List<Object?> value,
    String path,
    List<String> issues,
    int depth,
  ) {
    final minItems = _intKeyword(tool, schema, 'minItems', path);
    if (minItems != null && value.length < minItems) {
      issues.add('$path: list has fewer than $minItems items');
    }
    final maxItems = _intKeyword(tool, schema, 'maxItems', path);
    if (maxItems != null && value.length > maxItems) {
      issues.add('$path: list has more than $maxItems items');
    }
    if (schema['uniqueItems'] == true) {
      for (var i = 0; i < value.length; i++) {
        for (var j = i + 1; j < value.length; j++) {
          if (_deepEquals(value[i], value[j])) {
            issues.add('$path: list items must be unique');
            return;
          }
        }
      }
    }
    final items = schema['items'];
    if (items != null) {
      for (var i = 0; i < value.length; i++) {
        _validate(tool, root, items, value[i], '$path[$i]', issues, depth + 1);
      }
    }
  }

  void _validateObject(
    String tool,
    Object? root,
    Map<String, Object?> schema,
    Map<Object?, Object?> value,
    String path,
    List<String> issues,
    int depth,
  ) {
    if (value.keys.any((key) => key is! String)) {
      issues.add('$path: object keys must be strings');
    }
    final minProperties = _intKeyword(tool, schema, 'minProperties', path);
    if (minProperties != null && value.length < minProperties) {
      issues.add('$path: object has fewer than $minProperties properties');
    }
    final maxProperties = _intKeyword(tool, schema, 'maxProperties', path);
    if (maxProperties != null && value.length > maxProperties) {
      issues.add('$path: object has more than $maxProperties properties');
    }

    final required = schema['required'];
    if (required != null) {
      if (required is! List || required.any((item) => item is! String)) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'required (not a list of strings)',
        );
      }
      for (final name in required.cast<String>()) {
        if (!value.containsKey(name)) {
          issues.add('$path: missing required property "$name"');
        }
      }
    }

    final properties = schema['properties'];
    Map<String, Object?>? propertySchemas;
    if (properties != null) {
      if (properties is! Map) {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'properties (not an object)',
        );
      }
      propertySchemas = _stringKeyed(tool, properties, '$path.properties');
      for (final entry in propertySchemas.entries) {
        if (!value.containsKey(entry.key)) continue;
        _validate(
          tool,
          root,
          entry.value,
          value[entry.key],
          '$path.${entry.key}',
          issues,
          depth + 1,
        );
      }
    }

    final additional = schema['additionalProperties'];
    if (additional != null) {
      final unknown = value.keys.whereType<String>().where(
        (key) => !(propertySchemas?.containsKey(key) ?? false),
      );
      if (additional == false && unknown.isNotEmpty) {
        issues.add('$path: unknown properties are not allowed');
      } else if (additional is Map || additional is bool) {
        if (additional != true) {
          for (final key in unknown) {
            _validate(
              tool,
              root,
              additional,
              value[key],
              '$path.$key',
              issues,
              depth + 1,
            );
          }
        }
      } else {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'additionalProperties (not a boolean or schema)',
        );
      }
    }
  }

  static const Set<String> _jsonTypes = <String>{
    'object',
    'array',
    'string',
    'integer',
    'number',
    'boolean',
    'null',
  };

  void _checkTypeDeclaration(String tool, Object? type, String path) {
    if (type is String) {
      if (!_jsonTypes.contains(type)) {
        throw UnsupportedToolSchemaException(tool, path, 'type "$type"');
      }
      return;
    }
    if (type is List) {
      for (final item in type) {
        if (item is! String || !_jsonTypes.contains(item)) {
          throw UnsupportedToolSchemaException(tool, path, 'type list');
        }
      }
      return;
    }
    throw UnsupportedToolSchemaException(tool, path, 'type (not a string)');
  }

  bool _matchesType(Object? type, Object? value) {
    if (type is String) return _matchesSingleType(type, value);
    if (type is List) {
      return type.any(
        (candidate) =>
            candidate is String && _matchesSingleType(candidate, value),
      );
    }
    throw ArgumentError('schema "type" must be a string or a list of strings');
  }

  bool _matchesSingleType(String type, Object? value) {
    switch (type) {
      case 'object':
        return value is Map;
      case 'array':
        return value is List;
      case 'string':
        return value is String;
      case 'integer':
        return value is int;
      case 'number':
        return value is num;
      case 'boolean':
        return value is bool;
      case 'null':
        return value == null;
      default:
        throw ArgumentError('unknown schema type "$type"');
    }
  }

  String _describeType(Object? type) {
    if (type is String) return type;
    if (type is List) return type.whereType<String>().join(' or ');
    return 'a supported type';
  }

  num? _numberKeyword(
    String tool,
    Map<String, Object?> schema,
    String keyword,
    String path,
  ) {
    final value = schema[keyword];
    if (value == null) return null;
    if (value is! num) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        '$keyword (not a number)',
      );
    }
    return value;
  }

  int? _intKeyword(
    String tool,
    Map<String, Object?> schema,
    String keyword,
    String path,
  ) {
    final value = schema[keyword];
    if (value == null) return null;
    if (value is! int || value < 0) {
      throw UnsupportedToolSchemaException(
        tool,
        path,
        '$keyword (not a non-negative integer)',
      );
    }
    return value;
  }

  Map<String, Object?> _stringKeyed(
    String tool,
    Map<dynamic, dynamic> map,
    String path,
  ) {
    final result = <String, Object?>{};
    for (final entry in map.entries) {
      if (entry.key is! String) {
        throw UnsupportedToolSchemaException(tool, path, 'non-string key');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  bool _deepEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key)) return false;
        if (!_deepEquals(a[key], b[key])) return false;
      }
      return true;
    }
    return a == b;
  }
}
