import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
GAMES_HUB = REPO_ROOT / "web" / "games" / "index.html"


class GamesHubFocusContractTest(unittest.TestCase):
    def setUp(self):
        html = GAMES_HUB.read_text(encoding="utf-8")
        match = re.search(r"<style>(.*?)</style>", html, re.S)
        self.assertIsNotNone(match, "games hub must have a <style> block")
        self.css = match.group(1)

    def _focus_visible_rules(self):
        return [
            (selector, body)
            for selector, body in re.findall(r"([^{}]+)\{([^{}]*)\}", self.css)
            if ":focus-visible" in selector
        ]

    def test_focus_visible_covers_interactive_elements(self):
        selectors = ",".join(selector for selector, _ in self._focus_visible_rules())
        for element in ("a", "button", "input"):
            self.assertRegex(
                selectors,
                rf"(^|[\s,]){element}:focus-visible",
                f"{element}:focus-visible rule is missing",
            )

    def test_focus_visible_outline_is_visible(self):
        rules = self._focus_visible_rules()
        self.assertTrue(rules, "no :focus-visible rule found")
        for selector, body in rules:
            outline = re.search(r"(?<![-\w])outline\s*:\s*([^;]+)", body)
            self.assertIsNotNone(outline, f"{selector.strip()} has no outline")
            value = outline.group(1).strip().lower()
            self.assertNotIn(value, ("none", "0", "0px"))


if __name__ == "__main__":
    unittest.main()
