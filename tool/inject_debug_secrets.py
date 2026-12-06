#!/usr/bin/env python3
"""Inject debug-only secrets into an aiui config json5 artifact.

This is the local-debugging companion for the `debug_secrets` section
(SPEC_.md debug-secrets / debug-config-injection amendments). It reads an
already exported `aiui.config` json5 file plus secret values, and writes the
same file back with a top-level `debug_secrets` map. The app reads the map in
DEBUG builds only; release builds ignore it and strip it on import.

Secret values are never printed. The success line names only the output path
and the secret NAMES that were set.

Secret sources, highest precedence first:

* the process environment;
* a `.env` file in the current directory, or the file given by
  `--secrets-file`.

Usage::

    python3 tool/inject_debug_secrets.py path/to/aiui.config.json5
    python3 tool/inject_debug_secrets.py config.json5 --secrets-file .env.local
    python3 tool/inject_debug_secrets.py config.json5 --name DASHSCOPE_API_KEY

Without `--name`, the known aiui secret names are used and every name present
in the sources is injected; missing known names are skipped. With `--name`
(repeatable), every named secret is required and a missing one fails the run.
Only the standard library is used; the config is edited as text so comments,
placeholders and formatting of the rest of the document survive.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

# Keep in sync with `SecretNames` in lib/tools/secrets.dart.
KNOWN_SECRET_NAMES: tuple[str, ...] = (
    "DASHSCOPE_API_KEY",
    "BRAVE_API_KEY",
    "AIUI_SERVER_API_TOKEN",
)

_DEBUG_SECTION_KEY = "debug_secrets"


class ConfigError(Exception):
    """A safe, value-free failure while scanning or editing the config."""


# -- minimal JSON5 scan (locate the root object and its top-level members) ----


def _skip_ws_comments(text: str, index: int) -> int:
    """Return the index after whitespace and // or /* */ comments."""
    length = len(text)
    while index < length:
        char = text[index]
        if char in " \t\r\n":
            index += 1
        elif char == "/" and index + 1 < length and text[index + 1] == "/":
            newline = text.find("\n", index + 2)
            index = length if newline < 0 else newline + 1
        elif char == "/" and index + 1 < length and text[index + 1] == "*":
            end = text.find("*/", index + 2)
            if end < 0:
                raise ConfigError("unterminated block comment")
            index = end + 2
        else:
            break
    return index


def _skip_string(text: str, index: int) -> int:
    """Return the index after the string literal starting at [index]."""
    quote = text[index]
    length = len(text)
    index += 1
    while index < length:
        char = text[index]
        if char == "\\":
            index += 2
            continue
        if char == quote:
            return index + 1
        if char == "\n":
            raise ConfigError("unterminated string literal")
        index += 1
    raise ConfigError("unterminated string literal")


def _skip_balanced(text: str, index: int, opening: str, closing: str) -> int:
    """Return the index after the balanced [opening]...[closing] value."""
    depth = 0
    length = len(text)
    while index < length:
        char = text[index]
        if char in "\"'":
            index = _skip_string(text, index)
            continue
        if char == "/" and index + 1 < length and text[index + 1] == "/":
            index = _skip_ws_comments(text, index)
            continue
        if char == "/" and index + 1 < length and text[index + 1] == "*":
            index = _skip_ws_comments(text, index)
            continue
        if char == opening:
            depth += 1
        elif char == closing:
            depth -= 1
            if depth == 0:
                return index + 1
        index += 1
    raise ConfigError("unbalanced value")


def _skip_value(text: str, index: int) -> int:
    """Return the index after one JSON5 value starting at [index]."""
    length = len(text)
    if index >= length:
        raise ConfigError("missing value")
    char = text[index]
    if char in "\"'":
        return _skip_string(text, index)
    if char == "{":
        return _skip_balanced(text, index, "{", "}")
    if char == "[":
        return _skip_balanced(text, index, "[", "]")
    if char == "$" and index + 1 < length and text[index + 1] == "{":
        # aiset unresolved placeholder, for example
        # ${AIUI_QWEN_WORKSPACE_ID:-ws-123}. It is preserved verbatim.
        end = text.find("}", index + 2)
        if end < 0:
            raise ConfigError("unterminated placeholder")
        return end + 1
    start = index
    while index < length:
        char = text[index]
        if char in ",}]" or char in " \t\r\n":
            break
        if char == "/" and index + 1 < length and text[index + 1] in "/*":
            break
        index += 1
    if index == start:
        raise ConfigError("missing value")
    return index


def _decode_key(raw: str) -> str:
    """Return the logical key name for a quoted or bare key token."""
    if len(raw) >= 2 and raw[0] in "\"'" and raw[-1] == raw[0]:
        body = raw[1:-1]
        return body.replace("\\\\", "\\").replace("\\\"", "\"").replace(
            "\\'", "'"
        )
    return raw


class _Member:
    """One top-level member of the root object."""

    def __init__(
        self,
        key: str,
        start: int,
        value_end: int,
        comma_before: int | None,
        comma_after: int | None,
    ) -> None:
        self.key = key
        self.start = start
        self.value_end = value_end
        self.comma_before = comma_before
        self.comma_after = comma_after


def _parse_key(text: str, index: int) -> tuple[str, int]:
    """Return the key name and the index after the key token."""
    length = len(text)
    char = text[index]
    if char in "\"'":
        end = _skip_string(text, index)
        return _decode_key(text[index:end]), end
    start = index
    while index < length and (text[index].isalnum() or text[index] in "_$"):
        index += 1
    if index == start:
        raise ConfigError("invalid object key")
    return text[start:index], index


def _root_members(text: str) -> tuple[int, int, list[_Member]]:
    """Return (opening brace, closing brace, top-level members)."""
    index = _skip_ws_comments(text, 0)
    if index >= len(text) or text[index] != "{":
        raise ConfigError("the configuration root must be an object")
    opening = index
    index += 1
    members: list[_Member] = []
    comma_before: int | None = None
    while True:
        index = _skip_ws_comments(text, index)
        if index >= len(text):
            raise ConfigError("unterminated object")
        if text[index] == "}":
            return opening, index, members
        key_start = index
        key, index = _parse_key(text, index)
        index = _skip_ws_comments(text, index)
        if index >= len(text) or text[index] != ":":
            raise ConfigError('expected ":" after an object key')
        index = _skip_ws_comments(text, index + 1)
        value_end = _skip_value(text, index)
        index = _skip_ws_comments(text, value_end)
        if index < len(text) and text[index] == ",":
            member = _Member(key, key_start, value_end, comma_before, index)
            members.append(member)
            comma_before = index
            index += 1
        elif index < len(text) and text[index] == "}":
            members.append(_Member(key, key_start, value_end, comma_before, None))
            return opening, index, members
        else:
            raise ConfigError('expected "," or "}" after a member')


def _remove_member(text: str, member: _Member) -> str:
    """Return [text] without [member] and without a dangling comma."""
    if member.comma_after is not None:
        start = member.start
        end = member.comma_after + 1
    elif member.comma_before is not None:
        start = member.comma_before
        end = member.value_end
    else:
        start = member.start
        end = member.value_end
    return text[:start] + text[end:]


def _debug_section_text(values: dict[str, str]) -> str:
    """Render the `debug_secrets` member text with sorted, escaped values."""
    encoded = json.dumps(
        dict(sorted(values.items())),
        ensure_ascii=False,
        separators=(", ", ": "),
    )
    return f'"{_DEBUG_SECTION_KEY}": {encoded}'


def inject_debug_secrets(text: str, values: dict[str, str]) -> str:
    """Return [text] with a `debug_secrets` member holding [values]."""
    if not values:
        raise ConfigError("no secret values to inject")
    opening, _closing, members = _root_members(text)
    # Replace an existing section instead of accumulating duplicates.
    for member in reversed(members):
        if member.key == _DEBUG_SECTION_KEY:
            text = _remove_member(text, member)
    opening, closing, members = _root_members(text)
    member_text = _debug_section_text(values)
    if not members:
        insert_at = opening + 1
        prefix = ""
    else:
        last = members[-1]
        if last.comma_after is not None:
            insert_at = last.comma_after + 1
            prefix = ""
        else:
            insert_at = last.value_end
            prefix = ", "
    return text[:insert_at] + prefix + member_text + text[insert_at:]


# -- secret sources -----------------------------------------------------------


def _unescape_double_quoted(value: str) -> str:
    """Decode the escapes accepted by the native `.env` parser."""
    result: list[str] = []
    index = 0
    while index < len(value):
        char = value[index]
        if char != "\\" or index + 1 >= len(value):
            result.append(char)
            index += 1
            continue
        index += 1
        escaped = value[index]
        result.append(
            {
                "n": "\n",
                "t": "\t",
                "r": "\r",
                '"': '"',
                "\\": "\\",
            }.get(escaped, "\\" + escaped)
        )
        index += 1
    return "".join(result)


def parse_dotenv(text: str) -> dict[str, str]:
    """Parse the `.env` subset used by the native secrets provider."""
    result: dict[str, str] = {}
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[len("export ") :].lstrip()
        equals = line.find("=")
        if equals <= 0:
            continue
        key = line[:equals].strip()
        if not key or any(char.isspace() for char in key):
            continue
        value = line[equals + 1 :].strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            body = value[1:-1]
            value = _unescape_double_quoted(body) if value[0] == '"' else body
        else:
            comment = value.find(" #")
            if comment >= 0:
                value = value[:comment].rstrip()
        result[key] = value
    return result


def _read_secrets_file(path: Path) -> dict[str, str]:
    """Read a dotenv file, or return an empty map when it is absent."""
    try:
        return parse_dotenv(path.read_text(encoding="utf-8-sig"))
    except FileNotFoundError:
        return {}


def _resolve_values(
    names: tuple[str, ...],
    environ: dict[str, str],
    file_values: dict[str, str],
) -> tuple[dict[str, str], list[str]]:
    """Resolve [names] with environment precedence over the file."""
    values: dict[str, str] = {}
    missing: list[str] = []
    for name in names:
        value = environ.get(name)
        if value is None or value == "":
            value = file_values.get(name)
        if value is None or value == "":
            missing.append(name)
        else:
            values[name] = value
    return values, missing


def _write_atomic(path: Path, text: str) -> None:
    """Write [text] to [path] through a same-directory temporary file."""
    directory = path.parent if str(path.parent) else Path(".")
    handle, temporary = tempfile.mkstemp(
        prefix=f".{path.name}.", suffix=".tmp", dir=directory
    )
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as stream:
            stream.write(text)
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Inject debug-only secrets into an aiui config json5 file. "
            "Secret values are never printed."
        )
    )
    parser.add_argument("config", help="config json5 file to update in place")
    parser.add_argument(
        "--secrets-file",
        default=None,
        help="dotenv file (default: .env in the current directory)",
    )
    parser.add_argument(
        "--name",
        action="append",
        default=None,
        metavar="NAME",
        help=(
            "required secret name; repeatable. Defaults to the known aiui "
            "secret names, injecting those that are present."
        ),
    )
    return parser


def main(
    argv: list[str] | None = None,
    environ: dict[str, str] | None = None,
) -> int:
    """Run the injector; return a process exit code."""
    args = _parser().parse_args(argv)
    environment = dict(os.environ if environ is None else environ)
    config_path = Path(args.config)
    secrets_path = (
        Path(args.secrets_file)
        if args.secrets_file is not None
        else Path.cwd() / ".env"
    )
    explicit = args.name is not None
    names = tuple(args.name) if explicit else KNOWN_SECRET_NAMES
    file_values = _read_secrets_file(secrets_path)
    values, missing = _resolve_values(names, environment, file_values)

    if explicit and missing:
        print(
            "error: missing required secret(s): " + ", ".join(missing),
            file=sys.stderr,
        )
        return 1
    if not values:
        print(
            "error: no secret values found; missing: " + ", ".join(missing),
            file=sys.stderr,
        )
        return 1

    try:
        source = config_path.read_text(encoding="utf-8-sig")
    except OSError as error:
        print(f"error: cannot read the config file ({error.strerror})", file=sys.stderr)
        return 1
    try:
        updated = inject_debug_secrets(source, values)
    except ConfigError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    try:
        _write_atomic(config_path, updated)
    except OSError as error:
        print(
            f"error: cannot write the config file ({error.strerror})",
            file=sys.stderr,
        )
        return 1

    print(
        f"injected {len(values)} debug secret(s) into {config_path}: "
        + ", ".join(sorted(values))
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
