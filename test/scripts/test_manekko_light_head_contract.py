import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/games/manekko-light/index.html"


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
            for key, values in (("name", self.names), ("property", self.properties)):
                if attrs.get(key):
                    values.setdefault(attrs[key].lower(), []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title" or tag == "head":
            self.in_title = False
        if tag == "head":
            self.in_head = False


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, ["まねっこライト | まいにち1本ゲーム Day 2"])

    def test_description(self):
        self.assertEqual(
            self.head.names.get("description"),
            ["まいにち1本ゲーム Day 2 のまねっこライト。ブラウザで遊べるミニゲームです。"],
        )

    def test_canonical(self):
        self.assertEqual(
            self.head.canonicals,
            ["https://my-web-app-b67f4.web.app/games/manekko-light"],
        )

    def test_theme_color(self):
        self.assertEqual(self.head.names.get("theme-color"), ["#141021"])

    def test_og_type(self):
        self.assertEqual(self.head.properties.get("og:type"), ["website"])

    def test_og_title(self):
        self.assertEqual(self.head.properties.get("og:title"), self.head.titles)

    def test_og_description(self):
        self.assertEqual(
            self.head.properties.get("og:description"),
            self.head.names.get("description", []),
        )

    def test_og_url(self):
        self.assertEqual(self.head.properties.get("og:url"), self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
