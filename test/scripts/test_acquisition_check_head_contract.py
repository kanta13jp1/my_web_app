"""Head contract for web/labs/acquisition-check/index.html (title, description, canonical, theme-color, og:*)."""
import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "labs" / "acquisition-check" / "index.html"

EXPECTED_TITLE = "アクセス比較チェック | 自分株式会社"
EXPECTED_DESCRIPTION = (
    "アクセス数の変化を、期間・記録の抜け・比較ページ・日付の区切りから確かめます。"
    "入力データはブラウザー内で計算します。"
)
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/labs/acquisition-check/"
EXPECTED_THEME_COLOR = "#f3f6f2"


class HeadCollector(HTMLParser):
    """Collects title text, meta and link attributes that appear before <body>."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.titles = []
        self.metas = []
        self.links = []
        self._in_title = False
        self._in_body = False

    def handle_starttag(self, tag, attrs):
        if tag == "body":
            self._in_body = True
        if self._in_body:
            return
        attrs = dict(attrs)
        if tag == "title":
            self._in_title = True
            self.titles.append("")
        elif tag == "meta":
            self.metas.append(attrs)
        elif tag == "link":
            self.links.append(attrs)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.titles[-1] += data


class AcquisitionCheckHeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadCollector()
        cls.head.feed(TARGET.read_text(encoding="utf-8"))
        cls.head.close()

    def _metas(self, key, value):
        return [m for m in self.head.metas if m.get(key) == value]

    def _one_meta_content(self, key, value):
        found = self._metas(key, value)
        self.assertEqual(len(found), 1, f'{key}="{value}" must appear exactly once')
        return found[0].get("content")

    def _canonical(self):
        found = [l for l in self.head.links if l.get("rel") == "canonical"]
        self.assertEqual(len(found), 1, "canonical must appear exactly once")
        return found[0].get("href")

    def test_title_exactly_once(self):
        self.assertEqual(self.head.titles, [EXPECTED_TITLE])

    def test_description_exactly_once(self):
        self.assertEqual(self._one_meta_content("name", "description"), EXPECTED_DESCRIPTION)

    def test_canonical_exactly_once(self):
        self.assertEqual(self._canonical(), EXPECTED_CANONICAL)

    def test_theme_color_exactly_once(self):
        self.assertEqual(self._one_meta_content("name", "theme-color"), EXPECTED_THEME_COLOR)

    def test_og_type_website(self):
        self.assertEqual(self._one_meta_content("property", "og:type"), "website")

    def test_og_title_matches_title(self):
        self.assertEqual(self._one_meta_content("property", "og:title"), self.head.titles[0])

    def test_og_description_matches_description(self):
        self.assertEqual(
            self._one_meta_content("property", "og:description"),
            self._one_meta_content("name", "description"),
        )

    def test_og_url_matches_canonical(self):
        self.assertEqual(self._one_meta_content("property", "og:url"), self._canonical())


if __name__ == "__main__":
    unittest.main()
