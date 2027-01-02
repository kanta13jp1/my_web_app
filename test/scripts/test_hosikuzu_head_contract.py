import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/games/hosikuzu/index.html"
TITLE = "ほしくずキャッチ | まいにち1本ゲーム Day 1"
DESCRIPTION = "落ちてくる星をかごでキャッチする反射ゲーム。金の星は+30点、爆弾と取りこぼしに注意。オンラインランキングつき。まいにち1本ゲーム Day 1。"
CANONICAL = "https://my-web-app-b67f4.web.app/games/hosikuzu"
THEME_COLOR = "#0b1026"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.titles = []
        self.canonicals = []
        self.names = {}
        self.properties = {}

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.in_head = True
        if not self.in_head:
            return
        attrs = dict(attrs)
        if tag == "title":
            self.in_title = True
            self.titles.append("")
        elif tag == "link" and "canonical" in (attrs.get("rel") or "").lower().split():
            self.canonicals.append(attrs.get("href"))
        elif tag == "meta":
            for attr, values in (("name", self.names), ("property", self.properties)):
                if attrs.get(attr):
                    values.setdefault(attrs[attr].lower(), []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "head":
            self.in_head = False
        if tag in ("title", "head"):
            self.in_title = False


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, [TITLE])

    def test_description(self):
        self.assertEqual(self.head.names.get("description"), [DESCRIPTION])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])

    def test_theme_color(self):
        self.assertEqual(self.head.names.get("theme-color"), [THEME_COLOR])

    def test_og_type(self):
        self.assertEqual(self.head.properties.get("og:type"), ["website"])

    def assert_og_matches(self, key, expected):
        values = self.head.properties.get(key, [])
        self.assertEqual(len(values), 1)
        self.assertEqual(values, expected)

    def test_og_title(self):
        self.assert_og_matches("og:title", self.head.titles)

    def test_og_description(self):
        self.assert_og_matches("og:description", self.head.names.get("description"))

    def test_og_url(self):
        self.assert_og_matches("og:url", self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
