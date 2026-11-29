from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "scripts" / "devto_publish_guard.py"
sys.path.insert(0, str(REPO_ROOT / "scripts"))

from devto_publish_guard import is_marked_published  # noqa: E402


def run_guard(text: str) -> subprocess.CompletedProcess[str]:
    with tempfile.TemporaryDirectory() as tmp:
        draft = Path(tmp) / "2026-05-30-sample-en.md"
        draft.write_text(text, encoding="utf-8")
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--draft", str(draft)],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )


class DevtoPublishGuardTest(unittest.TestCase):
    def test_published_true_blocks_republish(self) -> None:
        # 2026-11-28 に再公開された 2026-05-30-*-en.md と同じ形
        result = run_guard('---\ntitle: "The Day"\npublished: true\n---\n\n# The Day\n')
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)

    def test_published_false_allows_publish(self) -> None:
        result = run_guard('---\ntitle: "New"\npublished: false\n---\n\n# New\n')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_missing_flag_allows_publish(self) -> None:
        self.assertFalse(is_marked_published("---\ntitle: New\n---\nbody\n"))

    def test_crlf_bom_and_quoted_flag_are_detected(self) -> None:
        self.assertTrue(is_marked_published('﻿---\r\ntitle: x\r\npublished: "true"\r\n---\r\nbody'))
        self.assertTrue(is_marked_published("---\npublished: True  # dev.to\n---\n"))

    def test_published_in_body_is_ignored(self) -> None:
        text = "---\ntitle: x\npublished: false\n---\n\npublished: true\n"
        self.assertFalse(is_marked_published(text))
        self.assertFalse(is_marked_published("# no frontmatter\npublished: true\n"))

    def test_unreadable_draft_exits_2(self) -> None:
        result = subprocess.run(
            [sys.executable, str(SCRIPT), "--draft", str(REPO_ROOT / "no-such-draft-en.md")],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )
        self.assertEqual(result.returncode, 2)


if __name__ == "__main__":
    unittest.main()
