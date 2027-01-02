import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "labs" / "acquisition-check" / "index.html"

EXPECTED_TITLE = "アクセス比較チェック | 自分株式会社"
EXPECTED_DESCRIPTION = "アクセス数の変化を、期間・記録の抜け・比較ページ・日付の区切りから確かめます。入力データはブラウザー内で計算します。"
EXPECTED_URL = "https://my-web-app-b67f4.web.app/labs/acquisition-check/"
EXPECTED_THEME_COLOR = "#f3f6f2"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.titles = []
        self.metas = []
        self.links = []
        self._in_title = False
        self._title_text = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self._in_title = True
            self._title_text = []
        elif tag == "meta":
            self.metas.append(attrs)
        elif tag == "link":
            self.links.append(attrs)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_data(self, data):
        if self._in_title:
            self._title_text.append(data)

    def handle_endtag(self, tag):
        if tag == "title" and self._in_title:
            self.titles.append("".join(self._title_text))
            self._in_title = False


def parse():
    parser = HeadParser()
    parser.feed(TARGET.read_text(encoding="utf-8"))
    parser.close()
    return parser


class AcquisitionCheckHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.doc = parse()

    def metas_by(self, key, value):
        return [m for m in self.doc.metas if m.get(key) == value]

    def single_content(self, key, value):
        found = self.metas_by(key, value)
        self.assertEqual(len(found), 1, f'{key}="{value}" must appear exactly once')
        return found[0].get("content")

    def canonical_href(self):
        found = [l for l in self.doc.links if l.get("rel") == "canonical"]
        self.assertEqual(len(found), 1, "canonical must appear exactly once")
        return found[0].get("href")

    def test_title(self):
        self.assertEqual(self.doc.titles, [EXPECTED_TITLE])

    def test_description(self):
        self.assertEqual(self.single_content("name", "description"), EXPECTED_DESCRIPTION)

    def test_canonical(self):
        self.assertEqual(self.canonical_href(), EXPECTED_URL)

    def test_theme_color(self):
        self.assertEqual(self.single_content("name", "theme-color"), EXPECTED_THEME_COLOR)

    def test_og_type(self):
        self.assertEqual(self.single_content("property", "og:type"), "website")

    def test_og_title_matches_title(self):
        self.assertEqual(len(self.doc.titles), 1)
        self.assertEqual(self.single_content("property", "og:title"), self.doc.titles[0])

    def test_og_description_matches_description(self):
        self.assertEqual(
            self.single_content("property", "og:description"),
            self.single_content("name", "description"),
        )

    def test_og_url_matches_canonical(self):
        self.assertEqual(self.single_content("property", "og:url"), self.canonical_href())


if __name__ == "__main__":
    unittest.main()
