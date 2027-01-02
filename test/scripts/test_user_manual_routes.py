#!/usr/bin/env python3
"""Contract tests: USER_MANUAL.md stays in sync with web/sitemap.xml routes.

The manual was last updated 2026-01-08 and did not mention the major public
routes that sitemap.xml already listed. These tests pin the documented route
set to the sitemap so the manual cannot silently drift again.
"""

from __future__ import annotations

import datetime
import re
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
MANUAL_PATH = REPO_ROOT / "USER_MANUAL.md"
SITEMAP_PATH = REPO_ROOT / "web" / "sitemap.xml"

DOCUMENTED_ROUTES = (
    "/blog",
    "/games",
    "/shop",
    "/public-memos",
    "/ai-university",
    "/project-gantt",
    "/real-world-danshari",
    "/public-guitar-gallery",
    "/music/future-funk",
    "/privacy",
    "/terms",
)

MIN_LAST_UPDATED = datetime.date(2027, 1, 2)


def sitemap_routes() -> set[str]:
    text = SITEMAP_PATH.read_text(encoding="utf-8")
    routes = set()
    for loc in re.findall(r"<loc>([^<]+)</loc>", text):
        path = re.sub(r"^https?://[^/]+", "", loc.strip())
        routes.add(path or "/")
    return routes


class UserManualRoutesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.manual = MANUAL_PATH.read_text(encoding="utf-8-sig")

    def test_documented_routes_exist_in_sitemap(self) -> None:
        routes = sitemap_routes()
        for route in DOCUMENTED_ROUTES:
            with self.subTest(route=route):
                self.assertIn(route, routes)

    def test_documented_routes_are_in_manual(self) -> None:
        for route in DOCUMENTED_ROUTES:
            with self.subTest(route=route):
                self.assertIn(f"(`{route}`)", self.manual)

    def test_last_updated_is_not_stale(self) -> None:
        match = re.search(r"\*\*Last Updated:\*\*\s*(\d{4})-(\d{2})-(\d{2})", self.manual)
        self.assertIsNotNone(match, "Last Updated line missing from USER_MANUAL.md")
        updated = datetime.date(*(int(part) for part in match.groups()))
        self.assertGreaterEqual(updated, MIN_LAST_UPDATED)


if __name__ == "__main__":
    unittest.main()
