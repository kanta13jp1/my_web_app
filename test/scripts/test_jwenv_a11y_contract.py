"""Jev WebGPU Demo のフォーカス可視化と状態読み上げの契約テスト。"""

import re
import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
INDEX_HTML = REPO_ROOT / "web" / "labs" / "jwenv" / "index.html"

STYLE_RE = re.compile(r"<style[^>]*>(.*?)</style>", re.DOTALL | re.IGNORECASE)
COMMENT_RE = re.compile(r"/\*.*?\*/", re.DOTALL)
# @media 等の入れ子でも最内側のルール (selector { body }) だけを拾う
RULE_RE = re.compile(r"([^{}]+)\{([^{}]*)\}")
OUTLINE_DECL_RE = re.compile(r"(?:^|;)\s*outline\s*:", re.IGNORECASE)


class _PageParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.by_id = {}
        self.title = ""
        self._in_title = False

    def handle_starttag(self, tag, attrs):
        attr_map = dict(attrs)
        if "id" in attr_map:
            self.by_id[attr_map["id"]] = (tag, attr_map)
        if tag == "title":
            self._in_title = True

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.title += data


class JwenvA11yContractTest(unittest.TestCase):
    def setUp(self):
        self.html = INDEX_HTML.read_text(encoding="utf-8")
        self.page = _PageParser()
        self.page.feed(self.html)

    def _focus_visible_outline_rules(self):
        css = COMMENT_RE.sub("", "\n".join(STYLE_RE.findall(self.html)))
        return [
            (selector.strip(), body.strip())
            for selector, body in RULE_RE.findall(css)
            if "focus-visible" in selector and OUTLINE_DECL_RE.search(body)
        ]

    def test_exactly_one_focus_visible_outline_rule(self):
        rules = self._focus_visible_outline_rules()
        self.assertEqual(len(rules), 1, rules)
        self.assertIn("var(--accent)", rules[0][1])

    def test_status_regions_are_polite_live_status(self):
        for element_id, tag in (("status", "div"), ("run-status", "span")):
            with self.subTest(element_id=element_id):
                self.assertIn(element_id, self.page.by_id)
                actual_tag, attrs = self.page.by_id[element_id]
                self.assertEqual(actual_tag, tag)
                self.assertEqual(attrs.get("role"), "status")
                self.assertEqual(attrs.get("aria-live"), "polite")

    def test_run_button_remains(self):
        self.assertIn("run", self.page.by_id)
        self.assertEqual(self.page.by_id["run"][0], "button")

    def test_title_contains_demo_name(self):
        self.assertIn("Jev WebGPU Demo", self.page.title)


if __name__ == "__main__":
    unittest.main()
