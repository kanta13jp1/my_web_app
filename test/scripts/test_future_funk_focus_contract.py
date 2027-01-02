import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGE = ROOT / "web" / "music" / "future-funk" / "index.html"


class FutureFunkFocusContractTest(unittest.TestCase):
    def setUp(self):
        self.html = PAGE.read_text(encoding="utf-8")
        self.rules = re.findall(r"([^{}]+)\{([^{}]*)\}", self.html)

    def _focus_decls(self, element):
        selector = f"{element}:focus-visible"
        return [
            body
            for sel, body in self.rules
            if selector in [s.strip() for s in sel.split(",")]
        ]

    def test_focus_visible_rules_exist(self):
        for element in ("button", "input", "a"):
            with self.subTest(element=element):
                self.assertTrue(
                    self._focus_decls(element),
                    f"missing {element}:focus-visible rule",
                )

    def test_focus_visible_outline_not_none(self):
        for element in ("button", "input", "a"):
            with self.subTest(element=element):
                decls = " ".join(self._focus_decls(element))
                match = re.search(r"outline\s*:\s*([^;]+)", decls)
                self.assertIsNotNone(match, f"{element}:focus-visible has no outline")
                value = match.group(1).strip().lower()
                self.assertNotIn(value, ("none", "0", "0px"))
                self.assertNotRegex(value, r"\bnone\b")


if __name__ == "__main__":
    unittest.main()
