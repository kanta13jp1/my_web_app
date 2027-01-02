import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/demos/cyber-rhythm-3d.html"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.titles = []
        self.canonicals = []
        self.meta = {}
        self.og = {}

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.in_head = True
        if not self.in_head:
            return

        attrs = dict(attrs)
        if tag == "title":
            self.in_title = True
            self.titles.append("")
        elif tag == "link":
            if "canonical" in (attrs.get("rel") or "").lower().split():
                self.canonicals.append(attrs.get("href"))
        elif tag == "meta":
            name = (attrs.get("name") or "").lower()
            self.meta.setdefault(name, []).append(attrs.get("content"))
            if "property" in attrs:
                self.og.setdefault(attrs["property"], []).append(attrs.get("content"))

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
        self.assertEqual(self.head.titles, ["CYBER RHYTHM 3D // Pure WebGL2 Rhythm Demo"])

    def test_description(self):
        self.assertEqual(
            self.head.meta.get("description"),
            ["CYBER RHYTHM 3D is a pure WebGL2 rhythm game demo with a 128 BPM note chart in a single HTML file."],
        )

    def test_canonical(self):
        self.assertEqual(
            self.head.canonicals,
            ["https://my-web-app-b67f4.web.app/labs/neon-showcase/demos/cyber-rhythm-3d.html"],
        )

    def test_theme_color(self):
        self.assertEqual(self.head.meta.get("theme-color"), ["#03050c"])

    def test_og_type(self):
        self.assertEqual(self.head.og.get("og:type"), ["website"])

    def test_og_title(self):
        self.assertEqual(self.head.og.get("og:title"), self.head.titles)

    def test_og_description(self):
        self.assertEqual(self.head.og.get("og:description"), self.head.meta["description"])

    def test_og_url(self):
        self.assertEqual(self.head.og.get("og:url"), self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
