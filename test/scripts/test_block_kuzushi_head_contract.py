"""Contract test for web/games/block-kuzushi/index.html head metadata."""

import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "games" / "block-kuzushi" / "index.html"

EXPECTED_TITLE = "ブロックくずし | まいにち1本ゲーム Day 6"
EXPECTED_DESCRIPTION = (
    "パドルを動かしてボールを跳ね返し、ブロックを全部くずすとレベルクリア。"
    "ボールは3回まで落とせる、まいにち1本ゲーム Day 6のブロックくずし。"
)
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/games/block-kuzushi"
EXPECTED_THEME_COLOR = "#14102e"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.titles = []
        self.metas = []
        self.links = []
        self._in_title = False
        self._title_parts = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self._in_title = True
            self._title_parts = []
        elif tag == "meta":
            self.metas.append(attrs)
        elif tag == "link":
            self.links.append(attrs)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        if tag == "title" and self._in_title:
            self._in_title = False
            self.titles.append("".join(self._title_parts))

    def handle_data(self, data):
        if self._in_title:
            self._title_parts.append(data)


class BlockKuzushiHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        parser = HeadParser()
        parser.feed(TARGET.read_text(encoding="utf-8"))
        parser.close()
        cls.parser = parser

    def _meta_contents(self, key, value):
        return [m.get("content") for m in self.parser.metas if m.get(key) == value]

    def _single(self, values, label):
        self.assertEqual(len(values), 1, f"{label} must appear exactly once: {values}")
        return values[0]

    def _canonical(self):
        hrefs = [
            link.get("href")
            for link in self.parser.links
            if (link.get("rel") or "").lower() == "canonical"
        ]
        return self._single(hrefs, "canonical")

    def test_title(self):
        self.assertEqual(self._single(self.parser.titles, "title"), EXPECTED_TITLE)

    def test_description(self):
        description = self._single(self._meta_contents("name", "description"), "description")
        self.assertEqual(description, EXPECTED_DESCRIPTION)

    def test_canonical(self):
        self.assertEqual(self._canonical(), EXPECTED_CANONICAL)

    def test_theme_color(self):
        theme_color = self._single(self._meta_contents("name", "theme-color"), "theme-color")
        self.assertEqual(theme_color, EXPECTED_THEME_COLOR)

    def test_og_type(self):
        og_type = self._single(self._meta_contents("property", "og:type"), "og:type")
        self.assertEqual(og_type, "website")

    def test_og_title_matches_title(self):
        og_title = self._single(self._meta_contents("property", "og:title"), "og:title")
        self.assertEqual(og_title, self._single(self.parser.titles, "title"))

    def test_og_description_matches_description(self):
        og_description = self._single(
            self._meta_contents("property", "og:description"), "og:description"
        )
        description = self._single(self._meta_contents("name", "description"), "description")
        self.assertEqual(og_description, description)

    def test_og_url_matches_canonical(self):
        og_url = self._single(self._meta_contents("property", "og:url"), "og:url")
        self.assertEqual(og_url, self._canonical())


if __name__ == "__main__":
    unittest.main()
