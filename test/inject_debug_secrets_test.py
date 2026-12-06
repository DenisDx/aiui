"""Regression tests for tool/inject_debug_secrets.py (stdlib unittest).

Run with::

    python3 test/inject_debug_secrets_test.py
"""

from __future__ import annotations

import importlib.util
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "inject_debug_secrets", ROOT / "tool" / "inject_debug_secrets.py"
)
assert SPEC is not None and SPEC.loader is not None
injector = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = injector
SPEC.loader.exec_module(injector)


def _run(
    config: Path,
    *,
    environ: dict[str, str],
    secrets_file: Path | None = None,
    argv: list[str] | None = None,
) -> tuple[int, str, str]:
    """Run main() and capture (code, stdout, stderr).

    A secrets file is always supplied so a developer's real repository `.env`
    is never read by a test.
    """
    selected = secrets_file or (config.parent / "missing.env")
    out = io.StringIO()
    err = io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = injector.main(
            [str(config), "--secrets-file", str(selected), *(argv or [])],
            environ=environ,
        )
    return code, out.getvalue(), err.getvalue()


class InjectionTests(unittest.TestCase):
    def test_injects_both_known_secrets_without_printing_values(self) -> None:
        source = """{
  // a user comment survives
  schema_version: 1,
  application: { language: 'en', },
}
"""
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text(source, encoding="utf-8")
            code, out, err = _run(
                config,
                environ={
                    "DASHSCOPE_API_KEY": "dummy-dashscope-value",
                    "BRAVE_API_KEY": "dummy-brave-value",
                },
            )
            text = config.read_text(encoding="utf-8")
        self.assertEqual(code, 0, err)
        self.assertIn("debug_secrets", text)
        self.assertIn("dummy-dashscope-value", text)
        self.assertIn("dummy-brave-value", text)
        self.assertIn("a user comment survives", text)
        self.assertIn("schema_version: 1", text)
        self.assertIn(str(config), out)
        self.assertIn("2", out)
        self.assertNotIn("dummy-dashscope-value", out + err)
        self.assertNotIn("dummy-brave-value", out + err)

    def test_injects_the_server_api_token(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text("{ schema_version: 1 }", encoding="utf-8")
            code, out, err = _run(
                config,
                environ={"AIUI_SERVER_API_TOKEN": "dummy-server-token"},
            )
            text = config.read_text(encoding="utf-8")
        self.assertEqual(code, 0, err)
        self.assertIn("AIUI_SERVER_API_TOKEN", text)
        self.assertIn("dummy-server-token", text)
        self.assertNotIn("dummy-server-token", out + err)

    def test_environment_wins_over_the_secrets_file(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            config = directory / "aiui.config.json5"
            config.write_text("{ schema_version: 1 }", encoding="utf-8")
            secrets = directory / ".env"
            secrets.write_text(
                "DASHSCOPE_API_KEY=file-value\nBRAVE_API_KEY=file-brave\n",
                encoding="utf-8",
            )
            code, out, err = _run(
                config,
                environ={"DASHSCOPE_API_KEY": "env-value"},
                secrets_file=secrets,
            )
            text = config.read_text(encoding="utf-8")
        self.assertEqual(code, 0, err)
        self.assertIn("env-value", text)
        self.assertIn("file-brave", text)
        self.assertNotIn("file-value", text)
        self.assertNotIn("env-value", out + err)

    def test_replacing_an_existing_section_is_idempotent(self) -> None:
        source = """{
  schema_version: 1,
  debug_secrets: { 'BRAVE_API_KEY': 'old-value' },
  ui: { theme_mode: 'dark' },
}
"""
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text(source, encoding="utf-8")
            for _ in range(2):
                code, _out, err = _run(
                    config,
                    environ={"BRAVE_API_KEY": "dummy-brave-value"},
                )
                self.assertEqual(code, 0, err)
            text = config.read_text(encoding="utf-8")
        self.assertEqual(text.count('"debug_secrets"'), 1)
        self.assertNotIn("old-value", text)
        self.assertIn("dummy-brave-value", text)
        # The rest of the document is untouched.
        self.assertIn("theme_mode: 'dark'", text)

    def test_preserves_unresolved_placeholders(self) -> None:
        source = """{
  schema_version: 1,
  providers: { qwen: { workspace_id: ${AIUI_QWEN_WORKSPACE_ID:-ws-local} } },
}
"""
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text(source, encoding="utf-8")
            code, _out, err = _run(
                config,
                environ={"DASHSCOPE_API_KEY": "dummy-dashscope-value"},
            )
            text = config.read_text(encoding="utf-8")
        self.assertEqual(code, 0, err)
        self.assertIn("${AIUI_QWEN_WORKSPACE_ID:-ws-local}", text)

    def test_explicit_missing_name_fails_without_printing_a_value(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text("{ schema_version: 1 }", encoding="utf-8")
            code, out, err = _run(
                config,
                environ={"DASHSCOPE_API_KEY": "dummy-dashscope-value"},
                argv=["--name", "BRAVE_API_KEY"],
            )
            text = config.read_text(encoding="utf-8")
        self.assertNotEqual(code, 0)
        self.assertIn("BRAVE_API_KEY", err)
        self.assertNotIn("dummy-dashscope-value", out + err)
        self.assertNotIn("debug_secrets", text)

    def test_no_known_secret_fails_with_names_only(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text("{ schema_version: 1 }", encoding="utf-8")
            code, _out, err = _run(config, environ={})
        self.assertNotEqual(code, 0)
        self.assertIn("DASHSCOPE_API_KEY", err)
        self.assertIn("BRAVE_API_KEY", err)

    def test_malformed_config_fails_without_echoing_content(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "aiui.config.json5"
            config.write_text("{ schema_version: 1, secret: 'dummy-leak'", encoding="utf-8")
            code, out, err = _run(
                config,
                environ={"DASHSCOPE_API_KEY": "dummy-dashscope-value"},
            )
        self.assertNotEqual(code, 0)
        self.assertNotIn("dummy-leak", out + err)
        self.assertNotIn("dummy-dashscope-value", out + err)


class DotenvTests(unittest.TestCase):
    def test_quotes_export_and_comments(self) -> None:
        values = injector.parse_dotenv(
            "# comment\n"
            "DASHSCOPE_API_KEY=plain\n"
            "export BRAVE_API_KEY='single value'\n"
            "QUOTED=\"line\\nvalue\"\n"
            "COMMENTED=value # trailing\n"
        )
        self.assertEqual(values["DASHSCOPE_API_KEY"], "plain")
        self.assertEqual(values["BRAVE_API_KEY"], "single value")
        self.assertEqual(values["QUOTED"], "line\nvalue")
        self.assertEqual(values["COMMENTED"], "value")


if __name__ == "__main__":
    unittest.main()
