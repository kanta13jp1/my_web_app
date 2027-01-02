import unittest
from html.parser import HTMLParser
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "web/labs/neon-showcase/demos/dashboard-ui-4styles.html"
EXPECTED_TITLE = "Dashboard UI 4 Styles // AI Agent, Quant, EV Cockpit and SaaS Analytics"
EXPECTED_DESCRIPTION = "Dashboard UI 4 Styles is a single-HTML demo switching between AI agent control, quant terminal, EV cockpit OS and SaaS analytics dashboards."
EXPECTED_CANONICAL = "https://my-web-app-b67f4.web.app/labs/neon-showcase/demos/dashboard-ui-4styles.html"
EXPECTED_THEME_COLOR = "#06080f"


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_head = False
        self.title_parts = None
        self.titles = []
        self.links = []
        self.meta = []

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.in_head = True
        if not self.in_head:
            return

        if tag == "title":
            self.title_parts = []
        elif tag == "link":
            self.links.append(dict(attrs))
        elif tag == "meta":
            self.meta.append(dict(attrs))

    def handle_endtag(self, tag):
        if tag == "title" and self.title_parts is not None:
            self.titles.append("".join(self.title_parts))
            self.title_parts = None
        elif tag == "head":
            self.in_head = False
            self.title_parts = None

    def handle_data(self, data):
        if self.title_parts is not None:
            self.title_parts.append(data)

    def meta_contents(self, attribute, value):
        return [
            attrs.get("content")
            for attrs in self.meta
            if attrs.get(attribute) == value
        ]

    def canonical_urls(self):
        return [
            attrs.get("href")
            for attrs in self.links
            if "canonical" in (attrs.get("rel") or "").lower().split()
        ]


class HeadContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.head = HeadParser()
        cls.head.feed(PAGE.read_text(encoding="utf-8"))
        cls.head.close()

    def test_title(self):
        self.assertEqual(self.head.titles, [EXPECTED_TITLE])

    def test_description(self):
        self.assertEqual(
            self.head.meta_contents("name", "description"), [EXPECTED_DESCRIPTION]
        )

    def test_canonical(self):
        self.assertEqual(self.head.canonical_urls(), [EXPECTED_CANONICAL])

    def test_theme_color(self):
        self.assertEqual(
            self.head.meta_contents("name", "theme-color"), [EXPECTED_THEME_COLOR]
        )

    def test_og_type(self):
        self.assertEqual(self.head.meta_contents("property", "og:type"), ["website"])

    def test_og_title_matches_title(self):
        titles = self.head.titles
        self.assertEqual(len(titles), 1)
        self.assertEqual(self.head.meta_contents("property", "og:title"), titles)

    def test_og_description_matches_description(self):
        descriptions = self.head.meta_contents("name", "description")
        self.assertEqual(len(descriptions), 1)
        self.assertEqual(
            self.head.meta_contents("property", "og:description"), descriptions
        )

    def test_og_url_matches_canonical(self):
        urls = self.head.canonical_urls()
        self.assertEqual(len(urls), 1)
        self.assertEqual(self.head.meta_contents("property", "og:url"), urls)


if __name__ == "__main__":
    unittest.main()
