"""Contract test for web/robots.txt.

Guards the crawl policy: public sections stay crawlable, private app routes
stay blocked, the sitemap is advertised once, and no directive is duplicated
or accidentally blocks the whole site.
"""

import unittest
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ROBOTS_PATH = ROOT / "web" / "robots.txt"

SITEMAP_URL = "https://my-web-app-b67f4.web.app/sitemap.xml"
REQUIRED_ALLOW = ("/blog", "/games", "/shop")
REQUIRED_DISALLOW = ("/admin", "/settings", "/home")


def parse_robots(text):
    """Return (directive, value) pairs, ignoring blank lines and comments.

    Directive names are lower-cased (robots.txt field names are
    case-insensitive); values keep their original case.
    """
    directives = []
    for raw_line in text.splitlines():
        line = raw_line.split("#", 1)[0].strip()
        if not line or ":" not in line:
            continue
        name, value = line.split(":", 1)
        directives.append((name.strip().lower(), value.strip()))
    return directives


class RobotsTxtContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directives = parse_robots(ROBOTS_PATH.read_text(encoding="utf-8"))

    def values(self, name):
        return [value for directive, value in self.directives if directive == name]

    def test_single_wildcard_user_agent_group(self):
        self.assertEqual(self.values("user-agent").count("*"), 1)

    def test_single_sitemap_with_expected_url(self):
        self.assertEqual(self.values("sitemap"), [SITEMAP_URL])

    def test_public_sections_allowed_exactly_once(self):
        allows = Counter(self.values("allow"))
        for path in REQUIRED_ALLOW:
            with self.subTest(path=path):
                self.assertEqual(allows[path], 1)

    def test_private_routes_disallowed_exactly_once(self):
        disallows = Counter(self.values("disallow"))
        for path in REQUIRED_DISALLOW:
            with self.subTest(path=path):
                self.assertEqual(disallows[path], 1)

    def test_no_duplicate_allow_or_disallow(self):
        counts = Counter(
            (directive, value)
            for directive, value in self.directives
            if directive in ("allow", "disallow")
        )
        duplicates = sorted(f"{d}: {v}" for (d, v), n in counts.items() if n > 1)
        self.assertEqual(duplicates, [])

    def test_site_root_not_disallowed(self):
        self.assertNotIn("/", self.values("disallow"))


if __name__ == "__main__":
    unittest.main()
