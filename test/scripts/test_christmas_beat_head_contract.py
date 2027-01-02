"""Head (SEO / display) contract test for web/games/christmas-beat/index.html."""

import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "games" / "christmas-beat" / "index.html"

EXPECTED_TITLE = "クリスマスビート | まいにち1本ゲーム Day 9"
EXPECTED_DESCRIPTION = "音符が判定ラインに来たらそのレーンをタップするリズムゲーム。キー D F J K でも遊べます。まいにち1本ゲーム Day 9。"
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/games/christmas-beat"
EXPECTED_THEME_COLOR = "#14081f"


class _HeadParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.titles = []
        self.metas = []
        self.links = []
        self._in_title = False
        self._title_buf = []

    def handle_starttag(self, tag, attrs):
        attrs = {k: (v if v is not None else "") for k, v in attrs}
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


def _parse():
    parser = _HeadParser()
    parser.feed(TARGET.read_text(encoding="utf-8"))
    parser.close()
    return parser


def _metas_by(parser, key, value):
    return [m for m in parser.metas if m.get(key, "").lower() == value]


class ChristmasBeatHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.p = _parse()

    def _single_meta_content(self, key, value):
        found = _metas_by(self.p, key, value)
        self.assertEqual(len(found), 1, f"{key}={value} count")
        return found[0].get("content")

    def test_title_exactly_one(self):
        self.assertEqual(self.p.titles, [EXPECTED_TITLE])

    def test_description_exactly_one(self):
        self.assertEqual(self._single_meta_content("name", "description"), EXPECTED_DESCRIPTION)

    def test_canonical_exactly_one(self):
        found = [l for l in self.p.links if l.get("rel", "").lower() == "canonical"]
        self.assertEqual(len(found), 1, "canonical count")
        self.assertEqual(found[0].get("href"), EXPECTED_CANONICAL)

    def test_theme_color_exactly_one(self):
        self.assertEqual(self._single_meta_content("name", "theme-color"), EXPECTED_THEME_COLOR)

    def test_og_type_website_exactly_one(self):
        self.assertEqual(self._single_meta_content("property", "og:type"), "website")

    def test_og_title_matches_title(self):
        self.assertEqual(len(self.p.titles), 1)
        self.assertEqual(self._single_meta_content("property", "og:title"), self.p.titles[0])

    def test_og_description_matches_description(self):
        desc = self._single_meta_content("name", "description")
        self.assertEqual(self._single_meta_content("property", "og:description"), desc)

    def test_og_url_matches_canonical(self):
        found = [l for l in self.p.links if l.get("rel", "").lower() == "canonical"]
        self.assertEqual(len(found), 1, "canonical count")
        self.assertEqual(self._single_meta_content("property", "og:url"), found[0].get("href"))


if __name__ == "__main__":
    unittest.main()
