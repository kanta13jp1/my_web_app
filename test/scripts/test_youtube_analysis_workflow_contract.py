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


if __name__ == "__main__":
    unittest.main()
