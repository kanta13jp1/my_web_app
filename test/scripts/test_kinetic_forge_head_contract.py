import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/kinetic-forge/index.html"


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
        if tag == "title":
            self.in_title = False
        elif tag == "head":
            self.in_head = False


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, ["KINETIC FORGE — 一筆から、動きが生まれる。"])

    def test_description(self):
        self.assertEqual(self.head.names.get("description"), [
            "坂を描く。球を放つ。失敗を、次のアイデアへ。線を描いて、球をリングへ導くインタラクティブ実習。"
        ])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [
            "https://my-web-app-b67f4.web.app/labs/kinetic-forge/"
        ])

    def test_theme_color(self):
        self.assertEqual(self.head.names.get("theme-color"), ["#0c1118"])

    def test_og_type(self):
        self.assertEqual(self.head.properties.get("og:type"), ["website"])

    def test_og_title(self):
        self.assertEqual(self.head.properties.get("og:title"), self.head.titles)

    def test_og_description(self):
        self.assertEqual(self.head.properties.get("og:description"), self.head.names.get("description", []))

    def test_og_url(self):
        self.assertEqual(self.head.properties.get("og:url"), self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
