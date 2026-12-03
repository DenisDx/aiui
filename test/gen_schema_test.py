"""Regression tests for tool/gen_schema.py (stdlib unittest, no dependencies).

Run with::

    python3 test/gen_schema_test.py
"""

from __future__ import annotations

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "gen_schema", ROOT / "tool" / "gen_schema.py"
)
assert SPEC is not None and SPEC.loader is not None
gen = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = gen
SPEC.loader.exec_module(gen)


def _document(definitions: dict[str, object]) -> dict[str, gen.Document]:
    """Build an in-memory document set for one schema file."""
    data = {
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "title": "test",
        "$defs": definitions,
    }
    return {"test.schema.json": gen.Document(name="test.schema.json", data=data)}


class DartLiteralTests(unittest.TestCase):
    """String, doc-comment and identifier rendering."""

    def test_dart_string_escapes_interpolation_quotes_and_newlines(self) -> None:
        self.assertEqual(
            gen._dart_string('a$b"c\nd\\e'),
            '"a\\$b\\"c\\nd\\\\e"',
        )
        self.assertEqual(gen._dart_string("a\u2028b"), '"a\\u2028b"')

    def test_doc_lines_split_and_prefix_every_line(self) -> None:
        self.assertEqual(
            gen._doc_lines("first\nsecond"),
            ["/// first", "/// second"],
        )
        self.assertEqual(
            gen._doc_lines("first\n\nsecond"),
            ["/// first", "///", "/// second"],
        )
        self.assertEqual(gen._doc_lines(None), [])
        self.assertEqual(gen._doc_lines(None, "fallback"), ["/// fallback"])
        self.assertEqual(
            gen._doc_lines("a\u2028b"), ["/// a", "/// b"]
        )

    def test_reserved_words_are_completed_and_suffixed(self) -> None:
        for word in ("as", "abstract", "await", "dynamic", "export", "never"):
            self.assertIn(word, gen._DART_RESERVED, word)
            self.assertEqual(gen._lower_camel_case(word), f"{word}Value")
        self.assertEqual(gen._lower_camel_case("turn_id"), "turnId")

    def test_description_newlines_never_break_the_comment(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "description": 'cost $5 "quoted"\nsecond line',
                    "additionalProperties": True,
                    "required": ["message"],
                    "properties": {
                        "message": {
                            "type": "string",
                            "description": "a$b",
                        }
                    },
                }
            }
        )
        text = gen.render(documents)
        for line in text.splitlines():
            if "cost" in line or "second line" in line:
                self.assertTrue(line.startswith("/// "), line)
        self.assertIn('/// cost $5 "quoted"', text)
        self.assertIn("/// second line", text)

    def test_literal_values_escape_dollar_quotes_and_newlines(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "required": ["fixed"],
                    "properties": {
                        "fixed": {
                            "type": "string",
                            "const": 'a$b"c\nd',
                        }
                    },
                }
            }
        )
        text = gen.render(documents)
        self.assertIn('this.fixed = "a\\$b\\"c\\nd"', text)
        self.assertIn('if (fixed != "a\\$b\\"c\\nd") {', text)
        self.assertIn("packet.validate();", text)
        self.assertNotIn("_readConst", text)


class SchemaValidationTests(unittest.TestCase):
    """The generator must fail explicitly on unsupported or malformed input."""

    def test_unsupported_assertion_keyword_is_rejected(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {"name": {"type": "string", "minLength": 1}},
                }
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "minLength"):
            gen.render(documents)

    def test_unknown_root_keyword_is_rejected(self) -> None:
        with self.assertRaisesRegex(gen.SchemaError, "oneOf"):
            gen._check_keywords({"oneOf": []}, "root")

    def test_additional_properties_must_be_boolean(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": "true",
                    "properties": {"name": {"type": "string"}},
                }
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "additionalProperties"):
            gen.render(documents)

    def test_malformed_x_dart_class_is_rejected(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "x-dart-class": "not a class",
                    "properties": {"name": {"type": "string"}},
                }
            }
        )
        with self.assertRaises(gen.SchemaError):
            gen.render(documents)

    def test_unknown_x_dart_style_is_rejected(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "x-dart-style": "weird",
                    "properties": {"name": {"type": "string"}},
                }
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "x-dart-style"):
            gen.render(documents)

    def test_malformed_checks_are_rejected(self) -> None:
        malformed = [
            [{"rule": "unknown"}],
            [{"rule": "presence", "field": "missing"}],
            [
                {
                    "rule": "equal",
                    "left": "name",
                    "right": "bad..path",
                }
            ],
            [{"rule": "equals", "field": "name"}],
        ]
        for checks in malformed:
            documents = _document(
                {
                    "thing": {
                        "type": "object",
                        "additionalProperties": True,
                        "properties": {"name": {"type": "string"}},
                        "x-checks": checks,
                    }
                }
            )
            with self.assertRaises(gen.SchemaError, msg=repr(checks)):
                gen.render(documents)

    def test_old_dart_checks_keyword_is_rejected(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {"name": {"type": "string"}},
                    "x-dart-checks": [{"rule": "presence", "field": "name"}],
                }
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "x-dart-checks"):
            gen.render(documents)

    def test_checks_are_only_allowed_on_definitions(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "name": {
                            "type": "string",
                            "x-checks": [{"rule": "presence", "field": "name"}],
                        }
                    },
                }
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "x-checks"):
            gen.render(documents)

    def test_reserved_property_names_are_suffixed(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "as": {"type": "string"},
                        "abstract": {"type": "integer"},
                    },
                }
            }
        )
        text = gen.render(documents)
        self.assertIn("asValue", text)
        self.assertIn("abstractValue", text)

    def test_render_is_deterministic(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "required": ["name"],
                    "properties": {
                        "name": {"type": "string", "description": "a name"}
                    },
                }
            }
        )
        self.assertEqual(gen.render(documents), gen.render(documents))

    def test_valid_checks_render_guards(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "required": ["kind"],
                    "properties": {
                        "kind": {"type": "string"},
                        "stream_id": {"type": "string"},
                    },
                    "x-checks": [
                        {
                            "rule": "presence",
                            "field": "stream_id",
                            "when": {"field": "kind", "in": ["data"]},
                        }
                    ],
                }
            }
        )
        text = gen.render(documents)
        self.assertIn("packet.streamId == null", text)
        self.assertIn("FormatException", text)

    def test_checks_map_wire_names_to_dart_members(self) -> None:
        documents = _document(
            {
                "outer": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "stream_id": {"type": "string"},
                        "descriptor": {"$ref": "#/$defs/inner"},
                    },
                    "x-checks": [
                        {
                            "rule": "equal",
                            "left": "stream_id",
                            "right": "descriptor.stream_id",
                        }
                    ],
                },
                "inner": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {"stream_id": {"type": "string"}},
                },
            }
        )
        text = gen.render(documents)
        self.assertIn(
            "packet.streamId != null && packet.descriptor?.streamId != null",
            text,
        )

    def test_unknown_nested_check_member_is_rejected(self) -> None:
        documents = _document(
            {
                "outer": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "stream_id": {"type": "string"},
                        "descriptor": {"$ref": "#/$defs/inner"},
                    },
                    "x-checks": [
                        {
                            "rule": "equal",
                            "left": "stream_id",
                            "right": "descriptor.missing",
                        }
                    ],
                },
                "inner": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {"stream_id": {"type": "string"}},
                },
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "missing"):
            gen.render(documents)

    def test_nested_path_must_descend_into_an_object_field(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "kind": {"type": "string"},
                    },
                    "x-checks": [
                        {
                            "rule": "presence",
                            "field": "kind.member",
                            "when": {"field": "kind", "equals": "start"},
                        }
                    ],
                }
            }
        )
        with self.assertRaisesRegex(gen.SchemaError, "cannot descend"):
            gen.render(documents)

    def test_validate_enforces_constants_and_enums_for_programmatic_values(
        self,
    ) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "required": ["type", "kind"],
                    "properties": {
                        "type": {"type": "string", "const": "thing"},
                        "kind": {"type": "string", "enum": ["a", "b"]},
                    },
                }
            }
        )
        text = gen.render(documents)
        self.assertIn("void validate() {", text)
        self.assertIn("packet.validate();", text)
        self.assertIn('if (type != "thing") {', text)
        self.assertIn('const <String>{"a", "b"}.contains(kind)', text)

    def test_exactly_one_renders_a_non_null_count_guard(self) -> None:
        documents = _document(
            {
                "attachment": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "uri": {"type": "string"},
                        "data": {"type": "string", "format": "byte"},
                    },
                    "x-checks": [
                        {
                            "rule": "exactlyOne",
                            "fields": ["uri", "data"],
                            "message": "exactly one of uri and data is required",
                        }
                    ],
                }
            }
        )
        text = gen.render(documents)
        self.assertIn(
            "if (((packet.uri != null ? 1 : 0) + "
            "(packet.data != null ? 1 : 0)) != 1) {",
            text,
        )
        self.assertIn("exactly one of uri and data is required", text)

    def test_minimum_renders_a_null_aware_lower_bound(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {"revision": {"type": "integer"}},
                    "x-checks": [
                        {
                            "rule": "minimum",
                            "field": "revision",
                            "value": 0,
                            "message": "revision must not be negative",
                        }
                    ],
                }
            }
        )
        text = gen.render(documents)
        self.assertIn(
            "if (packet.revision != null && packet.revision! < 0) {",
            text,
        )
        self.assertIn("revision must not be negative", text)

    def test_checks_propagate_through_allof_to_composed_classes(self) -> None:
        documents = {
            "base.schema.json": gen.Document(
                name="base.schema.json",
                data={
                    "$defs": {
                        "base": {
                            "type": "object",
                            "additionalProperties": True,
                            "required": ["ttl"],
                            "properties": {"ttl": {"type": "integer"}},
                            "x-checks": [
                                {
                                    "rule": "minimum",
                                    "field": "ttl",
                                    "value": 0,
                                    "message": "ttl must not be negative",
                                }
                            ],
                        }
                    }
                },
            ),
            "packet.schema.json": gen.Document(
                name="packet.schema.json",
                data={
                    "$defs": {
                        "packet": {
                            "type": "object",
                            "additionalProperties": True,
                            "allOf": [
                                {"$ref": "base.schema.json#/$defs/base"}
                            ],
                            "properties": {"kind": {"type": "string"}},
                        }
                    }
                },
            ),
        }
        text = gen.render(documents)
        self.assertIn("final class Packet {", text)
        self.assertGreaterEqual(
            text.count("if (packet.ttl < 0) {"),
            2,  # Base and Packet both inherit the rule.
        )

    def test_malformed_new_rule_kinds_are_rejected(self) -> None:
        malformed = [
            [
                {
                    "rule": "exactlyOne",
                    "fields": ["uri"],
                }
            ],
            [
                {
                    "rule": "minimum",
                    "field": "name",
                    "value": 0,
                }
            ],
            [{"rule": "minimum", "field": "size"}],
        ]
        for checks in malformed:
            documents = _document(
                {
                    "thing": {
                        "type": "object",
                        "additionalProperties": True,
                        "properties": {
                            "name": {"type": "string"},
                            "uri": {"type": "string"},
                            "size": {"type": "integer"},
                        },
                        "x-checks": checks,
                    }
                }
            )
            with self.assertRaises(gen.SchemaError, msg=repr(checks)):
                gen.render(documents)

    def test_presence_never_hides_a_non_null_value(self) -> None:
        documents = _document(
            {
                "thing": {
                    "type": "object",
                    "additionalProperties": True,
                    "properties": {
                        "turn_id": {"type": ["string", "null"]},
                    },
                }
            }
        )
        text = gen.render(documents)
        self.assertIn(
            'if (turnId != null || (turnIdPresent ?? false)) "turn_id": turnId,',
            text,
        )
        self.assertIn("never hides a non-null value", text)
        self.assertIn("Canonical states:", text)


class CheckModeTests(unittest.TestCase):
    """--check must detect a stale generated file and accept a current one."""

    def test_write_output_check_mode(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            output = root / "packets.g.dart"
            output.write_text("stale\n", encoding="utf-8")
            with (
                mock.patch.object(gen, "OUTPUT_PATH", output),
                mock.patch.object(gen, "PROJECT_ROOT", root),
            ):
                self.assertEqual(gen.write_output("fresh\n", check=True), 1)
                self.assertEqual(gen.write_output("fresh\n", check=False), 0)
                self.assertEqual(output.read_text(encoding="utf-8"), "fresh\n")
                self.assertEqual(gen.write_output("fresh\n", check=True), 0)


if __name__ == "__main__":
    unittest.main()
