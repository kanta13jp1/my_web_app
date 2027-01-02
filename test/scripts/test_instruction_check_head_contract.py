"""Head contract for web/labs/instruction-check/index.html (share metadata)."""

import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "labs" / "instruction-check" / "index.html"

EXPECTED_DESCRIPTION = "CLAUDE.mdとAGENTS.mdに置く目印を例に、何を比べるか、結果から何が分かるかを説明します。AIの返答を貼り付けて照合できます。"
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/labs/instruction-check/"
EXPECTED_THEME_COLOR = "#f4f6fa"


class HeadCollector(HTMLParser):
    def __init__(self):
        super().__init__()
        self.titles = []
        self.metas = []
        self.links = []
        self._in_title = False
        self._title_buf = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self._in_title = True
            self._title_buf = []
        elif tag == "meta":
            self.metas.append(attrs)
        elif tag == "link":
            self.links.append(attrs)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        if tag == "title" and self._in_title:
            self._in_title = False
            self.titles.append("".join(self._title_buf))

    def handle_data(self, data):
        if self._in_title:
            self._title_buf.append(data)


class InstructionCheckHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        parser = HeadCollector()
        parser.feed(TARGET.read_text(encoding="utf-8"))
        parser.close()
        cls.parser = parser

    def _meta_values(self, key, value):
        return [m.get("content") for m in self.parser.metas if m.get(key) == value]

    def _one(self, values, label):
        self.assertEqual(len(values), 1, f"{label} must appear exactly once: {values!r}")
        return values[0]

    def _title(self):
        return self._one(self.parser.titles, "title")

    def _description(self):
        return self._one(self._meta_values("name", "description"), "meta description")

    def _canonical(self):
        hrefs = [l.get("href") for l in self.parser.links if l.get("rel") == "canonical"]
        return self._one(hrefs, "link canonical")

    def test_title_exactly_one(self):
        self.assertTrue(self._title().strip())

    def test_description(self):
        self.assertEqual(self._description(), EXPECTED_DESCRIPTION)

    def test_canonical(self):
        self.assertEqual(self._canonical(), EXPECTED_CANONICAL)

    def test_theme_color(self):
        value = self._one(self._meta_values("name", "theme-color"), "meta theme-color")
        self.assertEqual(value, EXPECTED_THEME_COLOR)

    def test_og_type(self):
        self.assertEqual(self._one(self._meta_values("property", "og:type"), "og:type"), "website")

    def test_og_title_matches_title(self):
        self.assertEqual(self._one(self._meta_values("property", "og:title"), "og:title"), self._title())

    def test_og_description_matches_description(self):
        value = self._one(self._meta_values("property", "og:description"), "og:description")
        self.assertEqual(value, self._description())

    def test_og_url_matches_canonical(self):
        self.assertEqual(self._one(self._meta_values("property", "og:url"), "og:url"), self._canonical())


if __name__ == "__main__":
    unittest.main()
