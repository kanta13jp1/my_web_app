"""Contract test: web/robots.txt stays consistent with web/sitemap.xml."""

import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import urlsplit

REPO_ROOT = Path(__file__).resolve().parents[2]
ROBOTS_TXT = REPO_ROOT / "web" / "robots.txt"
SITEMAP_XML = REPO_ROOT / "web" / "sitemap.xml"

SITEMAP_URL = "https://my-web-app-b67f4.web.app/sitemap.xml"
LEGAL_PATHS = ("/privacy", "/terms", "/tokusho")
SITEMAP_NS = "{http://www.sitemaps.org/schemas/sitemap/0.9}"


def _directives(robots: str, key: str) -> list[str]:
    values = []
    for line in robots.splitlines():
        line = line.split("#", 1)[0].strip()
        if ":" not in line:
            continue
        field, value = line.split(":", 1)
        if field.strip().lower() == key.lower():
            values.append(value.strip())
    return values


class RobotsSitemapContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.robots = ROBOTS_TXT.read_text(encoding="utf-8")
        root = ET.parse(SITEMAP_XML).getroot()
        cls.sitemap_paths = [
            urlsplit(loc.text.strip()).path or "/"
            for loc in root.iter(f"{SITEMAP_NS}loc")
            if loc.text
        ]

    def test_legal_pages_allowed_exactly_once(self) -> None:
        allows = _directives(self.robots, "Allow")
        for path in LEGAL_PATHS:
            with self.subTest(path=path):
                self.assertEqual(allows.count(path), 1)

    def test_sitemap_directive(self) -> None:
        self.assertEqual(_directives(self.robots, "Sitemap"), [SITEMAP_URL])

    def test_sitemap_has_urls(self) -> None:
        self.assertGreaterEqual(len(self.sitemap_paths), 1)

    def test_no_disallow_blocks_sitemap_url(self) -> None:
        disallows = [d for d in _directives(self.robots, "Disallow") if d]
        for path in self.sitemap_paths:
            for rule in disallows:
                with self.subTest(path=path, rule=rule):
                    self.assertFalse(
                        path.startswith(rule),
                        f"Disallow: {rule} blocks sitemap URL path {path}",
                    )


if __name__ == "__main__":
    unittest.main()
