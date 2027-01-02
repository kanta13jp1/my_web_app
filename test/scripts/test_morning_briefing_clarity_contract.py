"""Contract test: morning briefing page display simplification.

Verifies that /morning-briefing opens collapsed, explains its purpose in plain
language, no longer shows the duplicated AI assistant settings card, and keeps
the AppBar gear (showPromptSettingsDialog) as the only entry to AI settings.
"""

import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TARGET = REPO_ROOT / "lib" / "pages" / "morning_briefing_page.dart"


class MorningBriefingClarityContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.src = TARGET.read_text(encoding="utf-8")

    def assertCount(self, needle, expected):
        self.assertEqual(
            self.src.count(needle),
            expected,
            f"{needle!r} should appear {expected} time(s) in {TARGET}",
        )

    def test_header_collapsed_by_default(self):
        self.assertCount("bool _isHeaderExpanded = false;", 1)
        self.assertCount("bool _isHeaderExpanded = true;", 0)

    def test_purpose_subtitles(self):
        self.assertCount(
            "'今日やることを決めて、終わったらチェックする場所です。タップして閉じる'", 1
        )
        self.assertCount(
            "'今日やることを決めて、終わったらチェックする場所です。タップして開く'", 1
        )

    def test_plain_mission_text(self):
        self.assertCount("今日やるタスクを決めて、上から順に進めましょう。", 1)
        self.assertCount("CEO、本日", 0)

    def test_ai_settings_card_removed(self):
        self.assertCount("AIアシスタント設定", 0)
        self.assertCount("使用モデル:", 0)

    def test_progress_label(self):
        self.assertCount("今日のタスク完了率（難易度ポイント）", 1)
        self.assertCount("今日の進捗 (Pt)", 0)

    def test_someday_tab_label(self):
        self.assertCount("Tab(icon: Icon(Icons.inventory_2), text: 'いつかやる')", 1)
        self.assertCount("text: 'ストック')", 0)

    def test_gear_settings_dialog_kept(self):
        self.assertGreaterEqual(self.src.count("showPromptSettingsDialog"), 2)
        self.assertIn("Future<void> showPromptSettingsDialog()", self.src)
        self.assertIn("onPressed: showPromptSettingsDialog,", self.src)


if __name__ == "__main__":
    unittest.main()
