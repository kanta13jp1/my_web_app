"""Contract test: web/index.html Twitter Card attribution stays consistent."""

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
INDEX_HTML = REPO_ROOT / "web" / "index.html"

X_HANDLE = "@kanta13jp1"
X_PROFILE_URL = "https://x.com/kanta13jp1"


def _meta_contents(html: str, name: str) -> list[str]:
    """Return content values of <meta property|name="{name}" content="..."> tags."""
    pattern = re.compile(
        r'<meta\s+(?:property|name)="' + re.escape(name) + r'"\s+content="([^"]*)"\s*/?>'
    )
    return pattern.findall(html)


class IndexTwitterCardContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.html = INDEX_HTML.read_text(encoding="utf-8")

    def test_twitter_site_present_once(self) -> None:
        self.assertEqual(_meta_contents(self.html, "twitter:site"), [X_HANDLE])

    def test_twitter_creator_present_once(self) -> None:
        self.assertEqual(_meta_contents(self.html, "twitter:creator"), [X_HANDLE])

    def test_twitter_card_is_summary_large_image(self) -> None:
        self.assertIn("summary_large_image", _meta_contents(self.html, "twitter:card"))

    def test_organization_same_as_lists_x_profile(self) -> None:
        same_as = re.search(r'"sameAs"\s*:\s*\[(.*?)\]', self.html, re.DOTALL)
        self.assertIsNotNone(same_as, "Organization JSON-LD sameAs not found")
        self.assertIn(f'"{X_PROFILE_URL}"', same_as.group(1))


if __name__ == "__main__":
    unittest.main()
