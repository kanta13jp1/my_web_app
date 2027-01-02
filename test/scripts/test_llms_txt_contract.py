"""Contract test for web/llms.txt."""

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
LLMS_TXT = REPO_ROOT / "web" / "llms.txt"
BASE_URL = "https://my-web-app-b67f4.web.app/"
LINK_RE = re.compile(r"\[[^\]]+\]\(([^)\s]+)\)")
REQUIRED_URLS = (
    "https://my-web-app-b67f4.web.app/games",
    "https://my-web-app-b67f4.web.app/shop",
    "https://my-web-app-b67f4.web.app/music/future-funk",
    "https://my-web-app-b67f4.web.app/ai-university",
    "https://my-web-app-b67f4.web.app/ai-university-content",
)


class LlmsTxtContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = LLMS_TXT.read_text(encoding="utf-8")
        cls.urls = LINK_RE.findall(cls.text)

    def test_has_h1(self):
        self.assertTrue(
            any(line.startswith("# ") for line in self.text.splitlines()),
            "llms.txt must contain an H1 heading",
        )

    def test_required_urls_present_exactly_once(self):
        for url in REQUIRED_URLS:
            with self.subTest(url=url):
                self.assertEqual(self.urls.count(url), 1)

    def test_all_links_are_production_https(self):
        self.assertTrue(self.urls, "llms.txt must contain markdown links")
        for url in self.urls:
            with self.subTest(url=url):
                self.assertTrue(url.startswith(BASE_URL), url)

    def test_no_duplicate_urls(self):
        duplicates = sorted({url for url in self.urls if self.urls.count(url) > 1})
        self.assertEqual(duplicates, [])


if __name__ == "__main__":
    unittest.main()
