import 'package:aiui_core/aiui_core.dart';
import 'package:test/test.dart';

/// Regression tests for the validator constructs MCP `inputSchema`s use:
/// composition (`anyOf`/`oneOf`/`allOf`), local `$ref`/`$defs` and the
/// annotation-only `format`. Unsupported constructs still fail closed.
void main() {
  const validator = ToolArgumentValidator();

  void expectInvalid(Map<String, Object?> schema, Object? value) {
    expect(
      () => validator.validate('t', schema, <String, Object?>{'value': value}),
      throwsA(isA<ToolArgumentException>()),
    );
  }

  void expectValid(Map<String, Object?> schema, Object? value) {
    validator.validate('t', schema, <String, Object?>{'value': value});
  }

  Map<String, Object?> objectWith(Map<String, Object?> valueSchema) =>
      <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{'value': valueSchema},
        'required': <String>['value'],
      };

  test('anyOf accepts values matching at least one branch', () {
    final schema = objectWith(<String, Object?>{
      'anyOf': <Object?>[
        <String, Object?>{'type': 'string', 'minLength': 2},
        <String, Object?>{'type': 'integer', 'minimum': 5},
      ],
    });
    expectValid(schema, 'ab');
    expectValid(schema, 5);
    expectInvalid(schema, 'a');
    expectInvalid(schema, 4);
    expectInvalid(schema, true);
  });

  test('oneOf requires exactly one matching branch', () {
    final schema = objectWith(<String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'number'},
        <String, Object?>{'type': 'integer'},
      ],
    });
    // 1 matches both number and integer → rejected; 1.5 matches number only.
    expectInvalid(schema, 1);
    expectValid(schema, 1.5);
    expectInvalid(schema, 'x');
  });

  test('allOf requires every branch and keeps sibling keywords', () {
    final schema = objectWith(<String, Object?>{
      'type': 'integer',
      'allOf': <Object?>[
        <String, Object?>{'minimum': 0},
        <String, Object?>{'maximum': 10},
      ],
    });
    expectValid(schema, 5);
    expectInvalid(schema, -1);
    expectInvalid(schema, 11);
    expectInvalid(schema, 5.5);
  });

  test(r'$ref resolves local $defs and definitions', () {
    final defsSchema = objectWith(<String, Object?>{
      'type': 'array',
      'items': <String, Object?>{r'$ref': r'#/$defs/item'},
    });
    defsSchema[r'$defs'] = <String, Object?>{
      'item': <String, Object?>{'type': 'string', 'pattern': r'^[a-z]+$'},
    };
    expectValid(defsSchema, <Object?>['abc']);
    expectInvalid(defsSchema, <Object?>['ABC']);

    final definitionsSchema = objectWith(<String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'id': <String, Object?>{r'$ref': r'#/definitions/id'},
      },
      'required': <String>['id'],
    });
    definitionsSchema['definitions'] = <String, Object?>{
      'id': <String, Object?>{'type': 'integer', 'minimum': 1},
    };
    validator.validate('t', definitionsSchema, <String, Object?>{
      'value': <String, Object?>{'id': 3},
    });
    expect(
      () => validator.validate('t', definitionsSchema, <String, Object?>{
        'value': <String, Object?>{'id': 0},
      }),
      throwsA(isA<ToolArgumentException>()),
    );
  });

  test(r'recursive $ref validates a finite tree', () {
    final schema = <String, Object?>{
      r'$ref': r'#/$defs/node',
      r'$defs': <String, Object?>{
        'node': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'value': <String, Object?>{'type': 'string'},
            'child': <String, Object?>{r'$ref': r'#/$defs/node'},
          },
          'required': <String>['value'],
          'additionalProperties': false,
        },
      },
    };
    validator.validate('t', schema, <String, Object?>{
      'value': 'a',
      'child': <String, Object?>{'value': 'b'},
    });
    expect(
      () => validator.validate('t', schema, <String, Object?>{
        'value': 'a',
        'child': <String, Object?>{'value': 2},
      }),
      throwsA(isA<ToolArgumentException>()),
    );
  });

  test(r'unresolvable, external and cyclic $refs fail closed', () {
    for (final ref in <String>[
      r'#/$defs/missing',
      r'https://example.test/schema.json#/x',
      r'#/$defs/x',
    ]) {
      final schema = <String, Object?>{
        r'$ref': ref,
        if (ref == r'#/$defs/x')
          r'$defs': <String, Object?>{
            'x': <String, Object?>{r'$ref': r'#/$defs/x'},
          },
      };
      expect(
        () => validator.validate('t', schema, const <String, Object?>{}),
        throwsA(isA<UnsupportedToolSchemaException>()),
        reason: 'ref $ref must be refused',
      );
    }
  });

  test('format is an annotation and is not asserted', () {
    final schema = objectWith(<String, Object?>{
      'type': 'string',
      'format': 'date-time',
    });
    expectValid(schema, 'not-a-date');
    expectInvalid(schema, 5);
  });

  test(r'declarations inside $defs are checked even when unreferenced', () {
    expect(
      () => validator.validate('t', <String, Object?>{
        'type': 'object',
        r'$defs': <String, Object?>{
          'unused': <String, Object?>{'not': <String, Object?>{}},
        },
      }, const <String, Object?>{}),
      throwsA(isA<UnsupportedToolSchemaException>()),
    );
  });

  test('unsupported composition declarations are refused', () {
    for (final keyword in <String>['anyOf', 'oneOf', 'allOf']) {
      expect(
        () => validator.validate('t', <String, Object?>{
          'type': 'object',
          keyword: <Object?>[],
        }, const <String, Object?>{}),
        throwsA(isA<UnsupportedToolSchemaException>()),
        reason: '$keyword must be a non-empty list',
      );
    }
  });
}
