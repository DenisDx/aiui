#!/usr/bin/env python3
"""Generate the aiui Dart packet classes from the language-neutral schemas.

The authoritative definitions of the packet envelope, the audio stream
descriptor, audio packets, event packets, attachments and the event-kind
catalog live as JSON Schema in ``schema/`` (SPEC 4.5). This tool renders them
as Dart value classes in
``packages/aiui_sdk/lib/src/generated/packets.g.dart``. Both languages consume
the same serialized formats; no hand-written Dart copy of a schema is allowed.

Supported JSON Schema subset (anything else is rejected explicitly, never
guessed at):

* object definitions with ``properties``, ``required``, ``description`` and
  ``additionalProperties`` (``true`` keeps unknown fields in ``extraFields``;
  any other value than a JSON boolean is rejected);
* ``allOf`` of object schemas and references, merged in order (later
  properties win);
* ``$ref`` of the form ``#/$defs/name`` or ``file.schema.json#/$defs/name``;
* property types ``string``, ``integer``, ``number``, ``boolean``, ``array``
  and ``object``; ``type`` may be a ``[type, "null"]`` pair;
* ``format: byte`` for base64-encoded binary content (``Uint8List``);
* ``enum`` and ``const`` values, validated by the generated ``fromJson``;
* annotations ``x-dart-class``, ``x-dart-implements``, ``x-dart-style:
  constants`` and ``x-dart-checks`` (cross-field rules, see below).

Every schema object is checked against a whitelist of the keywords above.
Any other keyword — in particular an assertion keyword such as ``minLength``,
``minimum``, ``pattern``, ``if``/``then`` or ``oneOf`` — fails the generator
instead of silently disappearing from the generated code. Prose descriptions
may still document runtime policy that the generated classes do not enforce.

Dart members are lowerCamelCase; the JSON keys keep the schema spelling. So
``turn_id`` is the field ``turnId`` and remains ``"turn_id"`` on the wire.

Generated ``fromJson`` enforces types, required fields, enums, constants and
the explicit ``x-dart-checks`` rules. It distinguishes an absent optional key
from an explicit ``null``: explicit ``null`` is rejected for optional fields
whose schema type is not nullable, while a nullable field (``turn_id``) keeps
its serialized presence through a ``<field>Present`` flag. Numeric bounds and
conditions described only in prose remain runtime policy.

Cross-field checks (``x-dart-checks``) are a Dart extension. Each entry is one
of:

* ``{"rule": "presence", "field": <member>, "when": <condition>, "message":
  ...}`` — the member must not be null when the condition holds;
* ``{"rule": "equal", "left": <member path>, "right": <member path>, "message":
  ...}`` — both non-null values must be equal;
* ``{"rule": "equals", "field": <member>, "when": <condition>, "value": <JSON
  scalar>, "message": ...}`` — the member must equal the value when the
  condition holds.

A condition is ``{"field": <member>, "in": [values...]}`` or
``{"field": <member>, "equals": value}``. Member paths are Dart member names,
dot-separated for nested access (``descriptor.streamId``). Malformed checks
fail the generator.

Usage::

    python3 tool/gen_schema.py           # rewrite the generated file
    python3 tool/gen_schema.py --check   # fail if the file is stale

The output depends only on the schema files: no timestamps, sorted input
files and insertion-ordered definitions make regeneration byte-identical. The
rendered source is passed through `dart format` so the tracked file matches
the repository formatting; the Dart SDK must be on PATH (as for the rest of
the project).
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SCHEMA_DIR = PROJECT_ROOT / "schema"
OUTPUT_PATH = (
    PROJECT_ROOT
    / "packages"
    / "aiui_sdk"
    / "lib"
    / "src"
    / "generated"
    / "packets.g.dart"
)

# Reserved words and built-in/contextual identifiers that cannot be used as
# generated Dart member names.
_DART_RESERVED = frozenset(
    {
        "abstract",
        "as",
        "assert",
        "async",
        "await",
        "base",
        "break",
        "case",
        "catch",
        "class",
        "const",
        "continue",
        "covariant",
        "default",
        "deferred",
        "do",
        "dynamic",
        "else",
        "enum",
        "export",
        "extends",
        "extension",
        "external",
        "factory",
        "false",
        "final",
        "finally",
        "for",
        "Function",
        "get",
        "hide",
        "if",
        "implements",
        "import",
        "in",
        "interface",
        "is",
        "late",
        "library",
        "mixin",
        "native",
        "never",
        "new",
        "null",
        "of",
        "on",
        "operator",
        "out",
        "part",
        "required",
        "rethrow",
        "return",
        "sealed",
        "set",
        "show",
        "static",
        "super",
        "switch",
        "sync",
        "this",
        "throw",
        "true",
        "try",
        "typedef",
        "var",
        "void",
        "when",
        "while",
        "with",
        "yield",
    }
)

# Schema keywords the generator understands. Anything else — notably assertion
# keywords such as minLength/minimum/pattern/if/then/oneOf — is rejected.
_SUPPORTED_KEYWORDS = frozenset(
    {
        "$defs",
        "$id",
        "$ref",
        "$schema",
        "additionalProperties",
        "allOf",
        "const",
        "description",
        "enum",
        "format",
        "items",
        "properties",
        "required",
        "title",
        "type",
        "x-dart-checks",
        "x-dart-class",
        "x-dart-implements",
        "x-dart-style",
    }
)

_IDENTIFIER = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\Z")


class SchemaError(Exception):
    """A schema construct outside the documented generator subset."""


def _check_identifier(identifier: str, owner: str) -> str:
    """Return [identifier] when it is a safe Dart identifier."""
    if not _IDENTIFIER.fullmatch(identifier):
        raise SchemaError(f"{owner}: {identifier!r} is not a valid Dart identifier")
    return identifier


def _dart_string(value: str) -> str:
    """Render [value] as a single Dart string literal.

    Centralised so that every emitted literal escapes backslashes, quotes,
    control characters and ``$`` interpolation. ``json.dumps`` supplies the
    JSON-compatible escapes; ``$`` is escaped separately because Dart would
    otherwise interpolate it.
    """
    return json.dumps(value, ensure_ascii=False).replace("$", "\\$")


def _dart_literal(value: object) -> str:
    """Render a JSON scalar as a Dart literal."""
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, float):
        return repr(value)
    if isinstance(value, str):
        return _dart_string(value)
    raise SchemaError(f"unsupported literal in x-dart-checks: {value!r}")


def _doc_lines(text: str | None, fallback: str | None = None) -> list[str]:
    """Render [text] as ``///`` doc-comment lines, one per source line."""
    if not text:
        return [f"/// {fallback}"] if fallback else []
    normalised = text.replace("\r\n", "\n").replace("\r", "\n")
    lines: list[str] = []
    for raw in normalised.split("\n"):
        line = f"/// {raw}".rstrip() if raw else "///"
        lines.append(line)
    return lines


def _check_keywords(schema: dict[str, object], owner: str) -> None:
    """Reject schema keywords outside the supported subset."""
    unsupported = sorted(set(schema) - _SUPPORTED_KEYWORDS)
    if unsupported:
        raise SchemaError(
            f"{owner}: unsupported schema keyword(s) "
            f"{', '.join(sorted(unsupported))}; add generator support instead "
            "of letting them disappear silently"
        )


@dataclass(frozen=True)
class Document:
    """One parsed schema file."""

    name: str
    data: dict[str, object]


@dataclass(frozen=True)
class TypeInfo:
    """Dart type and JSON reader shape of one schema value."""

    dart: str
    kind: str
    nullable: bool = False
    class_name: str | None = None
    item: "TypeInfo | None" = None
    enum_strings: tuple[str, ...] | None = None
    enum_ints: tuple[int, ...] | None = None


@dataclass(frozen=True)
class Property:
    """One generated field."""

    wire_name: str
    dart_name: str
    description: str
    info: TypeInfo
    required: bool
    constant: object | None
    presence: bool = False


@dataclass(frozen=True)
class Definition:
    """A definition selected for generation."""

    file: str
    key: str
    schema: dict[str, object]
    class_name: str
    style: str


def _words(name: str) -> list[str]:
    """Split a schema name into alphanumeric words."""
    return [part for part in re.split(r"[^A-Za-z0-9]+", name) if part]


def _pascal_case(name: str) -> str:
    """Convert a schema definition key to a Dart class name."""
    return _check_identifier(
        "".join(word[:1].upper() + word[1:] for word in _words(name)),
        f"definition {name!r}",
    )


def _lower_camel_case(name: str) -> str:
    """Convert a schema or event name to a Dart member name."""
    words = _words(name)
    if not words:
        raise SchemaError(f"cannot derive a Dart identifier from {name!r}")
    identifier = words[0][:1].lower() + words[0][1:]
    for word in words[1:]:
        identifier += word[:1].upper() + word[1:]
    if identifier in _DART_RESERVED:
        identifier += "Value"
    return _check_identifier(identifier, f"name {name!r}")


def load_documents() -> dict[str, Document]:
    """Load and index every ``schema/*.schema.json`` file."""
    documents: dict[str, Document] = {}
    for path in sorted(SCHEMA_DIR.glob("*.schema.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as error:
            raise SchemaError(f"{path}: invalid JSON: {error}") from error
        if not isinstance(data, dict):
            raise SchemaError(f"{path}: the schema root must be an object")
        documents[path.name] = Document(name=path.name, data=data)
    if not documents:
        raise SchemaError(f"{SCHEMA_DIR}: no *.schema.json files found")
    return documents


def resolve_ref(
    documents: dict[str, Document], reference: str, current_file: str
) -> tuple[dict[str, object], str, str]:
    """Resolve a local ``$ref`` to ``(schema, file, definition name)``."""
    file_part, _, fragment = reference.partition("#")
    filename = file_part or current_file
    if filename not in documents:
        raise SchemaError(f"{current_file}: unknown schema file in $ref {reference!r}")
    prefix = "/$defs/"
    if not fragment.startswith(prefix):
        raise SchemaError(
            f"{current_file}: only {prefix!r} fragments are supported in $ref, "
            f"got {reference!r}"
        )
    name = fragment[len(prefix) :]
    definitions = documents[filename].data.get("$defs")
    if not isinstance(definitions, dict) or name not in definitions:
        raise SchemaError(f"{filename}: $ref {reference!r} names an unknown definition")
    schema = definitions[name]
    if not isinstance(schema, dict):
        raise SchemaError(f"{filename}: definition {name!r} must be an object")
    return schema, filename, name


def _class_name(schema: dict[str, object], key: str) -> str:
    """Return the Dart class name of a definition."""
    override = schema.get("x-dart-class")
    if override is not None:
        if not isinstance(override, str) or not override:
            raise SchemaError(f"definition {key!r}: x-dart-class must be a string")
        return override
    name = _pascal_case(key)
    if not name:
        raise SchemaError(f"definition {key!r}: cannot derive a Dart class name")
    return name


def type_of(
    documents: dict[str, Document],
    schema: dict[str, object],
    current_file: str,
    owner: str,
) -> TypeInfo:
    """Describe the Dart type generated for a schema value."""
    _check_keywords(schema, owner)
    reference = schema.get("$ref")
    if reference is not None:
        if not isinstance(reference, str):
            raise SchemaError(f"{owner}: $ref must be a string")
        target, _, name = resolve_ref(documents, reference, current_file)
        dart = _class_name(target, name)
        return TypeInfo(dart=dart, kind="class", class_name=dart)

    declared = schema.get("type")
    nullable = False
    if isinstance(declared, list):
        alternatives = [item for item in declared if item != "null"]
        nullable = len(alternatives) != len(declared)
        if len(alternatives) != 1 or not isinstance(alternatives[0], str):
            raise SchemaError(f"{owner}: unsupported type union {declared!r}")
        declared = alternatives[0]

    enum = schema.get("enum")
    enum_strings: tuple[str, ...] | None = None
    enum_ints: tuple[int, ...] | None = None

    if declared == "string":
        kind = "bytes" if schema.get("format") == "byte" else "string"
        dart = "Uint8List" if kind == "bytes" else "String"
        if enum is not None:
            if not isinstance(enum, list) or not all(
                isinstance(item, str) for item in enum
            ):
                raise SchemaError(f"{owner}: string enum must be a list of strings")
            enum_strings = tuple(enum)
    elif declared == "integer":
        dart, kind = "int", "integer"
        if enum is not None:
            if not isinstance(enum, list) or not all(
                isinstance(item, int) and not isinstance(item, bool) for item in enum
            ):
                raise SchemaError(f"{owner}: integer enum must be a list of integers")
            enum_ints = tuple(enum)
    elif declared == "number":
        dart, kind = "double", "number"
    elif declared == "boolean":
        dart, kind = "bool", "boolean"
    elif declared == "array":
        items = schema.get("items")
        if not isinstance(items, dict):
            raise SchemaError(f"{owner}: array items must be a schema object")
        item = type_of(documents, items, current_file, f"{owner}[]")
        if item.nullable:
            raise SchemaError(f"{owner}: nullable array items are not supported")
        return TypeInfo(
            dart=f"List<{item.dart}>",
            kind="list",
            nullable=nullable,
            item=item,
        )
    elif declared == "object":
        if schema.get("properties") or schema.get("allOf"):
            raise SchemaError(
                f"{owner}: inline object properties are not supported; "
                "declare a $defs object and use $ref"
            )
        dart, kind = "Map<String, Object?>", "object"
    else:
        raise SchemaError(f"{owner}: unsupported type {declared!r}")

    return TypeInfo(
        dart=dart,
        kind=kind,
        nullable=nullable,
        enum_strings=enum_strings,
        enum_ints=enum_ints,
    )


def flatten_object(
    documents: dict[str, Document],
    schema: dict[str, object],
    current_file: str,
    owner: str,
    seen: frozenset[str] = frozenset(),
) -> tuple[list[tuple[str, dict[str, object], str]], list[str], bool, str | None]:
    """Merge an object schema and its ``allOf`` parts.

    Returns ``(properties, required, additionalProperties, description)`` where
    each property is ``(name, schema object, defining file)``.
    """
    properties: list[tuple[str, dict[str, object], str]] = []
    required: list[str] = []
    additional = bool(schema.get("additionalProperties", False))
    description = schema.get("description")

    parts = schema.get("allOf", [])
    if not isinstance(parts, list):
        raise SchemaError(f"{owner}: allOf must be a list")
    for index, part in enumerate(parts):
        if not isinstance(part, dict):
            raise SchemaError(f"{owner}: allOf items must be schema objects")
        if "$ref" in part:
            reference = part["$ref"]
            if not isinstance(reference, str):
                raise SchemaError(f"{owner}: allOf $ref must be a string")
            if reference in seen:
                raise SchemaError(f"{owner}: recursive allOf reference {reference!r}")
            target, target_file = resolve_ref(documents, reference, current_file)[:2]
            nested_seen = seen | {reference}
        else:
            target, target_file = part, current_file
            nested_seen = seen
        nested, nested_required, nested_additional, _ = flatten_object(
            documents,
            target,
            target_file,
            f"{owner} allOf[{index}]",
            nested_seen,
        )
        for name, value, value_file in nested:
            properties = [item for item in properties if item[0] != name]
            properties.append((name, value, value_file))
        required.extend(nested_required)
        additional = additional or nested_additional

    declared = schema.get("properties", {})
    if not isinstance(declared, dict):
        raise SchemaError(f"{owner}: properties must be an object")
    for name, value in declared.items():
        if not isinstance(value, dict):
            raise SchemaError(f"{owner}.{name}: property schema must be an object")
        properties = [item for item in properties if item[0] != name]
        properties.append((name, value, current_file))
    declared_required = schema.get("required", [])
    if not isinstance(declared_required, list) or not all(
        isinstance(item, str) for item in declared_required
    ):
        raise SchemaError(f"{owner}: required must be a list of strings")
    required.extend(declared_required)

    deduplicated: list[str] = []
    for name in required:
        if name not in deduplicated:
            deduplicated.append(name)
    known = {name for name, _, _ in properties}
    for name in deduplicated:
        if name not in known:
            raise SchemaError(f"{owner}: required property {name!r} is not declared")
    if not isinstance(description, str):
        description = None
    return properties, deduplicated, additional, description


def collect_definitions(documents: dict[str, Document]) -> list[Definition]:
    """Select the definitions that become Dart code, in deterministic order."""
    definitions: list[Definition] = []
    for filename in sorted(documents):
        raw = documents[filename].data.get("$defs", {})
        if not isinstance(raw, dict):
            raise SchemaError(f"{filename}: $defs must be an object")
        for key, schema in raw.items():
            if not isinstance(schema, dict):
                raise SchemaError(f"{filename}: definition {key!r} must be an object")
            style = schema.get("x-dart-style")
            if style == "constants":
                definitions.append(
                    Definition(
                        file=filename,
                        key=key,
                        schema=schema,
                        class_name=_class_name(schema, key),
                        style="constants",
                    )
                )
                continue
            if style is not None:
                raise SchemaError(
                    f"{filename}: definition {key!r} has unsupported "
                    f"x-dart-style {style!r}"
                )
            declared = schema.get("type")
            is_object = declared == "object" or "allOf" in schema or "properties" in schema
            if not is_object:
                continue
            definitions.append(
                Definition(
                    file=filename,
                    key=key,
                    schema=schema,
                    class_name=_class_name(schema, key),
                    style="class",
                )
            )
    names = [definition.class_name for definition in definitions]
    duplicates = sorted({name for name in names if names.count(name) > 1})
    if duplicates:
        raise SchemaError(f"duplicate generated class name(s): {', '.join(duplicates)}")
    return definitions


def build_class(
    documents: dict[str, Document], definition: Definition
) -> tuple[list[Property], bool, str | None]:
    """Flatten a class definition into generated properties."""
    schema = definition.schema
    raw_properties, required_names, additional, description = flatten_object(
        documents,
        schema,
        definition.file,
        f"{definition.file}#{definition.key}",
    )
    properties: list[Property] = []
    used_names: set[str] = set()
    for wire_name, raw, file in raw_properties:
        dart_name = _lower_camel_case(wire_name)
        if dart_name in used_names:
            raise SchemaError(
                f"{definition.class_name}: two fields map to the Dart name "
                f"{dart_name!r}"
            )
        used_names.add(dart_name)
        info = type_of(
            documents, raw, file, f"{definition.class_name}.{wire_name}"
        )
        constant = raw.get("const")
        if constant is not None:
            declared = raw.get("type")
            if declared == "string":
                if not isinstance(constant, str):
                    raise SchemaError(
                        f"{definition.class_name}.{wire_name}: const must be a string"
                    )
            elif declared == "integer":
                if not isinstance(constant, int) or isinstance(constant, bool):
                    raise SchemaError(
                        f"{definition.class_name}.{wire_name}: const must be an integer"
                    )
            else:
                raise SchemaError(
                    f"{definition.class_name}.{wire_name}: only string and integer "
                    "const values are supported"
                )
        prop_description = raw.get("description")
        properties.append(
            Property(
                wire_name=wire_name,
                dart_name=dart_name,
                description=prop_description if isinstance(prop_description, str) else "",
                info=info,
                required=wire_name in required_names,
                constant=constant,
            )
        )
    implements = schema.get("x-dart-implements", [])
    if not isinstance(implements, list) or not all(
        isinstance(item, str) and item for item in implements
    ):
        raise SchemaError(
            f"{definition.class_name}: x-dart-implements must be a list of names"
        )
    if implements and not additional:
        raise SchemaError(
            f"{definition.class_name}: a Packet implementation must set "
            "additionalProperties to true to keep unknown fields"
        )
    return properties, additional, description


def _requirements(info: TypeInfo, requirements: set[str]) -> None:
    """Collect the private helpers needed to read [info]."""
    if info.kind == "class":
        requirements.add("_readObject")
    elif info.kind == "string":
        if info.enum_strings is not None:
            requirements.update({"_readEnum", "_readString"})
        else:
            requirements.add("_readString")
    elif info.kind == "bytes":
        requirements.add("_readBytes")
    elif info.kind == "integer":
        if info.enum_ints is not None:
            requirements.update({"_readIntEnum", "_readInt"})
        else:
            requirements.add("_readInt")
    elif info.kind == "number":
        requirements.add("_readDouble")
    elif info.kind == "boolean":
        requirements.add("_readBool")
    elif info.kind == "object":
        requirements.add("_readObject")
    elif info.kind == "list":
        requirements.add("_readList")
        assert info.item is not None
        _requirements(info.item, requirements)
    else:  # pragma: no cover - guarded by type_of
        raise SchemaError(f"unsupported type kind {info.kind!r}")


def _dart_type(prop: Property) -> str:
    """Return the declared Dart type of a field, with optionality."""
    nullable = prop.info.nullable or not prop.required
    return prop.info.dart + ("?" if nullable else "")


def _read_argument(info: TypeInfo, value: str, field: str, owner: str) -> str:
    """Return the Dart expression that reads one JSON value."""
    escaped_field = field.replace("\\", "\\\\").replace('"', '\\"')
    if info.kind == "class":
        return (
            f'{info.class_name}.fromJson('
            f'_readObject({value}, "{escaped_field}", "{owner}"))'
        )
    if info.kind == "string":
        if info.enum_strings is not None:
            allowed = ", ".join(json.dumps(item) for item in info.enum_strings)
            return (
                f'_readEnum({value}, const <String>{{{allowed}}}, '
                f'"{escaped_field}", "{owner}")'
            )
        return f'_readString({value}, "{escaped_field}", "{owner}")'
    if info.kind == "bytes":
        return f'_readBytes({value}, "{escaped_field}", "{owner}")'
    if info.kind == "integer":
        if info.enum_ints is not None:
            allowed = ", ".join(str(item) for item in info.enum_ints)
            return (
                f'_readIntEnum({value}, const <int>{{{allowed}}}, '
                f'"{escaped_field}", "{owner}")'
            )
        return f'_readInt({value}, "{escaped_field}", "{owner}")'
    if info.kind == "number":
        return f'_readDouble({value}, "{escaped_field}", "{owner}")'
    if info.kind == "boolean":
        return f'_readBool({value}, "{escaped_field}", "{owner}")'
    if info.kind == "object":
        return f'_readObject({value}, "{escaped_field}", "{owner}")'
    if info.kind == "list":
        item = info.item
        assert item is not None
        if item.kind == "class":
            parse = (
                f'(item) => {item.class_name}.fromJson('
                f'_readObject(item, "{escaped_field}[]", "{owner}"))'
            )
        else:
            parse = f'(item) => {_read_argument(item, "item", field + "[]", owner)}'
        return f'_readList({value}, "{escaped_field}", "{owner}", {parse})'
    raise SchemaError(f"{owner}.{field}: unsupported type kind {info.kind!r}")


def _to_json_expression(prop: Property, nullable: bool) -> str:
    """Return the Dart expression that writes one field to JSON."""
    name = prop.dart_name
    info = prop.info
    suffix = "!" if nullable else ""
    if info.kind == "bytes":
        return f"base64Encode({name}{suffix})"
    if info.kind == "class":
        return f"{name}{suffix}.toJson()"
    if info.kind == "list":
        item = info.item
        assert item is not None
        if item.kind == "class":
            return f"[for (final item in {name}{suffix}) item.toJson()]"
    return f"{name}{suffix}"


def render_class(
    documents: dict[str, Document], definition: Definition
) -> list[str]:
    """Render one generated data class."""
    properties, additional, description = build_class(documents, definition)
    implements = definition.schema.get("x-dart-implements", [])
    lines: list[str] = []

    lines.append(f"/// {description}" if description else f"/// Generated value of `{definition.key}`.")
    if implements:
        lines.append(
            f"final class {definition.class_name} "
            f"implements {', '.join(implements)} {{"
        )
    else:
        lines.append(f"final class {definition.class_name} {{")

    constructor: list[str] = []
    for prop in properties:
        if prop.constant is not None:
            constructor.append(f"    this.{prop.dart_name} = {json.dumps(prop.constant)},")
        elif prop.required:
            constructor.append(f"    required this.{prop.dart_name},")
        else:
            constructor.append(f"    this.{prop.dart_name},")
    if additional:
        constructor.append("    this.extraFields = const <String, Object?>{},",)

    lines.append(f"  /// Creates a [{definition.class_name}].")
    lines.append(f"  const {definition.class_name}({{")
    lines.extend(constructor)
    lines.append("  });")
    lines.append("")

    lines.append(f"  /// Parses a [{definition.class_name}] from decoded JSON.")
    lines.append("  ///")
    lines.append(
        "  /// Throws [FormatException] when a required field is missing or a "
        "value has the wrong type."
    )
    lines.append(
        f"  factory {definition.class_name}.fromJson(Map<String, Object?> json) {{"
    )
    lines.append(f"    return {definition.class_name}(")
    for prop in properties:
        value = f"json[{json.dumps(prop.wire_name)}]"
        read = _read_argument(
            prop.info, value, prop.wire_name, definition.class_name
        )
        if prop.constant is not None:
            if prop.info.kind == "string":
                read = (
                    f'_readConst({read}, {json.dumps(prop.constant)}, '
                    f'"{prop.wire_name}", "{definition.class_name}")'
                )
            else:
                read = (
                    f'_readIntConst({read}, {prop.constant}, '
                    f'"{prop.wire_name}", "{definition.class_name}")'
                )
        if not prop.required:
            read = f"{value} == null ? null : {read}"
        lines.append(f"      {prop.dart_name}: {read},")
    if additional:
        known = ", ".join(json.dumps(prop.wire_name) for prop in properties)
        lines.append(
            f"      extraFields: _extraFields(json, const <String>{{{known}}}),"
        )
    lines.append("    );")
    lines.append("  }")
    lines.append("")

    for prop in properties:
        if prop.description:
            lines.append(f"  /// {prop.description}")
        if "Packet" in implements and prop.dart_name in _PACKET_MEMBERS:
            lines.append("  @override")
        lines.append(f"  final {_dart_type(prop)} {prop.dart_name};")
        lines.append("")
    if additional:
        lines.append(
            "  /// Fields present in the JSON input but not declared by the schema."
        )
        lines.append("  /// Unknown fields are preserved and re-emitted (SPEC 4.1).")
        if "Packet" in implements:
            lines.append("  @override")
        lines.append("  final Map<String, Object?> extraFields;")
        lines.append("")

    lines.append("  /// Serializes the value to JSON.")
    lines.append("  Map<String, Object?> toJson() {")
    lines.append("    return <String, Object?>{")
    if additional:
        lines.append("      ...extraFields,")
    for prop in properties:
        nullable = prop.info.nullable or not prop.required
        value = _to_json_expression(prop, nullable)
        if nullable and prop.constant is None:
            lines.append(
                f"      if ({prop.dart_name} != null) "
                f"{json.dumps(prop.wire_name)}: {value},"
            )
        else:
            lines.append(f"      {json.dumps(prop.wire_name)}: {value},")
    lines.append("    };")
    lines.append("  }")
    lines.append("")

    copy_parameters: list[str] = []
    copy_arguments: list[str] = []
    for prop in properties:
        if prop.constant is not None:
            continue
        if prop.required:
            copy_parameters.append(f"    {prop.info.dart}? {prop.dart_name},")
            copy_arguments.append(
                f"      {prop.dart_name}: {prop.dart_name} ?? this.{prop.dart_name},"
            )
        else:
            copy_parameters.append(f"    Object? {prop.dart_name} = _unset,")
            copy_arguments.append(
                f"      {prop.dart_name}: identical({prop.dart_name}, _unset) "
                f"? this.{prop.dart_name} : {prop.dart_name} as {_dart_type(prop)},"
            )
    if additional:
        copy_parameters.append("    Object? extraFields = _unset,")
        copy_arguments.append(
            "      extraFields: identical(extraFields, _unset) "
            "? this.extraFields : extraFields as Map<String, Object?>,"
        )

    lines.append("  /// Returns a copy with the given fields replaced.")
    lines.append(f"  {definition.class_name} copyWith({{")
    lines.extend(copy_parameters)
    lines.append("  }) {")
    lines.append(f"    return {definition.class_name}(")
    lines.extend(copy_arguments)
    lines.append("    );")
    lines.append("  }")
    lines.append("}")
    lines.append("")
    return lines


def render_constants(definition: Definition) -> list[str]:
    """Render an enum definition as a constants class."""
    values = definition.schema.get("enum")
    if not isinstance(values, list) or not values or not all(
        isinstance(item, str) and item for item in values
    ):
        raise SchemaError(
            f"{definition.class_name}: x-dart-style constants needs a non-empty "
            "string enum"
        )
    description = definition.schema.get("description")
    lines: list[str] = [
        f"/// {description}" if description else f"/// Values of `{definition.key}`."
    ]
    lines.append(f"abstract final class {definition.class_name} {{")
    members: list[tuple[str, str]] = []
    used: set[str] = set()
    for value in values:
        member = _lower_camel_case(value)
        if member in used:
            raise SchemaError(
                f"{definition.class_name}: duplicate member name {member!r} "
                f"for value {value!r}"
            )
        used.add(member)
        members.append((member, value))
        lines.append(f"  /// `{value}`.")
        lines.append(f"  static const String {member} = {json.dumps(value)};")
        lines.append("")
    joined = ",\n".join(f"    {member}" for member, _ in members)
    lines.append("  /// All catalogued values.")
    lines.append("  static const Set<String> values = <String>{")
    lines.append(joined)
    lines.append("  };")
    lines.append("}")
    lines.append("")
    return lines


_HELPERS: dict[str, list[str]] = {
    "_readString": [
        "String _readString(Object? value, String field, String owner) {",
        "  if (value is String) return value;",
        "  throw FormatException('$owner.$field must be a string, got ${value.runtimeType}');",
        "}",
        "",
    ],
    "_readEnum": [
        "String _readEnum(",
        "  Object? value,",
        "  Set<String> allowed,",
        "  String field,",
        "  String owner,",
        ") {",
        "  final text = _readString(value, field, owner);",
        "  if (!allowed.contains(text)) {",
        "    throw FormatException('$owner.$field has unsupported value \"$text\"');",
        "  }",
        "  return text;",
        "}",
        "",
    ],
    "_readInt": [
        "int _readInt(Object? value, String field, String owner) {",
        "  if (value is int) return value;",
        "  if (value is double && value.isFinite && value == value.truncateToDouble()) {",
        "    return value.toInt();",
        "  }",
        "  throw FormatException('$owner.$field must be an integer, got ${value.runtimeType}');",
        "}",
        "",
    ],
    "_readIntEnum": [
        "int _readIntEnum(Object? value, Set<int> allowed, String field, String owner) {",
        "  final number = _readInt(value, field, owner);",
        "  if (!allowed.contains(number)) {",
        "    throw FormatException('$owner.$field has unsupported value $number');",
        "  }",
        "  return number;",
        "}",
        "",
    ],
    "_readDouble": [
        "double _readDouble(Object? value, String field, String owner) {",
        "  if (value is num) return value.toDouble();",
        "  throw FormatException('$owner.$field must be a number, got ${value.runtimeType}');",
        "}",
        "",
    ],
    "_readBool": [
        "bool _readBool(Object? value, String field, String owner) {",
        "  if (value is bool) return value;",
        "  throw FormatException('$owner.$field must be a boolean, got ${value.runtimeType}');",
        "}",
        "",
    ],
    "_readBytes": [
        "Uint8List _readBytes(Object? value, String field, String owner) {",
        "  if (value is! String) {",
        "    throw FormatException('$owner.$field must be a base64 string, got ${value.runtimeType}');",
        "  }",
        "  try {",
        "    return base64Decode(value);",
        "  } on FormatException {",
        "    throw FormatException('$owner.$field is not valid base64');",
        "  }",
        "}",
        "",
    ],
    "_readObject": [
        "Map<String, Object?> _readObject(Object? value, String field, String owner) {",
        "  if (value is! Map) {",
        "    throw FormatException('$owner.$field must be an object, got ${value.runtimeType}');",
        "  }",
        "  return <String, Object?>{",
        "    for (final entry in value.entries) '${entry.key}': entry.value,",
        "  };",
        "}",
        "",
    ],
    "_readList": [
        "List<T> _readList<T>(",
        "  Object? value,",
        "  String field,",
        "  String owner,",
        "  T Function(Object? item) parse,",
        ") {",
        "  if (value is! List) {",
        "    throw FormatException('$owner.$field must be a list, got ${value.runtimeType}');",
        "  }",
        "  return <T>[for (final item in value) parse(item)];",
        "}",
        "",
    ],
    "_readConst": [
        "String _readConst(Object? value, String expected, String field, String owner) {",
        "  final text = _readString(value, field, owner);",
        "  if (text != expected) {",
        "    throw FormatException('$owner.$field must be \"$expected\", got \"$text\"');",
        "  }",
        "  return text;",
        "}",
        "",
    ],
    "_readIntConst": [
        "int _readIntConst(Object? value, int expected, String field, String owner) {",
        "  final number = _readInt(value, field, owner);",
        "  if (number != expected) {",
        "    throw FormatException('$owner.$field must be $expected, got $number');",
        "  }",
        "  return number;",
        "}",
        "",
    ],
    "_extraFields": [
        "Map<String, Object?> _extraFields(",
        "  Map<String, Object?> json,",
        "  Set<String> known,",
        ") {",
        "  return <String, Object?>{",
        "    for (final entry in json.entries)",
        "      if (!known.contains(entry.key)) entry.key: entry.value,",
        "  };",
        "}",
        "",
    ],
}

_HELPER_ORDER = list(_HELPERS)

# Members of the hand-written Packet contract (lib/src/packet.dart) used to
# annotate generated overrides. Packet is the only interface schemas implement.
_PACKET_MEMBERS = frozenset(
    {"sid", "ttl", "epoch", "seq", "ts", "type", "kind", "src", "extraFields"}
)


def render(documents: dict[str, Document]) -> str:
    """Render the complete generated Dart library."""
    definitions = collect_definitions(documents)
    requirements: set[str] = set()
    needs_bytes = False
    needs_unset = False
    for definition in definitions:
        if definition.style == "constants":
            continue
        properties, additional, _ = build_class(documents, definition)
        if additional:
            requirements.add("_extraFields")
        needs_unset = needs_unset or any(
            prop.constant is None for prop in properties
        )
        for prop in properties:
            _requirements(prop.info, requirements)
            if prop.constant is not None:
                if prop.info.kind == "string":
                    requirements.update({"_readConst", "_readString"})
                else:
                    requirements.update({"_readIntConst", "_readInt"})
            if "Uint8List" in _dart_type(prop):
                needs_bytes = True

    imports: list[str] = []
    if needs_bytes:
        imports.extend(["import 'dart:convert';", "import 'dart:typed_data';"])
    needs_packet = any(
        definition.style == "class" and definition.schema.get("x-dart-implements")
        for definition in definitions
    )
    if needs_packet:
        if imports:
            imports.append("")
        imports.append("import '../packet.dart';")

    lines: list[str] = [
        "// GENERATED CODE - DO NOT MODIFY BY HAND.",
        "//",
        "// Generated from schema/*.schema.json by tool/gen_schema.py.",
        "// Reproduce with: python3 tool/gen_schema.py",
        "//",
        "// The schemas are the source of truth (SPEC 4.5, acceptance A-15).",
        "// Unknown fields are preserved in `extraFields` and re-emitted.",
        "// ignore_for_file: use_null_aware_elements",
        "",
    ]
    lines.extend(imports)
    lines.append("")
    if needs_unset:
        lines.append("const Object _unset = Object();")
        lines.append("")
    for helper in _HELPER_ORDER:
        if helper in requirements:
            lines.extend(_HELPERS[helper])
    for definition in definitions:
        if definition.style == "constants":
            lines.extend(render_constants(definition))
        else:
            lines.extend(render_class(documents, definition))
    return "\n".join(lines).rstrip() + "\n"


def format_dart(text: str) -> str:
    """Format rendered Dart with `dart format`; fail explicitly without Dart."""
    executable = shutil.which("dart")
    if executable is None:
        raise SchemaError(
            "`dart` was not found on PATH; the generated source is formatted "
            "with `dart format` (install the Flutter SDK first)"
        )
    process = subprocess.run(
        [executable, "format", "--output=show"],
        input=text.encode("utf-8"),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if process.returncode != 0:
        message = process.stderr.decode("utf-8", "replace").strip()
        raise SchemaError(f"`dart format` failed: {message}")
    return process.stdout.decode("utf-8")


def write_output(text: str, check: bool) -> int:
    """Write the generated file, or verify it is current."""
    encoded = text.encode("utf-8")
    try:
        current = OUTPUT_PATH.read_bytes()
    except FileNotFoundError:
        current = None
    relative = OUTPUT_PATH.relative_to(PROJECT_ROOT)
    if check:
        if current != encoded:
            print(
                f"aiui: {relative} is stale; run `python3 tool/gen_schema.py`",
                file=sys.stderr,
            )
            return 1
        print(f"aiui: {relative} is up to date")
        return 0
    if current == encoded:
        print(f"aiui: {relative} unchanged")
        return 0
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(
        dir=OUTPUT_PATH.parent, prefix=f".{OUTPUT_PATH.name}.", suffix=".tmp"
    )
    temporary = Path(temporary_name)
    try:
        with open(descriptor, "wb") as handle:
            handle.write(encoded)
        temporary.replace(OUTPUT_PATH)
    finally:
        temporary.unlink(missing_ok=True)
    print(f"aiui: generated {relative}")
    return 0


def main(argv: list[str] | None = None) -> int:
    """Generate the Dart packet classes and return a process exit code."""
    parser = argparse.ArgumentParser(
        prog="tool/gen_schema.py",
        description=(
            "Generate aiui Dart packet classes from schema/*.schema.json "
            "(SPEC 4.5)."
        ),
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="verify that the generated file is current instead of rewriting it",
    )
    arguments = parser.parse_args(argv)
    try:
        documents = load_documents()
        text = format_dart(render(documents))
    except SchemaError as error:
        print(f"aiui: schema error: {error}", file=sys.stderr)
        return 1
    return write_output(text, arguments.check)


if __name__ == "__main__":
    sys.exit(main())
