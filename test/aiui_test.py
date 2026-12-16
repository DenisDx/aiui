"""Regression tests for tool/aiui.py build-time assembly (stdlib unittest).

Run with::

    python3 test/aiui_test.py
"""

from __future__ import annotations

import contextlib
import importlib.util
import io
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "aiui_tool", ROOT / "tool" / "aiui.py"
)
assert SPEC is not None and SPEC.loader is not None
aiui = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = aiui
SPEC.loader.exec_module(aiui)

BASE_PUBSPEC = """name: app
dependencies:
  flutter:
    sdk: flutter
  # aiui:plugin-dependencies
"""


def _write_plugin(
    root: Path,
    folder: str,
    *,
    plugin_id: str | None = None,
    package: str | None = None,
    requires: tuple[str, ...] = (),
    api_version: int = 1,
    entrypoint: str = "plugin.dart",
    factory: str = "createPlugin",
    manifest_extra: str = "",
    create_entrypoint: bool = True,
) -> Path:
    """Create one fixture plugin project under ``root/plugins/<folder>``."""
    directory = root / "plugins" / folder
    (directory / "lib").mkdir(parents=True, exist_ok=True)
    requires_text = "[" + ", ".join(requires) + "]"
    (directory / "plugin.yaml").write_text(
        "\n".join(
            [
                f"id: {plugin_id or folder}",
                f"api_version: {api_version}",
                f"entrypoint: {entrypoint}",
                f"factory: {factory}",
                f"requires: {requires_text}",
                manifest_extra,
            ]
        ),
        encoding="utf-8",
    )
    (directory / "pubspec.yaml").write_text(
        f"name: {package or folder}\n", encoding="utf-8"
    )
    if create_entrypoint:
        entrypoint_path = Path(entrypoint)
        target = directory / "lib" / entrypoint_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(
            f"AiuiPlugin {factory}() => throw UnimplementedError();\n",
            encoding="utf-8",
        )
    return directory


class OrderingTests(unittest.TestCase):
    """Topological and alphabetical plugin order (PLG-01)."""

    def test_requires_then_alphabetical(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "zeta", plugin_id="z", requires=("a",))
            _write_plugin(root, "bravo", plugin_id="b")
            _write_plugin(root, "alpha", plugin_id="a")

            ordered = aiui.discover_plugins(root)

            self.assertEqual([plugin.id for plugin in ordered], ["a", "b", "z"])

    def test_generated_calls_follow_the_order(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "zeta", plugin_id="z", requires=("a",))
            _write_plugin(root, "bravo", plugin_id="b")
            _write_plugin(root, "alpha", plugin_id="a")

            ordered = aiui.discover_plugins(root)
            generated = aiui.render_plugins_dart(ordered)

            self.assertLess(
                generated.index("plugin_0.createPlugin()"),
                generated.index("plugin_1.createPlugin()"),
            )
            self.assertEqual(
                generated.count("createPlugin()"),
                3,
            )
            for index, plugin in enumerate(ordered):
                self.assertIn(
                    f"import 'package:{plugin.package}/plugin.dart' as "
                    f"plugin_{index};",
                    generated,
                )


class IgnoredPluginsTests(unittest.TestCase):
    """Locally disabled plugins via ``plugins/.aiuiignore``."""

    def _write_ignore(self, root: Path, text: str) -> None:
        (root / "plugins").mkdir(parents=True, exist_ok=True)
        (root / "plugins" / ".aiuiignore").write_text(text, encoding="utf-8")

    def test_ignored_plugin_is_dropped_before_ordering(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "keep", plugin_id="keep")
            _write_plugin(root, "drop", plugin_id="drop")
            self._write_ignore(root, "drop\n")

            stderr = io.StringIO()
            with contextlib.redirect_stderr(stderr):
                ordered = aiui.discover_plugins(root)

            self.assertEqual([plugin.id for plugin in ordered], ["keep"])
            self.assertIn("ignoring plugin(s)", stderr.getvalue())
            self.assertIn("drop", stderr.getvalue())

    def test_comments_blank_lines_and_whitespace_are_ignored(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "keep", plugin_id="keep")
            _write_plugin(root, "drop", plugin_id="drop")
            self._write_ignore(
                root,
                "# locally disabled\n\n\t drop \t# inline comment\n\n",
            )

            ordered = aiui.discover_plugins(root)

            self.assertEqual([plugin.id for plugin in ordered], ["keep"])

    def test_missing_ignore_file_is_a_no_op(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a")
            _write_plugin(root, "b", plugin_id="b")

            ordered = aiui.discover_plugins(root)

            self.assertEqual([plugin.id for plugin in ordered], ["a", "b"])

    def test_unknown_ignored_id_is_a_no_op(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a")
            _write_plugin(root, "b", plugin_id="b")
            self._write_ignore(root, "not_installed\n")

            ordered = aiui.discover_plugins(root)

            self.assertEqual([plugin.id for plugin in ordered], ["a", "b"])

    def test_requiring_a_disabled_plugin_fails_as_unknown(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a", requires=("b",))
            _write_plugin(root, "b", plugin_id="b")
            self._write_ignore(root, "b\n")

            with self.assertRaisesRegex(aiui.AssemblyError, "unknown plugin"):
                aiui.discover_plugins(root)


class ValidationTests(unittest.TestCase):
    """Manifest conflicts and unsupported input fail explicitly."""

    def test_duplicate_ids_are_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "one", plugin_id="same", package="pkg_one")
            _write_plugin(root, "two", plugin_id="same", package="pkg_two")

            with self.assertRaisesRegex(aiui.AssemblyError, "duplicate plugin id"):
                aiui.discover_plugins(root)

    def test_duplicate_package_names_are_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "one", plugin_id="one", package="same_pkg")
            _write_plugin(root, "two", plugin_id="two", package="same_pkg")

            with self.assertRaisesRegex(
                aiui.AssemblyError, "duplicate plugin package"
            ):
                aiui.discover_plugins(root)

    def test_cycles_are_rejected_with_the_members(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a", requires=("b",))
            _write_plugin(root, "b", plugin_id="b", requires=("a",))

            with self.assertRaisesRegex(aiui.AssemblyError, "cycle among: a, b"):
                aiui.discover_plugins(root)

    def test_unknown_requirement_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a", requires=("missing",))

            with self.assertRaisesRegex(aiui.AssemblyError, "unknown plugin"):
                aiui.discover_plugins(root)

    def test_api_version_mismatch_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a", api_version=2)

            with self.assertRaisesRegex(aiui.AssemblyError, "api_version"):
                aiui.discover_plugins(root)

    def test_api_version_must_be_an_integer(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            directory = _write_plugin(root, "a", plugin_id="a")
            manifest = directory / "plugin.yaml"
            manifest.write_text(
                manifest.read_text(encoding="utf-8").replace(
                    "api_version: 1", "api_version: true"
                ),
                encoding="utf-8",
            )

            with self.assertRaisesRegex(aiui.AssemblyError, "api_version"):
                aiui.discover_plugins(root)

    def test_unknown_manifest_key_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a", manifest_extra="surprise: 1")

            with self.assertRaisesRegex(aiui.AssemblyError, "unknown manifest key"):
                aiui.discover_plugins(root)

    def test_missing_manifest_key_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            directory = _write_plugin(root, "a", plugin_id="a")
            manifest = directory / "plugin.yaml"
            manifest.write_text(
                manifest.read_text(encoding="utf-8").replace(
                    "factory: createPlugin\n", ""
                ),
                encoding="utf-8",
            )

            with self.assertRaisesRegex(aiui.AssemblyError, "missing manifest key"):
                aiui.discover_plugins(root)

    def test_nested_yaml_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            directory = _write_plugin(root, "a", plugin_id="a")
            manifest = directory / "plugin.yaml"
            manifest.write_text(
                manifest.read_text(encoding="utf-8")
                + "nested:\n  key: value\n",
                encoding="utf-8",
            )

            with self.assertRaisesRegex(aiui.AssemblyError, "nested mappings"):
                aiui.discover_plugins(root)

    def test_entrypoint_must_be_a_dart_file(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "a", plugin_id="a", entrypoint="plugin")

            with self.assertRaisesRegex(aiui.AssemblyError, "ending in '.dart'"):
                aiui.discover_plugins(root)

    def test_entrypoint_must_exist_under_lib(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(
                root,
                "a",
                plugin_id="a",
                entrypoint="missing.dart",
                create_entrypoint=False,
            )

            with self.assertRaisesRegex(aiui.AssemblyError, "does not exist"):
                aiui.discover_plugins(root)

    def test_entrypoint_traversal_with_backslashes_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "lib").mkdir()
            with self.assertRaisesRegex(aiui.AssemblyError, "forbidden character|separators"):
                aiui.validate_entrypoint(
                    folder / "plugin.yaml", folder, "..\\outside.dart"
                )

    def test_entrypoint_traversal_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "lib").mkdir()
            for entrypoint in (
                "../outside.dart",
                "a/../../outside.dart",
                "..%2foutside.dart",
            ):
                with self.subTest(entrypoint=entrypoint):
                    with self.assertRaises(aiui.AssemblyError):
                        aiui.validate_entrypoint(
                            folder / "plugin.yaml", folder, entrypoint
                        )

    def test_entrypoint_uri_and_string_metacharacters_are_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "lib").mkdir()
            for entrypoint in (
                "pl'ugin.dart",
                'pl"ugin.dart',
                "plugin?.dart",
                "plugin#fragment.dart",
                "plugin%20name.dart",
                "pl$ugin.dart",
                "plugin name.dart",
                "plugin\nname.dart",
                "plugin\x00.dart",
            ):
                with self.subTest(entrypoint=entrypoint):
                    with self.assertRaisesRegex(
                        aiui.AssemblyError, "forbidden character|separators"
                    ):
                        aiui.validate_entrypoint(
                            folder / "plugin.yaml", folder, entrypoint
                        )

    def test_entrypoint_dollar_interpolation_is_rejected(self) -> None:
        # The generated import is a single-quoted Dart string, so '$' would
        # interpolate instead of naming the file (N3-01).
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "lib").mkdir()
            with self.assertRaisesRegex(aiui.AssemblyError, "forbidden character"):
                aiui.validate_entrypoint(
                    folder / "plugin.yaml", folder, "pl$ugin.dart"
                )

    def test_entrypoint_is_normalized_to_posix(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            directory = _write_plugin(root, "a", plugin_id="a")
            manifest = directory / "plugin.yaml"
            manifest.write_text(
                manifest.read_text(encoding="utf-8").replace(
                    "entrypoint: plugin.dart", "entrypoint: ./sub/../plugin.dart"
                ),
                encoding="utf-8",
            )

            plugin = aiui.discover_plugins(root)[0]

            self.assertEqual(plugin.entrypoint, "plugin.dart")

    def test_reserved_factory_names_are_rejected(self) -> None:
        for factory in ("class", "null", "void", "await", "Function", "_"):
            with self.subTest(factory=factory):
                with tempfile.TemporaryDirectory() as temporary:
                    root = Path(temporary)
                    _write_plugin(root, "a", plugin_id="a", factory=factory)
                    with self.assertRaisesRegex(aiui.AssemblyError, "factory"):
                        aiui.discover_plugins(root)

    def test_private_factory_names_are_rejected(self) -> None:
        # A function name starting with '_' is library-private and cannot be
        # called from the generated import (N3-01).
        for factory in ("_create", "_plugin", "__factory"):
            with self.subTest(factory=factory):
                with tempfile.TemporaryDirectory() as temporary:
                    root = Path(temporary)
                    _write_plugin(root, "a", plugin_id="a", factory=factory)
                    with self.assertRaisesRegex(aiui.AssemblyError, "factory"):
                        aiui.discover_plugins(root)


class GenerationTests(unittest.TestCase):
    """Deterministic output and the documented generation shape."""

    def test_generation_is_byte_identical_twice(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "zeta", plugin_id="z", requires=("b",))
            _write_plugin(root, "bravo", plugin_id="b")
            _write_plugin(root, "alpha", plugin_id="a")

            first = aiui.discover_plugins(root)
            second = aiui.discover_plugins(root)

            self.assertEqual(
                aiui.render_plugins_dart(first),
                aiui.render_plugins_dart(second),
            )
            self.assertEqual(
                aiui.render_pubspec(BASE_PUBSPEC, first, root),
                aiui.render_pubspec(BASE_PUBSPEC, second, root),
            )

    def test_pubspec_dependencies_are_inserted_at_the_marker(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "bravo", plugin_id="b")
            _write_plugin(root, "alpha", plugin_id="a")

            ordered = aiui.discover_plugins(root)
            rendered = aiui.render_pubspec(BASE_PUBSPEC, ordered, root)

            self.assertIn(
                "  bravo:\n    path: plugins/bravo\n", rendered
            )
            self.assertLess(
                rendered.index("  alpha:\n"),
                rendered.index("  bravo:\n"),
            )
            self.assertEqual(rendered.count("# aiui:plugin-dependencies"), 0)
            self.assertIn("GENERATED FILE - DO NOT EDIT", rendered)

    def test_empty_plugin_list_generates_a_valid_shell(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)

            ordered = aiui.discover_plugins(root)
            self.assertEqual(ordered, [])

            generated = aiui.render_plugins_dart(ordered)
            self.assertIn(
                "const List<String> generatedPluginIds = <String>[];",
                generated,
            )
            self.assertIn(
                "List<AiuiPlugin> createGeneratedPlugins() => <AiuiPlugin>[];",
                generated,
            )
            self.assertNotIn("aiuiRegisterPlugin", generated)
            self.assertIn("void registerGeneratedPlugins(AiuiRegistry registry)", generated)

    def test_registration_function_takes_the_registry(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "alpha", plugin_id="a")

            generated = aiui.render_plugins_dart(aiui.discover_plugins(root))

            self.assertIn(
                "void registerGeneratedPlugins(AiuiRegistry registry)",
                generated,
            )
            self.assertIn("aiuiRegisterPlugin(registry, plugin);", generated)

    def test_generated_registration_checks_the_manifest_id(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _write_plugin(root, "alpha", plugin_id="alpha")

            generated = aiui.render_plugins_dart(aiui.discover_plugins(root))

            self.assertIn("aiuiExpectPluginId(", generated)
            self.assertIn("expectedId: 'alpha'", generated)
            self.assertIn("source: 'package:alpha/plugin.dart'", generated)


def _write_compilable_plugin(
    root: Path,
    folder: str,
    *,
    plugin_id: str,
    sdk_path: Path,
    instance_id: str | None = None,
) -> None:
    """Create a plugin whose factory returns a real ``AiuiPlugin``."""
    directory = root / "plugins" / folder
    (directory / "lib").mkdir(parents=True, exist_ok=True)
    (directory / "plugin.yaml").write_text(
        "\n".join(
            [
                f"id: {plugin_id}",
                "api_version: 1",
                "entrypoint: plugin.dart",
                "factory: createPlugin",
                "requires: []",
            ]
        )
        + "\n",
        encoding="utf-8",
    )
    (directory / "pubspec.yaml").write_text(
        "\n".join(
            [
                f"name: {folder}",
                "environment:",
                "  sdk: ^3.14.0",
                "dependencies:",
                "  aiui_sdk:",
                f"    path: {sdk_path}",
            ]
        )
        + "\n",
        encoding="utf-8",
    )
    effective_id = instance_id or plugin_id
    (directory / "lib" / "plugin.dart").write_text(
        "\n".join(
            [
                "import 'package:aiui_sdk/aiui_sdk.dart';",
                "",
                "class ProbePlugin implements AiuiPlugin {",
                f"  @override String get id => '{effective_id}';",
                "  @override void register(AiuiRegistry registry) {}",
                "  @override Future<void> start(AiuiContext context) async {}",
                "  @override Future<void> dispose() async {}",
                "}",
                "",
                "AiuiPlugin createPlugin() => ProbePlugin();",
            ]
        )
        + "\n",
        encoding="utf-8",
    )


class CompiledAssemblyTests(unittest.TestCase):
    """The generated two-plugin assembly compiles and validates manifest ids."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.dart = shutil.which("dart")
        if cls.dart is None:
            raise unittest.SkipTest("dart is not on PATH")

    def _write_assembly(
        self,
        root: Path,
        *,
        mismatch: bool = False,
    ) -> None:
        sdk_path = ROOT / "packages" / "aiui_sdk"
        _write_compilable_plugin(
            root,
            "alpha",
            plugin_id="alpha",
            sdk_path=sdk_path,
            instance_id="beta" if mismatch else None,
        )
        _write_compilable_plugin(
            root,
            "beta",
            plugin_id="beta",
            sdk_path=sdk_path,
        )
        ordered = aiui.discover_plugins(root)
        base = "\n".join(
            [
                "name: assembly_probe",
                "environment:",
                "  sdk: ^3.14.0",
                "dependencies:",
                "  aiui_sdk:",
                f"    path: {sdk_path}",
                "  # aiui:plugin-dependencies",
                "",
            ]
        )
        (root / "pubspec.base.yaml").write_text(base, encoding="utf-8")
        (root / "pubspec.yaml").write_text(
            aiui.render_pubspec(base, ordered, root), encoding="utf-8"
        )
        generated = root / "lib" / "generated" / "plugins.g.dart"
        generated.parent.mkdir(parents=True, exist_ok=True)
        generated.write_text(aiui.render_plugins_dart(ordered), encoding="utf-8")
        (root / "bin").mkdir(exist_ok=True)
        (root / "bin" / "main.dart").write_text(
            "\n".join(
                [
                    "import 'package:assembly_probe/generated/plugins.g.dart';",
                    "",
                    "void main() {",
                    "  createGeneratedPlugins();",
                    "}",
                ]
            )
            + "\n",
            encoding="utf-8",
        )

    def test_two_plugin_assembly_passes_dart_analyze(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self._write_assembly(root)
            get = subprocess.run(
                [self.dart, "pub", "get", "--offline"],
                cwd=root,
                capture_output=True,
                text=True,
            )
            self.assertEqual(get.returncode, 0, get.stdout + get.stderr)
            analyze = subprocess.run(
                [self.dart, "analyze", "--no-fatal-warnings"],
                cwd=root,
                capture_output=True,
                text=True,
            )
            self.assertEqual(analyze.returncode, 0, analyze.stdout + analyze.stderr)

    def test_manifest_id_mismatch_fails_at_startup(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self._write_assembly(root, mismatch=True)
            get = subprocess.run(
                [self.dart, "pub", "get", "--offline"],
                cwd=root,
                capture_output=True,
                text=True,
            )
            self.assertEqual(get.returncode, 0, get.stdout + get.stderr)
            run = subprocess.run(
                [self.dart, "run", "bin/main.dart"],
                cwd=root,
                capture_output=True,
                text=True,
            )
            output = run.stdout + run.stderr
            self.assertNotEqual(run.returncode, 0, output)
            self.assertIn("generated plugin id mismatch", output)
            self.assertIn('"alpha"', output)
            self.assertIn('"beta"', output)


if __name__ == "__main__":
    unittest.main()
