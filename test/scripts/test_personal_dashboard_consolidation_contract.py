"""Contract: /personal-dashboard is consolidated into the morning briefing."""

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
MAIN_DART = REPO_ROOT / "lib" / "main.dart"
CATALOG_DART = REPO_ROOT / "lib" / "data" / "home_tool_catalog.dart"


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def _route_case_body(source: str, route: str) -> str:
    """Return the text of a `case '<route>':` up to the next case/default."""
    match = re.search(
        r"case\s+'" + re.escape(route) + r"'\s*:(.*?)(?=\n\s*(?:case\s+'|default\s*:))",
        source,
        re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"route case {route!r} not found")
    return match.group(1)


def _catalog_entry(source: str, entry_id: str) -> str:
    """Return the HomeToolEntry(...) block whose id is entry_id."""
    match = re.search(
        r"HomeToolEntry\(\s*id:\s*'" + re.escape(entry_id) + r"'(.*?)\n    \),",
        source,
        re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"HomeToolEntry id {entry_id!r} not found")
    return match.group(1)


class PersonalDashboardConsolidationContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.main = _read(MAIN_DART)
        cls.catalog = _read(CATALOG_DART)

    def test_personal_dashboard_route_shows_morning_briefing(self):
        body = _route_case_body(self.main, "/personal-dashboard")
        self.assertIn("MorningBriefingPage()", body)
        self.assertNotIn("PersonalDashboardPage", body)

    def test_morning_briefing_route_still_exists(self):
        body = _route_case_body(self.main, "/morning-briefing")
        self.assertIn("MorningBriefingPage()", body)

    def test_no_personal_dashboard_page_reference_in_main(self):
        self.assertNotIn("PersonalDashboardPage", self.main)
        self.assertNotIn("personal_dashboard_page.dart", self.main)

    def test_no_personal_dashboard_page_reference_in_catalog(self):
        self.assertNotIn("PersonalDashboardPage", self.catalog)
        self.assertNotIn("personal_dashboard_page.dart", self.catalog)

    def test_catalog_has_no_personal_dashboard_entry(self):
        self.assertIsNone(
            re.search(r"id:\s*'personal-dashboard'", self.catalog),
            "catalog must not contain id 'personal-dashboard'",
        )

    def test_morning_briefing_entry_keywords(self):
        entry = _catalog_entry(self.catalog, "morning-briefing")
        keywords = re.search(r"keywords:\s*const\s*<String>\[(.*?)\]", entry, re.DOTALL)
        self.assertIsNotNone(keywords, "morning-briefing entry has no keywords")
        values = re.findall(r"'([^']*)'", keywords.group(1))
        for required in ("ダッシュボード", "習慣"):
            self.assertIn(required, values)
        for kept in ("朝会", "ブリーフィング", "優先順位"):
            self.assertIn(kept, values)


if __name__ == "__main__":
    unittest.main()
