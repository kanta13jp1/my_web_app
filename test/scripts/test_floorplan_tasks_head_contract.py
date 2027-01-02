"""Head contract for web/labs/floorplan-tasks/index.html (canonical, theme-color, OGP)."""

import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "labs" / "floorplan-tasks" / "index.html"

CANONICAL_URL = "https://my-web-app-b67f4.web.app/labs/floorplan-tasks/"
THEME_COLOR = "#10191c"


class _HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.titles = []
        self.links = []
        self.metas = []

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.in_head = True
        elif not self.in_head:
            return
        elif tag == "title":
            self.in_title = True
            self.titles.append("")
        elif tag == "link":
            self.links.append(dict(attrs))
        elif tag == "meta":
            self.metas.append(dict(attrs))

    def handle_endtag(self, tag):
        if tag == "head":
            self.in_head = False
        elif tag == "title":
            self.in_title = False

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data


class FloorplanTasksHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.parser = _HeadParser()
        cls.parser.feed(TARGET.read_text(encoding="utf-8"))
        cls.parser.close()

    def _links(self, rel):
        return [l for l in self.parser.links if l.get("rel") == rel]

    def _metas(self, key, value):
        return [m for m in self.parser.metas if m.get(key) == value]

    def _single_content(self, key, value):
        found = self._metas(key, value)
        self.assertEqual(len(found), 1, f"{key}={value} must appear exactly once")
        return found[0].get("content")

    def test_title_exactly_once(self):
        self.assertEqual(len(self.parser.titles), 1)
        self.assertTrue(self.parser.titles[0].strip())

    def test_canonical_exactly_once(self):
        canonicals = self._links("canonical")
        self.assertEqual(len(canonicals), 1)
        self.assertEqual(canonicals[0].get("href"), CANONICAL_URL)

    def test_theme_color_exactly_once(self):
        self.assertEqual(self._single_content("name", "theme-color"), THEME_COLOR)

    def test_og_type_exactly_once(self):
        self.assertEqual(self._single_content("property", "og:type"), "website")

    def test_og_title_matches_title(self):
        self.assertEqual(
            self._single_content("property", "og:title"), self.parser.titles[0].strip()
        )

    def test_og_description_matches_description(self):
        description = self._single_content("name", "description")
        self.assertTrue(description)
        self.assertEqual(self._single_content("property", "og:description"), description)

    def test_og_url_matches_canonical(self):
        canonicals = self._links("canonical")
        self.assertEqual(len(canonicals), 1)
        self.assertEqual(
            self._single_content("property", "og:url"), canonicals[0].get("href")
        )


if __name__ == "__main__":
    unittest.main()
