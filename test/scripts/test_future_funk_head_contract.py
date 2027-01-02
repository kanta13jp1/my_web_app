import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/music/future-funk/index.html"
TITLE = "Future Funk — All Code & Sample Based | my_web_app"
DESCRIPTION = "127BPM Future FunkをWebAudioでコード生成再生。著作物サンプル不使用、DAWタイムライン表示付き。"
CANONICAL = "https://my-web-app-b67f4.web.app/music/future-funk"
THEME_COLOR = "#14101f"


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
            for attr in ("name", "property"):
                key = (attr, (attrs.get(attr) or "").lower())
                self.meta.setdefault(key, []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "head":
            self.in_head = False

    def values(self, key):
        attr = "property" if key.startswith("og:") else "name"
        return self.meta.get((attr, key), [])


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, [TITLE])

    def test_description(self):
        self.assertEqual(self.head.values("description"), [DESCRIPTION])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [CANONICAL])

    def test_theme_color(self):
        self.assertEqual(self.head.values("theme-color"), [THEME_COLOR])

    def test_og_type(self):
        self.assertEqual(self.head.values("og:type"), ["website"])

    def test_og_title(self):
        self.assertEqual(self.head.values("og:title"), self.head.titles)
        self.assertEqual(len(self.head.titles), 1)

    def test_og_description(self):
        descriptions = self.head.values("description")
        self.assertEqual(self.head.values("og:description"), descriptions)
        self.assertEqual(len(descriptions), 1)

    def test_og_url(self):
        self.assertEqual(self.head.values("og:url"), self.head.canonicals)
        self.assertEqual(len(self.head.canonicals), 1)


if __name__ == "__main__":
    unittest.main()
