import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/demos/fsd-lidar-3d.html"
TITLE = "DRIVE AI // 3D FSD & LiDAR Perception Studio (Single HTML · Pure WebGL2)"
DESCRIPTION = "DRIVE AI is a pure WebGL2 studio demo of 64-channel LiDAR perception, occupancy voxels, cut-in emergency avoidance and full sensor fusion."
CANONICAL = "https://my-web-app-b67f4.web.app/labs/neon-showcase/demos/fsd-lidar-3d.html"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.in_title = False
        self.values = {}

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.in_head = True
        if not self.in_head:
            return

        attrs = dict(attrs)
        if tag == "title":
            self.in_title = True
            self.values.setdefault("title", []).append("")
        elif tag == "link" and "canonical" in (attrs.get("rel") or "").lower().split():
            self.values.setdefault("canonical", []).append(attrs.get("href"))
        elif tag == "meta":
            name = (attrs.get("name") or "").lower()
            prop = (attrs.get("property") or "").lower()
            if name in ("description", "theme-color"):
                self.values.setdefault(name, []).append(attrs.get("content"))
            if prop.startswith("og:"):
                self.values.setdefault(prop, []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_title:
            self.values["title"][-1] += data

    def handle_endtag(self, tag):
        if tag == "title" or tag == "head":
            self.in_title = False
        if tag == "head":
            self.in_head = False


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        parser = HeadParser()
        parser.feed(PAGE.read_text(encoding="utf-8"))
        parser.close()
        cls.values = parser.values

    def single(self, key):
        values = self.values.get(key, [])
        self.assertEqual(len(values), 1, key)
        return values[0]

    def test_title(self):
        self.assertEqual(self.single("title"), TITLE)

    def test_description(self):
        self.assertEqual(self.single("description"), DESCRIPTION)

    def test_canonical(self):
        self.assertEqual(self.single("canonical"), CANONICAL)

    def test_theme_color(self):
        self.assertEqual(self.single("theme-color"), "#030712")

    def test_og_type(self):
        self.assertEqual(self.single("og:type"), "website")

    def test_og_title(self):
        self.assertEqual(self.single("og:title"), self.single("title"))

    def test_og_description(self):
        self.assertEqual(self.single("og:description"), self.single("description"))

    def test_og_url(self):
        self.assertEqual(self.single("og:url"), self.single("canonical"))


if __name__ == "__main__":
    unittest.main()
