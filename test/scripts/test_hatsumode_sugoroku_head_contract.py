from html.parser import HTMLParser
from pathlib import Path
import unittest


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/games/hatsumode-sugoroku/index.html"
TITLE = "はつもうで すごろく｜まいにち1本ゲーム Day 16"
DESCRIPTION = "まいにち1本ゲーム Day 16 のはつもうで すごろく。新年の初詣をテーマにしたブラウザゲームです。"
URL = "https://my-web-app-b67f4.web.app/games/hatsumode-sugoroku"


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
                value = (attrs.get(key) or "").lower()
                if value:
                    self.meta.setdefault((key, value), []).append(attrs.get("content"))

    def handle_data(self, data):
        if self.in_head and self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "head":
            self.in_head = False


class HeadContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, [TITLE])

    def test_description(self):
        self.assertEqual(self.head.meta.get(("name", "description"), []), [DESCRIPTION])

    def test_canonical(self):
        self.assertEqual(self.head.canonicals, [URL])

    def test_theme_color(self):
        self.assertEqual(self.head.meta.get(("name", "theme-color"), []), ["#7a1f1f"])

    def test_og_type(self):
        self.assertEqual(self.head.meta.get(("property", "og:type"), []), ["website"])

    def assert_og_matches(self, key, source):
        values = self.head.meta.get(("property", key), [])
        self.assertEqual(len(values), 1)
        self.assertEqual(values, source)

    def test_og_title(self):
        self.assert_og_matches("og:title", self.head.titles)

    def test_og_description(self):
        self.assert_og_matches("og:description", self.head.meta.get(("name", "description"), []))

    def test_og_url(self):
        self.assert_og_matches("og:url", self.head.canonicals)


if __name__ == "__main__":
    unittest.main()
