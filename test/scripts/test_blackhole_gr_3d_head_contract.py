import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/demos/blackhole-gr-3d.html"
TITLE = "GARGANTUA // Real-Time General Relativity Black Hole (Single HTML · 0 Polygons · Pure GLSL)"
DESCRIPTION = "GARGANTUA is a real-time general relativity black hole in a single HTML file, rendered with pure GLSL and zero polygons."
CANONICAL = "https://my-web-app-b67f4.web.app/labs/neon-showcase/demos/blackhole-gr-3d.html"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.titles = []
        self.names = {}
        self.properties = {}
        self.canonicals = []

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.in_head = True
        if not self.in_head:
            return

        attrs = dict(attrs)
        if tag == "title":
            self.in_title = True
            self.titles.append("")
        elif tag == "meta":
            for key, group in (("name", self.names), ("property", self.properties)):
                if attrs.get(key):
                    group.setdefault(attrs[key].lower(), []).append(attrs.get("content"))
        elif tag == "link" and "canonical" in (attrs.get("rel") or "").lower().split():
            self.canonicals.append(attrs.get("href"))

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
        self.assertEqual(self.head.titles, [TITLE])

    def test_description(self):
        self.assertEqual(self.head.names.get("description"), [DESCRIPTION])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])

    def test_theme_color(self):
        self.assertEqual(self.head.names.get("theme-color"), ["#010206"])

    def test_og_type(self):
        self.assertEqual(self.head.properties.get("og:type"), ["website"])

    def test_og_title(self):
        self.assertEqual(self.head.titles, [TITLE])
        self.assertEqual(self.head.properties.get("og:title"), self.head.titles)

    def test_og_description(self):
        descriptions = self.head.names.get("description")
        self.assertEqual(descriptions, [DESCRIPTION])
        self.assertEqual(self.head.properties.get("og:description"), descriptions)

    def test_og_url(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])
        self.assertEqual(self.head.properties.get("og:url"), self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
