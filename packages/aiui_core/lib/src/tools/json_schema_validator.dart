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
/// `maxItems`, `uniqueItems`, `minProperties`, `maxProperties`.
///
/// Annotations that do not affect validation are ignored: `$schema`, `$id`,
/// `$comment`, `title`, `description`, `default`, `examples`, `deprecated`,
/// `readOnly`, `writeOnly`.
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
    r'$comment',
    'title',
    'description',
    'default',
    'examples',
    'deprecated',
    'readOnly',
    'writeOnly',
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
    _checkSchemaDeclarations(tool, schema, r'$', 0);
    final issues = <String>[];
    _validate(tool, schema, arguments, r'$', issues);
    if (issues.isNotEmpty) throw ToolArgumentException(tool, issues);
  }

  /// Validates every keyword declaration in the schema tree (R4-06).
  ///
  /// Runs before instance checks, so declarations are verified even when the
  /// argument has no value at the corresponding path. Annotation keywords are
  /// ignored as before.
  void _checkSchemaDeclarations(
    String tool,
    Object? schema,
    String path,
    int depth,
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
          entry.value,
          '$path.${entry.key}',
          depth + 1,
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
        _checkSchemaDeclarations(tool, additional, '$path.*', depth + 1);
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
        _checkSchemaDeclarations(tool, items, '$path[]', depth + 1);
      } else {
        throw UnsupportedToolSchemaException(
          tool,
          path,
          'items (not a schema)',
        );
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
    Object? schema,
    Object? value,
    String path,
    List<String> issues,
  ) {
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
      _validateList(tool, map, value, path, issues);
    }
    if (value is Map) {
      _validateObject(tool, map, value, path, issues);
    }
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
    Map<String, Object?> schema,
    List<Object?> value,
    String path,
    List<String> issues,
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
        _validate(tool, items, value[i], '$path[$i]', issues);
      }
    }
  }

  void _validateObject(
    String tool,
    Map<String, Object?> schema,
    Map<Object?, Object?> value,
    String path,
    List<String> issues,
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
          entry.value,
          value[entry.key],
          '$path.${entry.key}',
          issues,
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
            _validate(tool, additional, value[key], '$path.$key', issues);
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
