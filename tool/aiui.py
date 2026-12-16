#!/usr/bin/env python3
"""aiui build-time assembly tool (SPEC 11.2, 17.3).

The aiui repository does not keep a hand-written `pubspec.yaml` or a
hand-written plugin list. This tool discovers the plugin projects under
`plugins/`, validates their manifests, generates the root `pubspec.yaml` from
`pubspec.base.yaml` and `lib/generated/plugins.g.dart`, and resolves the
packages with `flutter pub get`.

Commands:

    python tool/aiui.py sync        generate the assembly and run pub get
    python tool/aiui.py run -d chrome
    python tool/aiui.py build web

`run` and `build` synchronise first and then pass their arguments verbatim to
the corresponding Flutter command.

Only the standard library is used. YAML is read with the small manifest subset
documented by `parse_simple_yaml`; anything outside that subset is rejected
with a clear error rather than guessed at.
"""

from __future__ import annotations

import argparse
import json
import posixpath
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent

# This exact line in pubspec.base.yaml marks where generated plugin
# dependencies are inserted. It must occur exactly once.
PLUGIN_DEPENDENCY_MARKER = "  # aiui:plugin-dependencies"

# The manifest API version understood by this tool (SPEC 11.2).
PLUGIN_API_VERSION = 1

_IDENTIFIER = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_PACKAGE_NAME = re.compile(r"^[a-z][a-z0-9_]*$")
_INTEGER = re.compile(r"^-?\d+$")
_MANIFEST_KEY = re.compile(r"^([A-Za-z_][A-Za-z0-9_-]*):(?:[ ](.*))?$")

# Dart reserved words and standalone built-in identifiers that cannot be used
# as an unqualified function name in generated code (P3-08).
DART_RESERVED_WORDS = frozenset(
    {
        "abstract", "as", "assert", "async", "await", "base", "break",
        "case", "catch", "class", "const", "continue", "covariant",
        "default", "deferred", "do", "dynamic", "else", "enum", "export",
        "extends", "extension", "external", "factory", "false", "final",
        "finally", "for", "Function", "get", "hide", "if", "implements",
        "import", "in", "interface", "is", "late", "library", "mixin", "new",
        "null", "of", "on", "operator", "part", "required", "rethrow",
        "return", "sealed", "set", "show", "static", "super", "switch",
        "sync", "this", "throw", "true", "try", "type", "typedef", "var",
        "void", "when", "while", "with", "yield",
    }
)

# Characters that must never appear in an entrypoint path: they are either
# path separators on another platform, URI delimiters or Dart string
# delimiters/interpolation markers (P3-08, N3-01).
_ENTRYPOINT_FORBIDDEN = set("\\'\"?#%$")

MANIFEST_KEYS = frozenset({"id", "api_version", "entrypoint", "factory", "requires"})


class AssemblyError(Exception):
    """A user-facing failure of the build-time assembly."""


@dataclass(frozen=True)
class Plugin:
    """A validated plugin project discovered under ``plugins/``.

    ``folder`` is the plugin project directory; ``package`` is its pub
    package name; ``id``, ``entrypoint``, ``factory`` and ``requires`` come
    from ``plugin.yaml``.
    """

    id: str
    folder: Path
    package: str
    entrypoint: str
    factory: str
    requires: tuple[str, ...]


def _strip_comment(line: str) -> str:
    """Return ``line`` without its trailing ``#`` comment, honouring quotes."""
    quote: str | None = None
    escaped = False
    for index, character in enumerate(line):
        if quote is not None:
            if escaped:
                escaped = False
            elif character == "\\" and quote == '"':
                escaped = True
            elif character == quote:
                quote = None
        elif character in {"'", '"'}:
            quote = character
        elif character == "#":
            return line[:index]
    return line


def _split_flow_list(text: str) -> list[str]:
    """Split the contents of a flow list on top-level commas."""
    items: list[str] = []
    current: list[str] = []
    quote: str | None = None
    escaped = False
    for character in text:
        if quote is not None:
            current.append(character)
            if escaped:
                escaped = False
            elif character == "\\" and quote == '"':
                escaped = True
            elif character == quote:
                quote = None
        elif character in {"'", '"'}:
            quote = character
            current.append(character)
        elif character == ",":
            items.append("".join(current).strip())
            current = []
        else:
            current.append(character)
    tail = "".join(current).strip()
    if tail:
        items.append(tail)
    return items


def _parse_scalar(text: str, path: Path, line_number: int) -> object:
    """Parse one manifest scalar (string, int, bool, null or flow list).

    Unsupported forms raise :class:`AssemblyError` naming the file and line.
    """
    stripped = text.strip()
    if not stripped:
        raise AssemblyError(f"{path}:{line_number}: expected a value")
    if stripped.startswith("["):
        if not stripped.endswith("]"):
            raise AssemblyError(
                f"{path}:{line_number}: unterminated flow list in {stripped!r}"
            )
        inner = stripped[1:-1].strip()
        if not inner:
            return []
        return [
            _parse_scalar(item, path, line_number)
            for item in _split_flow_list(inner)
        ]
    if len(stripped) >= 2 and stripped[0] == stripped[-1] == '"':
        try:
            return json.loads(stripped)
        except json.JSONDecodeError as error:
            raise AssemblyError(
                f"{path}:{line_number}: invalid double-quoted string: {error}"
            ) from error
    if len(stripped) >= 2 and stripped[0] == stripped[-1] == "'":
        return stripped[1:-1].replace("''", "'")
    if stripped == "true":
        return True
    if stripped == "false":
        return False
    if stripped in {"null", "~"}:
        return None
    if _INTEGER.match(stripped):
        return int(stripped)
    return stripped


def parse_simple_yaml(text: str, path: Path) -> dict[str, object]:
    """Parse the flat YAML subset used by ``plugin.yaml``.

    Supported: a top-level mapping of ``key: scalar`` entries, block lists
    (``key:`` followed by indented ``- item`` lines) and flow lists
    (``key: [a, b]``). Nested mappings, anchors, multi-document files and
    other YAML features are rejected explicitly: guessing them would hide a
    malformed manifest.
    """
    if "\t" in text:
        raise AssemblyError(
            f"{path}: tab characters are not supported in plugin.yaml; use spaces"
        )

    lines = text.splitlines()
    result: dict[str, object] = {}
    index = 0
    while index < len(lines):
        line_number = index + 1
        raw = _strip_comment(lines[index]).rstrip()
        index += 1
        if not raw.strip():
            continue
        indentation = len(raw) - len(raw.lstrip(" "))
        if indentation != 0:
            raise AssemblyError(
                f"{path}:{line_number}: unexpected indentation; plugin.yaml is a "
                "flat mapping"
            )
        match = _MANIFEST_KEY.match(raw)
        if match is None:
            raise AssemblyError(
                f"{path}:{line_number}: expected 'key: value', got {raw!r}"
            )
        key, value_text = match.group(1), match.group(2)
        if key in result:
            raise AssemblyError(
                f"{path}:{line_number}: duplicate key {key!r}"
            )
        if value_text is None or not value_text.strip():
            # A block list follows, if anything. It must be indented and
            # introduced by "- ".
            items: list[object] = []
            while index < len(lines):
                candidate = _strip_comment(lines[index]).rstrip()
                if not candidate.strip():
                    index += 1
                    continue
                candidate_indentation = len(candidate) - len(candidate.lstrip(" "))
                if candidate_indentation == 0:
                    break
                content = candidate.strip()
                if not content.startswith("- "):
                    raise AssemblyError(
                        f"{path}:{index + 1}: nested mappings are not supported "
                        f"in plugin.yaml (got {content!r})"
                    )
                items.append(
                    _parse_scalar(content[2:], path, index + 1)
                )
                index += 1
            result[key] = items
        else:
            result[key] = _parse_scalar(value_text, path, line_number)
    return result


def read_pubspec_name(pubspec: Path) -> str:
    """Return the ``name:`` value of a plugin's ``pubspec.yaml``.

    The scan reads the first top-level ``name:`` entry and does not parse the
    whole pubspec (the file is Flutter's business, not this tool's).
    """
    if not pubspec.is_file():
        raise AssemblyError(f"{pubspec}: plugin pubspec.yaml is missing")
    for line in pubspec.read_text(encoding="utf-8").splitlines():
        match = re.match(r"^name:\s*(.*)$", line)
        if match is None:
            continue
        value = _parse_scalar(_strip_comment(match.group(1)), pubspec, 1)
        if not isinstance(value, str) or not _PACKAGE_NAME.match(value):
            raise AssemblyError(
                f"{pubspec}: invalid package name {value!r}; expected "
                "lower_snake_case"
            )
        return value
    raise AssemblyError(f"{pubspec}: no top-level 'name:' entry")


def _require_string(manifest: dict[str, object], key: str, path: Path) -> str:
    """Return a required non-empty string manifest field."""
    value = manifest.get(key)
    if not isinstance(value, str) or not value:
        raise AssemblyError(f"{path}: '{key}' must be a non-empty string")
    return value


def validate_entrypoint(manifest_path: Path, folder: Path, entrypoint: str) -> str:
    """Validate and normalize a manifest entrypoint (SPEC 11.2, P3-08).

    The entrypoint is a *relative POSIX* path inside the plugin's ``lib/``.
    Backslashes, control characters, whitespace and URI/string metacharacters
    are rejected explicitly; the normalized path must resolve under ``lib/``.
    Returns the normalized POSIX path used in generated imports.
    """
    if "\\" in entrypoint:
        raise AssemblyError(
            f"{manifest_path}: entrypoint must use '/' separators, got "
            f"{entrypoint!r}"
        )
    for character in entrypoint:
        if (
            character in _ENTRYPOINT_FORBIDDEN
            or character.isspace()
            or ord(character) < 0x20
            or ord(character) == 0x7F
        ):
            raise AssemblyError(
                f"{manifest_path}: entrypoint contains a forbidden character "
                f"{character!r}: {entrypoint!r}"
            )
    if posixpath.isabs(entrypoint) or entrypoint.startswith("/"):
        raise AssemblyError(
            f"{manifest_path}: entrypoint must be a relative path inside the "
            f"plugin lib/, got {entrypoint!r}"
        )
    normalized = posixpath.normpath(entrypoint)
    if normalized in {".", ".."} or normalized.startswith("../"):
        raise AssemblyError(
            f"{manifest_path}: entrypoint must stay inside the plugin lib/, "
            f"got {entrypoint!r}"
        )
    if not normalized.endswith(".dart"):
        raise AssemblyError(
            f"{manifest_path}: entrypoint must name a Dart file ending in "
            f"'.dart', got {entrypoint!r}"
        )
    lib_root = (folder / "lib").resolve()
    target = (folder / "lib" / normalized).resolve()
    if target != lib_root and lib_root not in target.parents:
        raise AssemblyError(
            f"{manifest_path}: entrypoint resolves outside the plugin lib/: "
            f"{entrypoint!r}"
        )
    # Dart package entrypoints live under lib/ (SPEC 11.2 layout:
    # `myplugin/lib/plugin.dart` with `entrypoint: plugin.dart`).
    if not target.is_file():
        raise AssemblyError(
            f"{manifest_path}: entrypoint lib/{normalized} does not exist"
        )
    return normalized


def _load_plugin(manifest_path: Path) -> Plugin:
    """Read and structurally validate one ``plugin.yaml`` and its pubspec."""
    folder = manifest_path.parent
    manifest = parse_simple_yaml(
        manifest_path.read_text(encoding="utf-8"), manifest_path
    )

    unknown = sorted(set(manifest) - MANIFEST_KEYS)
    if unknown:
        raise AssemblyError(
            f"{manifest_path}: unknown manifest key(s): {', '.join(unknown)}"
        )
    missing = sorted(MANIFEST_KEYS - set(manifest))
    if missing:
        raise AssemblyError(
            f"{manifest_path}: missing manifest key(s): {', '.join(missing)}"
        )

    plugin_id = _require_string(manifest, "id", manifest_path)
    if not _IDENTIFIER.match(plugin_id):
        raise AssemblyError(
            f"{manifest_path}: invalid id {plugin_id!r}; expected a Dart-style "
            "identifier"
        )

    api_version = manifest["api_version"]
    if (
        isinstance(api_version, bool)
        or not isinstance(api_version, int)
        or api_version != PLUGIN_API_VERSION
    ):
        raise AssemblyError(
            f"{manifest_path}: unsupported api_version {api_version!r}; this "
            f"aiui build implements API version {PLUGIN_API_VERSION}"
        )

    entrypoint = _require_string(manifest, "entrypoint", manifest_path)
    entrypoint = validate_entrypoint(manifest_path, folder, entrypoint)

    factory = _require_string(manifest, "factory", manifest_path)
    if (
        not _IDENTIFIER.match(factory)
        or factory.startswith("_")
        or factory in DART_RESERVED_WORDS
    ):
        raise AssemblyError(
            f"{manifest_path}: invalid factory {factory!r}; expected a public "
            "Dart identifier that is not a reserved word (library-private "
            "factory names starting with '_' cannot be imported)"
        )

    requires = manifest["requires"]
    if not isinstance(requires, list) or not all(
        isinstance(item, str) and item for item in requires
    ):
        raise AssemblyError(
            f"{manifest_path}: 'requires' must be a list of plugin ids"
        )

    package = read_pubspec_name(folder / "pubspec.yaml")
    return Plugin(
        id=plugin_id,
        folder=folder,
        package=package,
        entrypoint=entrypoint,
        factory=factory,
        requires=tuple(requires),
    )


def registration_order(plugins: list[Plugin]) -> list[Plugin]:
    """Validate ids, packages and ``requires``, then order plugins (SPEC 11.3).

    The order is topological by ``requires`` with alphabetical tie-breaking.
    Duplicate ids or package names, unknown requirements and cycles fail.
    """
    by_id: dict[str, Plugin] = {}
    by_package: dict[str, Plugin] = {}
    for plugin in plugins:
        previous = by_id.get(plugin.id)
        if previous is not None:
            raise AssemblyError(
                f"duplicate plugin id {plugin.id!r} in {previous.folder} and "
                f"{plugin.folder}"
            )
        by_id[plugin.id] = plugin
        previous_package = by_package.get(plugin.package)
        if previous_package is not None:
            raise AssemblyError(
                f"duplicate plugin package {plugin.package!r} in "
                f"{previous_package.folder} and {plugin.folder}"
            )
        by_package[plugin.package] = plugin

    for plugin in plugins:
        for requirement in plugin.requires:
            if requirement not in by_id:
                raise AssemblyError(
                    f"{plugin.folder / 'plugin.yaml'}: requires unknown plugin "
                    f"{requirement!r}"
                )

    remaining = {plugin.id: set(plugin.requires) for plugin in plugins}
    ordered: list[Plugin] = []
    while remaining:
        ready = sorted(
            plugin_id
            for plugin_id, requirements in remaining.items()
            if not requirements
        )
        if not ready:
            cycle = ", ".join(sorted(remaining))
            raise AssemblyError(f"plugin dependency cycle among: {cycle}")
        for plugin_id in ready:
            ordered.append(by_id[plugin_id])
            del remaining[plugin_id]
        for requirements in remaining.values():
            requirements.difference_update(ready)
    return ordered


def read_ignored_plugins(root: Path) -> set[str]:
    """Read locally disabled plugin ids from ``plugins/.aiuiignore``.

    One plugin ``id`` per line; ``#`` comments and blank lines are ignored and
    surrounding whitespace is trimmed. A missing file yields an empty set.
    """
    ignore_path = root / "plugins" / ".aiuiignore"
    if not ignore_path.is_file():
        return set()
    ignored: set[str] = set()
    for line in ignore_path.read_text(encoding="utf-8").splitlines():
        entry = line.split("#", 1)[0].strip()
        if entry:
            ignored.add(entry)
    return ignored


def discover_plugins(root: Path) -> list[Plugin]:
    """Discover and validate every ``plugins/*/plugin.yaml`` project.

    Plugins whose manifest ``id`` is listed in ``plugins/.aiuiignore`` are
    dropped before ordering, so they behave as absent for ``requires`` checks.
    """
    plugins_dir = root / "plugins"
    if not plugins_dir.is_dir():
        return []
    manifests = sorted(plugins_dir.glob("*/plugin.yaml"))
    plugins = [_load_plugin(manifest) for manifest in manifests]
    ignored = read_ignored_plugins(root)
    if ignored:
        disabled = sorted(
            plugin.id for plugin in plugins if plugin.id in ignored
        )
        if disabled:
            print(
                "aiui: ignoring plugin(s) from plugins/.aiuiignore: "
                + ", ".join(disabled),
                file=sys.stderr,
            )
        plugins = [plugin for plugin in plugins if plugin.id not in ignored]
    return registration_order(plugins)


def _yaml_path(path: Path) -> str:
    """Render a project-relative path as a safe YAML scalar."""
    text = path.as_posix()
    if re.match(r"^[A-Za-z0-9_./-]+$", text):
        return text
    return json.dumps(text)


def render_pubspec(base_text: str, ordered: list[Plugin], root: Path) -> str:
    """Generate the root ``pubspec.yaml`` from the template and plugin list."""
    lines = base_text.splitlines(keepends=True)
    marker_indexes = [
        index
        for index, line in enumerate(lines)
        if line.rstrip("\r\n") == PLUGIN_DEPENDENCY_MARKER
    ]
    if len(marker_indexes) != 1:
        raise AssemblyError(
            f"{root / 'pubspec.base.yaml'}: expected exactly one line "
            f"{PLUGIN_DEPENDENCY_MARKER!r}, found {len(marker_indexes)}"
        )

    generated: list[str] = [
        "  # Generated from plugins/*/plugin.yaml by tool/aiui.py. Do not edit.\n"
    ]
    if not ordered:
        generated.append("  # No plugins configured.\n")
    for plugin in ordered:
        relative = plugin.folder.relative_to(root)
        generated.append(f"  {plugin.package}:\n")
        generated.append(f"    path: {_yaml_path(relative)}\n")

    index = marker_indexes[0]
    header = (
        "# GENERATED FILE - DO NOT EDIT.\n"
        "# Generated by tool/aiui.py from pubspec.base.yaml; edit that template.\n"
        "\n"
    )
    return header + "".join(lines[:index] + generated + lines[index + 1 :])


def _dart_import_path(plugin: Plugin) -> str:
    """Return the package import of a plugin's Dart entrypoint."""
    entrypoint = plugin.entrypoint.replace("\\", "/")
    return f"package:{plugin.package}/{entrypoint}"


def render_plugins_dart(ordered: list[Plugin]) -> str:
    """Generate ``lib/generated/plugins.g.dart`` (SPEC 11.2, 11.3).

    The output imports every plugin entrypoint and calls its factory in the
    deterministic registration order. Plugins are handed to the registry
    through ``aiuiRegisterPlugin``; the lifecycle runner then calls
    ``register``, freezes the registry and starts the plugins.
    """
    lines: list[str] = [
        "// GENERATED CODE - DO NOT MODIFY BY HAND.\n",
        "//\n",
        "// Generated by tool/aiui.py from plugins/*/plugin.yaml.\n",
        "// Reproduce with: python tool/aiui.py sync\n",
        "//\n",
        "// Registration order (SPEC 11.3): topological by `requires`,\n",
        "// then alphabetical by `id`.\n",
        "\n",
        "import 'package:aiui_sdk/aiui_sdk.dart';\n",
    ]
    for index, plugin in enumerate(ordered):
        lines.append(f"import '{_dart_import_path(plugin)}' as plugin_{index};\n")

    lines.append("\n/// Plugin ids in the generated registration order.\n")
    if ordered:
        ids = ", ".join(f"'{plugin.id}'" for plugin in ordered)
        lines.append(f"const List<String> generatedPluginIds = <String>[{ids}];\n")
    else:
        lines.append("const List<String> generatedPluginIds = <String>[];\n")

    lines.append(
        "\n/// Creates the build-time plugins in the generated registration order.\n"
    )
    if ordered:
        lines.append("List<AiuiPlugin> createGeneratedPlugins() => <AiuiPlugin>[\n")
        for index, plugin in enumerate(ordered):
            source = _dart_import_path(plugin)
            lines.append(
                f"  aiuiExpectPluginId(\n"
                f"    plugin_{index}.{plugin.factory}(),\n"
                f"    expectedId: '{plugin.id}',\n"
                f"    source: '{source}',\n"
                f"  ),\n"
            )
        lines.append("];\n")
    else:
        lines.append(
            "List<AiuiPlugin> createGeneratedPlugins() => <AiuiPlugin>[];\n"
        )

    lines.append(
        "\n/// Adds the build-time plugins to [registry] in the generated order.\n"
    )
    lines.append("void registerGeneratedPlugins(AiuiRegistry registry) {\n")
    if ordered:
        lines.append(
            "  for (final plugin in createGeneratedPlugins()) {\n"
            "    aiuiRegisterPlugin(registry, plugin);\n"
            "  }\n"
        )
    else:
        lines.append("  // No plugins are configured in this build.\n")
    lines.append("}\n")
    return "".join(lines)


def write_if_changed(path: Path, content: str) -> bool:
    """Write ``content`` atomically when it differs; return whether it changed."""
    encoded = content.encode("utf-8")
    try:
        if path.read_bytes() == encoded:
            return False
    except FileNotFoundError:
        pass
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(
        dir=path.parent, prefix=f".{path.name}.", suffix=".tmp"
    )
    temporary = Path(temporary_name)
    try:
        with open(descriptor, "wb") as handle:
            handle.write(encoded)
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    return True


def flutter_executable() -> str:
    """Return the ``flutter`` executable or fail with an actionable message."""
    executable = shutil.which("flutter")
    if executable is None:
        raise AssemblyError(
            "`flutter` was not found on PATH; install the Flutter SDK first "
            "(see /workspace/AGENTS.md)"
        )
    return executable


def run_process(arguments: list[str], cwd: Path) -> int:
    """Run a command with inherited stdio and return its exit code.

    Only the command words are echoed: forwarded Flutter arguments may carry
    secrets such as ``--dart-define`` values.
    """
    display = shlex.join(arguments[:3])
    if len(arguments) > 3:
        display += f" … ({len(arguments) - 3} more argument(s))"
    print(f"aiui: + {display}", file=sys.stderr)
    return subprocess.run(arguments, cwd=cwd, check=False).returncode


def sync(root: Path = PROJECT_ROOT) -> None:
    """Discover plugins, regenerate the assembly and run ``flutter pub get``."""
    if not (root / "pubspec.base.yaml").is_file():
        raise AssemblyError(
            f"{root / 'pubspec.base.yaml'} is missing; it is the versioned "
            "pubspec template (SPEC 11.2)"
        )

    ordered = discover_plugins(root)
    print(f"aiui: {len(ordered)} plugin(s) discovered")

    base_text = (root / "pubspec.base.yaml").read_text(encoding="utf-8")
    pubspec_text = render_pubspec(base_text, ordered, root)
    plugins_dart = render_plugins_dart(ordered)

    if write_if_changed(root / "pubspec.yaml", pubspec_text):
        print("aiui: pubspec.yaml generated")
    else:
        print("aiui: pubspec.yaml unchanged")

    if write_if_changed(root / "lib" / "generated" / "plugins.g.dart", plugins_dart):
        print("aiui: lib/generated/plugins.g.dart generated")
    else:
        print("aiui: lib/generated/plugins.g.dart unchanged")

    code = run_process([flutter_executable(), "pub", "get"], root)
    if code != 0:
        raise AssemblyError(f"`flutter pub get` failed with exit code {code}")


def _parser() -> argparse.ArgumentParser:
    """Build the command-line parser."""
    parser = argparse.ArgumentParser(
        prog="tool/aiui.py",
        description="aiui build-time assembly (SPEC 11.2): sync, run and build.",
    )
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser(
        "sync",
        help="generate pubspec.yaml and plugins.g.dart, then run flutter pub get",
    )
    for name, help_text in (
        ("run", "sync, then pass the remaining arguments to `flutter run`"),
        ("build", "sync, then pass the remaining arguments to `flutter build`"),
    ):
        commands.add_parser(name, help=help_text)
    return parser


def main(argv: list[str] | None = None) -> int:
    """Run the requested command and return a process exit code."""
    parser = _parser()
    # Flutter arguments start with options (`run -d chrome`), which argparse
    # would otherwise reject. Everything the parser does not know after the
    # subcommand belongs to Flutter.
    arguments, forwarded = parser.parse_known_args(argv)
    try:
        if arguments.command == "sync" and forwarded:
            raise AssemblyError(
                f"unexpected argument(s) for sync: {shlex.join(forwarded)}"
            )
        sync()
        if arguments.command == "sync":
            return 0
        flutter_command = "run" if arguments.command == "run" else "build"
        return run_process(
            [flutter_executable(), flutter_command, *forwarded], PROJECT_ROOT
        )
    except AssemblyError as error:
        print(f"aiui: error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
