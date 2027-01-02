"""Head contract test for web/labs/astra-price-boundary/index.html (share metadata)."""
import unittest
from html.parser import HTMLParser
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "web" / "labs" / "astra-price-boundary" / "index.html"

EXPECTED_TITLE = "GPT-6 Astra 長文料金境界（272,000トークン）検証ツール"
EXPECTED_DESCRIPTION = "総入力 272,000 トークン（272K）を超えるとリクエスト全体の単価が切り替わる料金モデルを、整数演算で誤差なく再計算します。"
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/labs/astra-price-boundary/"
EXPECTED_THEME_COLOR = "#f4f6fa"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.titles = []
        self._in_title = False
        self.metas = []
        self.links = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self._in_title = True
            self.titles.append("")
        elif tag == "meta":
            self.metas.append(attrs)
        elif tag == "link":
            self.links.append(attrs)

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.titles[-1] += data


def parse():
    parser = HeadParser()
    parser.feed(TARGET.read_text(encoding="utf-8"))
    parser.close()
    return parser


class AstraPriceBoundaryHeadContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.p = parse()

    def _meta_contents(self, key, value):
        return [m.get("content") for m in self.p.metas if m.get(key) == value]

    def _single(self, values, label):
        self.assertEqual(len(values), 1, f"{label} must appear exactly once, got {values!r}")
        return values[0]

    def test_title(self):
        title = self._single(self.p.titles, "title")
        self.assertEqual(title.strip(), EXPECTED_TITLE)

    def test_description(self):
        desc = self._single(self._meta_contents("name", "description"), "meta description")
        self.assertEqual(desc, EXPECTED_DESCRIPTION)

    def test_canonical(self):
        hrefs = [l.get("href") for l in self.p.links if l.get("rel") == "canonical"]
        self.assertEqual(self._single(hrefs, "canonical"), EXPECTED_CANONICAL)

    def test_theme_color(self):
        color = self._single(self._meta_contents("name", "theme-color"), "theme-color")
        self.assertEqual(color, EXPECTED_THEME_COLOR)

    def test_og_type(self):
        self.assertEqual(self._single(self._meta_contents("property", "og:type"), "og:type"), "website")

    def test_og_title_matches_title(self):
        og_title = self._single(self._meta_contents("property", "og:title"), "og:title")
        self.assertEqual(og_title, self._single(self.p.titles, "title").strip())

    def test_og_description_matches_description(self):
        og_desc = self._single(self._meta_contents("property", "og:description"), "og:description")
        desc = self._single(self._meta_contents("name", "description"), "meta description")
        self.assertEqual(og_desc, desc)

    def test_og_url_matches_canonical(self):
        og_url = self._single(self._meta_contents("property", "og:url"), "og:url")
        hrefs = [l.get("href") for l in self.p.links if l.get("rel") == "canonical"]
        self.assertEqual(og_url, self._single(hrefs, "canonical"))


if __name__ == "__main__":
    unittest.main()
