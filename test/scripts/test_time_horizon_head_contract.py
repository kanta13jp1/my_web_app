import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/time-horizon/index.html"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.titles = []
        self.in_title = False
        self.metadata = {}
        self.canonicals = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self.titles.append("")
            self.in_title = True
        elif tag == "meta":
            for key in ("name", "property"):
                if attrs.get(key):
                    field = (key, attrs[key].lower())
                    self.metadata.setdefault(field, []).append(attrs.get("content"))
        elif tag == "link" and "canonical" in (attrs.get("rel") or "").lower().split():
            self.canonicals.append(attrs.get("href"))

    def handle_data(self, data):
        if self.in_title:
            self.titles[-1] += data

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False

    def values(self, name):
        key = "property" if name.startswith("og:") else "name"
        return self.metadata.get((key, name), [])


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = HeadParser()
        cls.page.feed(PAGE.read_text(encoding="utf-8"))
        cls.page.close()

    def test_title(self):
        self.assertEqual(self.page.titles, ["成功率で変わる時間指標 | 自分株式会社"])

    def test_description(self):
        self.assertEqual(self.page.values("description"), [
            "成功率を変えると時間の目安はどう変わるかを、合成曲線で試せる練習ページ。実際のAIの能力や納期を予測する道具ではありません。"
        ])

    def test_canonical(self):
        self.assertEqual(self.page.canonicals, [
            "https://my-web-app-b67f4.web.app/labs/time-horizon"
        ])

    def test_theme_color(self):
        self.assertEqual(self.page.values("theme-color"), ["#f4f6fa"])

    def test_og_type(self):
        self.assertEqual(self.page.values("og:type"), ["website"])

    def test_og_title(self):
        self.assertEqual(len(self.page.values("og:title")), 1)
        self.assertEqual(self.page.values("og:title"), self.page.titles)

    def test_og_description(self):
        self.assertEqual(len(self.page.values("og:description")), 1)
        self.assertEqual(self.page.values("og:description"), self.page.values("description"))

    def test_og_url(self):
        self.assertEqual(len(self.page.values("og:url")), 1)
        self.assertEqual(self.page.values("og:url"), self.page.canonicals)


if __name__ == "__main__":
    unittest.main()
