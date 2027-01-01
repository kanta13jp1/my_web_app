import unittest
from pathlib import Path


class YoutubeAnalysisWorkflowContractTest(unittest.TestCase):
    def test_generated_tsv_is_preserved_across_main_reset(self) -> None:
        workflow = (
            Path(__file__).resolve().parents[2]
            / ".github"
            / "workflows"
            / "youtube-analysis.yml"
        ).read_text(encoding="utf-8")

        preserve = 'cp updated_table.tsv "$GENERATED_TSV"'
        reset = "git reset --hard origin/main"
        restore = 'cp "$GENERATED_TSV" updated_table.tsv'

        self.assertIn('cron: "0 2 * * *"', workflow)
        self.assertIn("group: youtube-analysis", workflow)
        self.assertIn(preserve, workflow)
        self.assertIn(restore, workflow)
        self.assertLess(workflow.index(preserve), workflow.index(reset))
        self.assertLess(workflow.index(reset), workflow.index(restore))
        self.assertLess(workflow.index(restore), workflow.index("git add updated_table.tsv"))
        # checkout の永続 credential が GITHUB_TOKEN だと Step 3 の remote URL
        # token より extraheader が優先され、保護ブランチ GH006 で push が
        # 拒否される (2026-12-23 run 51281452069)。他 auto-push workflow と
        # 同じく checkout 自体に bypass token を渡す。
        self.assertIn("token: ${{ secrets.BYPASS_RULES }}", workflow)

    def test_fetch_falls_back_across_player_clients(self) -> None:
        # datacenter IP の bot-block で既定クライアントが全滅し、取得0件
        # ガードで Step 2 が失敗する日が続いた (2026-12-25/26)。
        # 別 player client へのフォールバックを契約として固定する。
        fetch_yt = (
            Path(__file__).resolve().parents[2] / "fetch_yt.py"
        ).read_text(encoding="utf-8")
        self.assertIn("PLAYER_CLIENTS", fetch_yt)
        self.assertIn("'tv'", fetch_yt)
        self.assertIn("extract_with_fallback", fetch_yt)
        self.assertIn("'player_client': [client]", fetch_yt)

    def test_empty_fetch_warns_and_preserves_tsv(self) -> None:
        # 取得0件 (bot-block) では TSV を書き換えず warn-exit する。
        # 毎回失敗通知にせず、連続失敗は workflow 側で Issue 化する
        # (2027-01-01 run 53116286307)。
        root = Path(__file__).resolve().parents[2]
        update_tsv = (root / "update_tsv.py").read_text(encoding="utf-8")
        guard = "if not video_map:"
        self.assertIn(guard, update_tsv)
        self.assertLess(
            update_tsv.index(guard),
            update_tsv.index("filter_rows_to_target_range(rows, video_map)"),
        )
        guard_block = update_tsv.split(guard, 1)[1].split(
            "filter_rows_to_target_range", 1
        )[0]
        self.assertIn("::warning::", guard_block)
        self.assertIn("return", guard_block)
        self.assertNotIn("raise SystemExit", guard_block)
        workflow = (
            root / ".github" / "workflows" / "youtube-analysis.yml"
        ).read_text(encoding="utf-8")
        self.assertIn("issues: write", workflow)
        self.assertIn("zero-fetch streak", workflow)
        self.assertIn("取得0件が3回連続", workflow)


if __name__ == "__main__":
    unittest.main()
