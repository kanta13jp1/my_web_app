"""Contract test for the <noscript> fallback in web/index.html.

The page is declared lang="ja", so the no-JavaScript message must be
readable in Japanese while keeping the existing English fallback.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INDEX_PATH = ROOT / "web" / "index.html"

JA_PHRASE = "JavaScript の有効化が必要です"
EN_PHRASE = "JavaScript is required"

HTML_LANG_RE = re.compile(r"<html\b[^>]*\blang\s*=\s*[\"']ja[\"']", re.IGNORECASE)
NOSCRIPT_RE = re.compile(r"<noscript\b[^>]*>(.*?)</noscript>", re.IGNORECASE | re.DOTALL)


class IndexNoscriptContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.html = INDEX_PATH.read_text(encoding="utf-8")
        cls.noscript = "\n".join(NOSCRIPT_RE.findall(cls.html))

    def test_html_lang_is_japanese(self):
        self.assertRegex(self.html, HTML_LANG_RE)

    def test_noscript_block_exists(self):
        self.assertTrue(NOSCRIPT_RE.search(self.html), "missing <noscript> block")

    def test_noscript_has_japanese_message(self):
        self.assertIn(JA_PHRASE, self.noscript)

    def test_noscript_keeps_english_fallback(self):
        self.assertIn(EN_PHRASE, self.noscript)

    def test_japanese_message_precedes_english(self):
        ja_index = self.noscript.find(JA_PHRASE)
        en_index = self.noscript.find(EN_PHRASE)
        self.assertGreaterEqual(ja_index, 0)
        self.assertGreater(en_index, ja_index)


if __name__ == "__main__":
    unittest.main()
