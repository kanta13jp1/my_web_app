import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/demos/blender-loop.html"
TITLE = "CRYSTAL KINETIC LOOP // Marble Elevator & Seesaw (Pure WebGL2)"
DESCRIPTION = "CRYSTAL KINETIC LOOP is a pure WebGL2 marble elevator and seesaw demo in a single HTML file."
CANONICAL = "https://my-web-app-b67f4.web.app/labs/neon-showcase/demos/blender-loop.html"
THEME_COLOR = "#040814"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.titles = []
        self.canonicals = []
        self.meta = {}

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
            for key in ("name", "property"):
                if attrs.get(key):
                    field = (key, attrs[key].lower())
                    self.meta.setdefault(field, []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "head":
            self.in_head = False

    def named(self, name):
        return self.meta.get(("name", name), [])

    def og(self, name):
        return self.meta.get(("property", "og:" + name), [])


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, [TITLE])

    def test_description(self):
        self.assertEqual(self.head.named("description"), [DESCRIPTION])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])

    def test_theme_color(self):
        self.assertEqual(self.head.named("theme-color"), [THEME_COLOR])

    def test_og_type(self):
        self.assertEqual(self.head.og("type"), ["website"])

    def test_og_title(self):
        self.assertEqual(len(self.head.og("title")), 1)
        self.assertEqual(self.head.og("title"), self.head.titles)

    def test_og_description(self):
        self.assertEqual(len(self.head.og("description")), 1)
        self.assertEqual(self.head.og("description"), self.head.named("description"))

    def test_og_url(self):
        self.assertEqual(len(self.head.og("url")), 1)
        self.assertEqual(self.head.og("url"), self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
