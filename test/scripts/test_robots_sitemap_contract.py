"""Contract test: web/robots.txt stays consistent with web/sitemap.xml."""

import re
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


def _rule_matches(pattern: str, path: str) -> bool:
    """Match a robots.txt path pattern: `*` is any sequence, trailing `$` anchors."""
    anchored = pattern.endswith("$")
    if anchored:
        pattern = pattern[:-1]
    regex = ".*".join(re.escape(part) for part in pattern.split("*"))
    if anchored:
        regex += "$"
    return re.match(regex, path) is not None


def _winning_rule(
    allows: list[str], disallows: list[str], path: str
) -> tuple[str, str] | None:
    """Return the (directive, pattern) deciding `path`; longest match wins, Allow on tie."""
    best = None
    for directive, patterns in (("Allow", allows), ("Disallow", disallows)):
        for pattern in patterns:
            if not pattern or not _rule_matches(pattern, path):
                continue
            if best is None or len(pattern) > len(best[1]):
                best = (directive, pattern)
    return best


def _is_blocked(allows: list[str], disallows: list[str], path: str) -> bool:
    winner = _winning_rule(allows, disallows, path)
    return winner is not None and winner[0] == "Disallow"


def _robots_target(url: str) -> str:
    """Return the robots.txt match target for `url`: path plus `?query` when present."""
    parts = urlsplit(url)
    target = parts.path or "/"
    if parts.query:
        target += "?" + parts.query
    return target


def _sitemap_targets(sitemap_xml: str) -> list[str]:
    root = ET.fromstring(sitemap_xml)
    return [
        _robots_target(loc.text.strip())
        for loc in root.iter(f"{SITEMAP_NS}loc")
        if loc.text
    ]


class RobotsMatcherTest(unittest.TestCase):
    def test_wildcard_disallow_blocks(self) -> None:
        self.assertTrue(_is_blocked([], ["/*/private"], "/blog/private"))
        self.assertTrue(_is_blocked([], ["/*.json"], "/data/feed.json"))
        self.assertFalse(_is_blocked([], ["/*/private"], "/private"))

    def test_end_anchor(self) -> None:
        self.assertTrue(_is_blocked([], ["/blog$"], "/blog"))
        self.assertFalse(_is_blocked([], ["/blog$"], "/blog/post"))
        self.assertTrue(_is_blocked([], ["/*.php$"], "/index.php"))
        self.assertFalse(_is_blocked([], ["/*.php$"], "/index.php?x=1"))

    def test_prefix_match_without_wildcards(self) -> None:
        self.assertTrue(_is_blocked([], ["/admin"], "/admin-feedback"))
        self.assertFalse(_is_blocked([], ["/admin"], "/home/admin"))

    def test_longer_allow_overrides_shorter_disallow(self) -> None:
        self.assertFalse(_is_blocked(["/blog/public"], ["/blog"], "/blog/public/a"))
        self.assertTrue(_is_blocked(["/blog/public"], ["/blog"], "/blog/private"))

    def test_longer_disallow_overrides_shorter_allow(self) -> None:
        self.assertTrue(_is_blocked(["/"], ["/home"], "/home"))

    def test_tie_allow_wins(self) -> None:
        self.assertFalse(_is_blocked(["/page"], ["/page"], "/page"))
        self.assertFalse(_is_blocked(["/a*"], ["/*b"], "/ab"))

    def test_empty_disallow_blocks_nothing(self) -> None:
        self.assertFalse(_is_blocked([], [""], "/anything"))

    def test_query_specific_disallow(self) -> None:
        target = _robots_target(
            "https://my-web-app-b67f4.web.app/shop/product?product_id=secret"
        )
        other = _robots_target(
            "https://my-web-app-b67f4.web.app/shop/product?product_id=public"
        )
        for pattern in ("/shop/product?product_id=secret", "/*?product_id=secret"):
            with self.subTest(pattern=pattern):
                self.assertTrue(_is_blocked(["/shop"], [pattern], target))
                self.assertFalse(_is_blocked(["/shop"], [pattern], other))


class SitemapTargetTest(unittest.TestCase):
    def test_robots_target_keeps_query(self) -> None:
        self.assertEqual(
            _robots_target("https://example.com/shop/product?product_id=a&x=1"),
            "/shop/product?product_id=a&x=1",
        )
        self.assertEqual(_robots_target("https://example.com/blog"), "/blog")
        self.assertEqual(_robots_target("https://example.com"), "/")
        self.assertEqual(_robots_target("https://example.com?x=1"), "/?x=1")

    def test_sitemap_targets_keep_query(self) -> None:
        sitemap = (
            '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'
            "<url><loc>https://example.com/</loc></url>"
            "<url><loc> https://example.com/shop/product?product_id=secret </loc></url>"
            "<url><loc>https://example.com/p?a=1&amp;b=2</loc></url>"
            "</urlset>"
        )
        self.assertEqual(
            _sitemap_targets(sitemap),
            ["/", "/shop/product?product_id=secret", "/p?a=1&b=2"],
        )


class RobotsSitemapContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.robots = ROBOTS_TXT.read_text(encoding="utf-8")
        cls.sitemap_targets = _sitemap_targets(
            SITEMAP_XML.read_text(encoding="utf-8")
        )

    def test_legal_pages_allowed_exactly_once(self) -> None:
        allows = _directives(self.robots, "Allow")
        for path in LEGAL_PATHS:
            with self.subTest(path=path):
                self.assertEqual(allows.count(path), 1)

    def test_sitemap_directive(self) -> None:
        self.assertEqual(_directives(self.robots, "Sitemap"), [SITEMAP_URL])

    def test_sitemap_has_urls(self) -> None:
        self.assertGreaterEqual(len(self.sitemap_targets), 1)

    def test_no_disallow_blocks_sitemap_url(self) -> None:
        allows = _directives(self.robots, "Allow")
        disallows = _directives(self.robots, "Disallow")
        for target in self.sitemap_targets:
            with self.subTest(target=target):
                winner = _winning_rule(allows, disallows, target)
                self.assertFalse(
                    _is_blocked(allows, disallows, target),
                    f"{winner} blocks sitemap URL {target}",
                )


if __name__ == "__main__":
    unittest.main()
