#!/usr/bin/env python3
"""Unit tests for scripts/check_duplicate_dispose.py.

The script is a CI / git-hook gate against duplicated risky statements
(double dispose, double await, double setState) but had no unit tests.
"""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_duplicate_dispose as gate  # noqa: E402


def scan(source: str) -> list[str]:
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "sample.dart"
        path.write_text(source, encoding="utf-8")
        return gate.scan_file(path)


class ScanFileTests(unittest.TestCase):
    def test_dispose_duplicate_is_detected(self) -> None:
        hits = scan(
            "class A {\n"
            "  void dispose() {\n"
            "    controller.dispose();\n"
            "    controller.dispose();\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(len(hits), 1)
        self.assertIn("dispose() x2", hits[0])

    def test_init_state_duplicate_is_detected(self) -> None:
        hits = scan(
            "class A {\n"
            "  void initState() {\n"
            "    load();\n"
            "    load();\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(len(hits), 1)
        self.assertIn("initState() x2", hits[0])

    def test_general_method_risky_duplicates_are_detected(self) -> None:
        hits = scan(
            "class A {\n"
            "  Future<void> refresh() async {\n"
            "    await fetch();\n"
            "    await fetch();\n"
            "    setState(() {});\n"
            "    setState(() {});\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(len(hits), 2)

    def test_general_method_harmless_duplicates_are_ignored(self) -> None:
        hits = scan(
            "class A {\n"
            "  void build() {\n"
            "    print('x');\n"
            "    print('x');\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(hits, [])

    def test_no_duplicates_is_clean(self) -> None:
        hits = scan(
            "class A {\n"
            "  void dispose() {\n"
            "    a.dispose();\n"
            "    b.dispose();\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(hits, [])

    def test_commented_duplicate_is_ignored(self) -> None:
        hits = scan(
            "class A {\n"
            "  void dispose() {\n"
            "    controller.dispose();\n"
            "    // controller.dispose();\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(hits, [])


class ParsingTests(unittest.TestCase):
    def test_top_level_statements_keep_callback_bodies_distinct(self) -> None:
        statements = gate.top_level_statements(
            "setState(() { a(); }); setState(() { b(); });"
        )
        self.assertEqual(len(statements), 2)
        self.assertNotEqual(statements[0], statements[1])

    def test_control_keywords_are_not_methods(self) -> None:
        names = [
            name
            for name, _start, _body in gate.method_bodies(
                "void f() { if (x) { a(); } for (;;) { b(); } }"
            )
        ]
        self.assertEqual(names, ["f"])


if __name__ == "__main__":
    unittest.main()
