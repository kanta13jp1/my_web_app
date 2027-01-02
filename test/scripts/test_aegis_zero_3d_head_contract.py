import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/demos/aegis-zero-3d.html"
TITLE = "AEGIS ZERO // Playable 3D Orbital Boss Raid (Single HTML · Pure WebGL2)"
DESCRIPTION = "AEGIS ZERO is a playable 3D orbital boss raid in a single HTML file, rendered with pure WebGL2."
CANONICAL = "https://my-web-app-b67f4.web.app/labs/neon-showcase/demos/aegis-zero-3d.html"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.titles = []
        self.meta = {}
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
            for key in ("name", "property"):
                field = (attrs.get(key) or "").lower()
                if field:
                    self.meta.setdefault((key, field), []).append(attrs.get("content"))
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
            self.in_title = False


class HeadContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, [TITLE])

    def test_description(self):
        self.assertEqual(self.head.meta.get(("name", "description")), [DESCRIPTION])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])

    def test_theme_color(self):
        self.assertEqual(self.head.meta.get(("name", "theme-color")), ["#02050d"])

    def test_og_type(self):
        self.assertEqual(self.head.meta.get(("property", "og:type")), ["website"])

    def test_og_title(self):
        self.assertEqual(self.head.titles, [TITLE])
        self.assertEqual(self.head.meta.get(("property", "og:title")), self.head.titles)

    def test_og_description(self):
        descriptions = self.head.meta.get(("name", "description"))
        self.assertEqual(descriptions, [DESCRIPTION])
        self.assertEqual(self.head.meta.get(("property", "og:description")), descriptions)

    def test_og_url(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])
        self.assertEqual(self.head.meta.get(("property", "og:url")), self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
