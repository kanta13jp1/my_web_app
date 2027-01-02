"""Contract test for web/manifest.json."""

import json
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
MANIFEST = REPO_ROOT / "web" / "manifest.json"


class WebManifestContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
        cls.shortcuts = cls.manifest.get("shortcuts", [])

    def test_lang_is_ja(self):
        self.assertEqual(self.manifest.get("lang"), "ja")

    def test_start_url_and_scope_unchanged(self):
        self.assertEqual(self.manifest.get("start_url"), "/")
        self.assertEqual(self.manifest.get("scope"), "/")

    def test_blog_and_games_shortcuts_exactly_once(self):
        urls = [shortcut.get("url") for shortcut in self.shortcuts]
        for url in ("/blog", "/games"):
            with self.subTest(url=url):
                self.assertEqual(urls.count(url), 1)

    def test_every_shortcut_is_complete(self):
        self.assertTrue(self.shortcuts, "manifest must define shortcuts")
        for shortcut in self.shortcuts:
            with self.subTest(url=shortcut.get("url")):
                for key in ("name", "short_name", "url"):
                    self.assertTrue(shortcut.get(key), key)
                icons = shortcut.get("icons")
                self.assertTrue(icons, "icons")
                for icon in icons:
                    for key in ("src", "sizes", "type"):
                        self.assertTrue(icon.get(key), key)


if __name__ == "__main__":
    unittest.main()
