import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/index.html"
TITLE = "Gemini 4 作品館 · NEON SHOWCASE | my_web_app"
DESCRIPTION = "外部ライブラリ・3Dモデル素材ゼロの単一HTMLライブ作品全32本をブラウザ上でライブ体験できる Gemini 4 作品館。"
CANONICAL = "https://my-web-app-b67f4.web.app/labs/neon-showcase"
THEME_COLOR = "#050811"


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
            if attrs.get("name"):
                self.names.setdefault(attrs["name"].lower(), []).append(attrs.get("content"))
            if attrs.get("property"):
                self.properties.setdefault(attrs["property"], []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "head":
            self.in_head = False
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

    def test_og_title(self):
        self.assertEqual(self.head.properties.get("og:title"), [TITLE])
        self.assertEqual(self.head.properties["og:title"], self.head.titles)

    def test_og_description(self):
        self.assertEqual(self.head.properties.get("og:description"), [DESCRIPTION])
        self.assertEqual(self.head.properties["og:description"], self.head.names.get("description"))

    def test_og_url(self):
        self.assertEqual(self.head.properties.get("og:url"), [CANONICAL])
        self.assertEqual(self.head.properties["og:url"], self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
