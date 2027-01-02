"""Guitar Pro スタジオのキーボードフォーカス可視化の契約テスト。"""

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
STUDIO_DIR = REPO_ROOT / "web" / "labs" / "guitar-pro-studio"
STYLE_CSS = STUDIO_DIR / "style.css"
INDEX_HTML = STUDIO_DIR / "index.html"

COMMENT_RE = re.compile(r"/\*.*?\*/", re.DOTALL)
# @media 等の入れ子でも最内側のルール (selector { body }) だけを拾う
RULE_RE = re.compile(r"([^{}]+)\{([^{}]*)\}")
OUTLINE_DECL_RE = re.compile(r"(?:^|;)\s*outline\s*:", re.IGNORECASE)


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def _focus_visible_outline_rules(css: str):
    css = COMMENT_RE.sub("", css)
    rules = []
    for selector, body in RULE_RE.findall(css):
        if "focus-visible" in selector and OUTLINE_DECL_RE.search(body):
            rules.append((selector.strip(), body.strip()))
    return rules


class GuitarProFocusContractTest(unittest.TestCase):
    def setUp(self):
        self.css = _read(STYLE_CSS)
        self.html = _read(INDEX_HTML)

    def test_exactly_one_focus_visible_outline_rule(self):
        rules = _focus_visible_outline_rules(self.css)
        self.assertEqual(len(rules), 1, rules)

    def test_selector_covers_buttons_and_file_picker(self):
        selector, _ = _focus_visible_outline_rules(self.css)[0]
        self.assertIn(".btn:focus-visible", selector)
        self.assertIn(".file-picker-label:focus-within", selector)

    def test_outline_uses_orange_variable(self):
        _, body = _focus_visible_outline_rules(self.css)[0]
        self.assertIn("var(--orange)", body)

    def test_orange_variable_definition_remains(self):
        self.assertRegex(self.css, r"--orange\s*:\s*#ff6b35")

    def test_index_html_controls_remain(self):
        self.assertRegex(self.html, r'id\s*=\s*"btn-play-pause"')
        self.assertRegex(self.html, r'id\s*=\s*"score-file-input"')


if __name__ == "__main__":
    unittest.main()
