import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/guitar-pro-studio/index.html"
TITLE = "Guitar Pro / SMuFL スタジオ（alphaTab）"
DESCRIPTION = "Guitar Pro / SMuFL スタジオ（alphaTab）。オリジナル練習曲の譜面表示・再生と、個人のGuitar Pro・MusicXML・AlphaTexファイルのブラウザ内非公開表示・再生ができる実験ページ。"
CANONICAL = "https://my-web-app-b67f4.web.app/labs/guitar-pro-studio"
THEME_COLOR = "#0a0a0a"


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
        attributes = dict(attrs)
        if tag == "title":
            self.titles.append("")
            self.in_title = True
        elif tag == "link":
            if "canonical" in (attributes.get("rel") or "").lower().split():
                self.canonicals.append(attributes.get("href"))
        elif tag == "meta":
            for key, values in (("name", self.names), ("property", self.properties)):
                if attributes.get(key):
                    name = attributes[key].lower()
                    values.setdefault(name, []).append(attributes.get("content"))

    def handle_data(self, data):
        if self.in_head and self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "head":
            self.in_head = False


class GuitarProStudioHeadContract(unittest.TestCase):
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

    def assert_single_match(self, key, source):
        self.assertEqual(len(source), 1)
        self.assertEqual(self.head.properties.get(key), source)

    def test_og_title(self):
        self.assert_single_match("og:title", self.head.titles)

    def test_og_description(self):
        self.assert_single_match("og:description", self.head.names.get("description", []))

    def test_og_url(self):
        self.assert_single_match("og:url", self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
