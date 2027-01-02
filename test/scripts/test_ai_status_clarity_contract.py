"""Contract test: /ai-status reads as "AIモデル設定" and defaults to Gemini.

Anthropic / OpenAI are not billed, so every MAGI role must default to
gemini-4-hydrogen and the page must explain that in plain Japanese.
"""

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PAGE = REPO_ROOT / "lib" / "pages" / "ai_status_page.dart"
SERVICE = REPO_ROOT / "lib" / "services" / "magi_system_settings_service.dart"

GEMINI_DEFAULT = "gemini-4-hydrogen"


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


class MagiDefaultModelContract(unittest.TestCase):
    def setUp(self) -> None:
        self.src = _read(SERVICE)

    def test_all_roles_default_to_gemini(self) -> None:
        for name in (
            "defaultMelchiorModel",
            "defaultBalthasarModel",
            "defaultCasperModel",
            "defaultSynthesisModel",
        ):
            with self.subTest(constant=name):
                match = re.search(
                    rf"static const String {name} = '([^']+)';", self.src
                )
                self.assertIsNotNone(match, f"{name} constant is missing")
                self.assertEqual(match.group(1), GEMINI_DEFAULT)

    def test_no_billed_provider_defaults(self) -> None:
        defaults = re.findall(r"static const String default\w+ = '([^']+)';", self.src)
        for value in defaults:
            with self.subTest(value=value):
                self.assertNotRegex(value, r"^(gpt|claude|o\d)")

    def test_saved_settings_still_take_priority(self) -> None:
        self.assertIn("store.getString(_melchiorKey)", self.src)
        self.assertIn("fallback: MagiSystemSettings.defaultMelchiorModel", self.src)


class AiStatusPageClarityContract(unittest.TestCase):
    def setUp(self) -> None:
        self.src = _read(PAGE)

    def test_app_bar_title(self) -> None:
        self.assertIn("'AIモデル設定（MAGI）'", self.src)
        self.assertNotIn("'MAGIモデルステータス'", self.src)

    def test_intro_card_explains_page_and_billing(self) -> None:
        self.assertIn("Key('ai_status_intro_card')", self.src)
        self.assertIn("_buildIntroCard(navy)", self.src)
        for phrase in (
            "このページでできること",
            "MELCHIOR＝論理・分析",
            "BALTHASAR＝共感・人間理解",
            "CASPER＝批判・リスク検討",
            "SYNTHESIS＝最終的なまとめ",
            "既定ではすべての役割にGeminiを使います",
            "残高がなくなったときに回答が失敗することがあります",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, self.src)

    def test_intro_card_is_first_in_list(self) -> None:
        intro = self.src.index("_buildIntroCard(navy),")
        banner = self.src.index("_buildDefaultModelBanner(navy),")
        magi = self.src.index("_buildMagiSystemCard(navy),")
        self.assertLess(intro, banner)
        self.assertLess(intro, magi)

    def test_magi_card_labels(self) -> None:
        self.assertIn("'4つの役割で回答させる設定（MAGI）'", self.src)
        self.assertIn("const Text('4つの役割で回答させる')", self.src)
        self.assertNotIn("MAGI システム全体設定", self.src)
        self.assertNotIn("MAGI を全体で使う", self.src)

    def test_helper_text_follows_billing_policy(self) -> None:
        self.assertNotIn("OpenAI / DeepSeek 系が向いています", self.src)
        self.assertNotIn("Claude 系が向いています", self.src)
        self.assertGreaterEqual(
            self.src.count("既定はGemini。課金系モデルは残高枯渇時に失敗し得ます。"), 4
        )

    def test_model_card_role_label_is_japanese(self) -> None:
        self.assertNotIn("'MAGIノード: ", self.src)
        self.assertIn("'役割: ${_magiNodeDisplayLabel(nodeCode)}", self.src)
        self.assertIn("'${role.description}（${role.label}）'", self.src)

    def test_existing_keys_kept(self) -> None:
        for key in (
            "ai_status_magi_system_card",
            "ai_status_magi_enabled_switch",
            "ai_status_default_model_banner",
            "ai_status_vision_dashboard_button",
        ):
            with self.subTest(key=key):
                self.assertIn(key, self.src)


if __name__ == "__main__":
    unittest.main()
