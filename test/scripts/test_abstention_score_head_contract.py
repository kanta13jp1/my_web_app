"""Head metadata contract for web/labs/abstention-score/index.html."""

import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "labs" / "abstention-score" / "index.html"

EXPECTED_DESCRIPTION = "誤答0%でも、全問を保留しているかもしれません。回答率と分母を一緒に確認しましょう。"
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/labs/abstention-score/"
EXPECTED_THEME_COLOR = "#f4f6fa"


class _HeadCollector(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.titles = []
        self.metas = []
        self.links = []
        self._in_title = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self._in_title = True
            self.titles.append("")
        elif tag == "meta":
            self.metas.append(attrs)
        elif tag == "link":
            self.links.append(attrs)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.titles[-1] += data


class AbstentionScoreHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.parser = _HeadCollector()
        cls.parser.feed(TARGET.read_text(encoding="utf-8"))
        cls.parser.close()

    def _metas(self, key, value):
        return [m for m in self.parser.metas if m.get(key) == value]

    def _one_meta_content(self, key, value):
        found = self._metas(key, value)
        self.assertEqual(len(found), 1, f"{key}={value} must appear exactly once")
        return found[0].get("content")

    def _canonical(self):
        found = [l for l in self.parser.links if l.get("rel") == "canonical"]
        self.assertEqual(len(found), 1, "canonical must appear exactly once")
        return found[0].get("href")

    def test_title_exactly_one(self):
        self.assertEqual(len(self.parser.titles), 1)
        self.assertTrue(self.parser.titles[0].strip())

    def test_description(self):
        self.assertEqual(self._one_meta_content("name", "description"), EXPECTED_DESCRIPTION)

    def test_canonical(self):
        self.assertEqual(self._canonical(), EXPECTED_CANONICAL)

    def test_theme_color(self):
        self.assertEqual(self._one_meta_content("name", "theme-color"), EXPECTED_THEME_COLOR)

    def test_og_type(self):
        self.assertEqual(self._one_meta_content("property", "og:type"), "website")

    def test_og_title_matches_title(self):
        self.assertEqual(len(self.parser.titles), 1)
        self.assertEqual(self._one_meta_content("property", "og:title"), self.parser.titles[0])

    def test_og_description_matches_description(self):
        self.assertEqual(
            self._one_meta_content("property", "og:description"),
            self._one_meta_content("name", "description"),
        )

    def test_og_url_matches_canonical(self):
        self.assertEqual(self._one_meta_content("property", "og:url"), self._canonical())


if __name__ == "__main__":
    unittest.main()
