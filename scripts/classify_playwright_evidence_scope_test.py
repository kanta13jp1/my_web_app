#!/usr/bin/env python3
"""Unit and workflow-alignment contract tests for Playwright evidence scoping."""

from __future__ import annotations

from pathlib import Path
import re
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import classify_playwright_evidence_scope as classifier  # noqa: E402


class ClassifyPlaywrightEvidenceScopeTest(unittest.TestCase):
    def read(self, relative: str) -> str:
        return (ROOT / relative).read_text(encoding="utf-8")

    def test_empty_and_missing_inputs_fail_closed(self) -> None:
        should_run, matched = classifier.should_run_playwright_evidence([])
        self.assertTrue(should_run)
        self.assertEqual(matched, [])

        should_run, matched = classifier.should_run_playwright_evidence(
            ["", "   \n"]
        )
        self.assertTrue(should_run)
        self.assertEqual(matched, [])

        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "does-not-exist.txt"
            self.assertEqual(
                classifier.read_changed_files_fail_closed(missing), []
            )

    def test_unrelated_changes_skip_contract_job(self) -> None:
        should_run, matched = classifier.should_run_playwright_evidence(
            [
                "lib/pages/asset_management_page.dart",
                "docs/RELEASE_NOTES.md",
                "supabase/functions/tools-hub/index.ts",
                "test/widget_test.dart",
            ]
        )
        self.assertFalse(should_run)
        self.assertEqual(matched, [])

    def test_every_watched_path_triggers_contract_job(self) -> None:
        for watched in classifier.PLAYWRIGHT_EVIDENCE_WATCH_PATHS:
            with self.subTest(watched=watched):
                should_run, matched = classifier.should_run_playwright_evidence(
                    ["docs/README.md", "./" + watched.replace("/", "\\")]
                )
                self.assertTrue(should_run)
                self.assertEqual(matched, [watched])

    def test_cli_writes_github_output_for_skip_match_and_fail_closed(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)

            changed_skip = tmp_dir / "skip.txt"
            out_skip = tmp_dir / "out_skip.txt"
            changed_skip.write_text("lib/main.dart\n", encoding="utf-8")
            rc = classifier.main(
                [
                    "--changed-files",
                    str(changed_skip),
                    "--github-output",
                    str(out_skip),
                ]
            )
            self.assertEqual(rc, 0)
            self.assertEqual(
                out_skip.read_text(encoding="utf-8").strip(),
                "playwright_evidence_changed=false",
            )

            changed_hit = tmp_dir / "hit.txt"
            out_hit = tmp_dir / "out_hit.txt"
            changed_hit.write_text(
                "lib/main.dart\nplaywright.config.ts\n", encoding="utf-8"
            )
            rc = classifier.main(
                [
                    "--changed-files",
                    str(changed_hit),
                    "--github-output",
                    str(out_hit),
                ]
            )
            self.assertEqual(rc, 0)
            self.assertEqual(
                out_hit.read_text(encoding="utf-8").strip(),
                "playwright_evidence_changed=true",
            )

            out_missing = tmp_dir / "out_missing.txt"
            rc = classifier.main(
                [
                    "--changed-files",
                    str(tmp_dir / "missing.txt"),
                    "--github-output",
                    str(out_missing),
                ]
            )
            self.assertEqual(rc, 0)
            self.assertEqual(
                out_missing.read_text(encoding="utf-8").strip(),
                "playwright_evidence_changed=true",
            )

    def test_workflow_wiring_and_watch_list_cover_all_contract_inputs(
        self,
    ) -> None:
        workflow = self.read(".github/workflows/minimal-e2e-gate.yml")
        persistence_test = self.read(
            "scripts/playwright_report_persistence_test.mjs"
        )
        watched = set(classifier.PLAYWRIGHT_EVIDENCE_WATCH_PATHS)

        job_block = workflow.split("  playwright-evidence-contract:\n", 1)[
            1
        ].split("\n  public-e2e-stability:\n", 1)[0]
        invoked_scripts = set(
            re.findall(r"scripts/[A-Za-z0-9_.-]+\.mjs", job_block)
        )
        self.assertTrue(invoked_scripts)
        self.assertTrue(
            invoked_scripts.issubset(watched),
            f"Unwatched scripts invoked in job: {invoked_scripts - watched}",
        )

        referenced_workflows = {
            f".github/workflows/{name}"
            for name in re.findall(r"['\"]([a-z0-9-]+\.yml)['\"]", persistence_test)
        }
        self.assertTrue(referenced_workflows)
        self.assertTrue(
            referenced_workflows.issubset(watched),
            f"Unwatched workflows referenced by persistence test: "
            f"{referenced_workflows - watched}",
        )
        for required_input in (
            "scripts/summarize_playwright_results.mjs",
            "playwright.config.ts",
            "package.json",
            "package-lock.json",
            "scripts/classify_playwright_evidence_scope.py",
            "scripts/classify_playwright_evidence_scope_test.py",
        ):
            self.assertIn(required_input, watched)

        self.assertIn(
            "playwright_evidence_changed: ${{ steps.playwright_evidence_scope.outputs.playwright_evidence_changed }}",
            workflow,
        )
        self.assertIn(
            "python scripts/classify_playwright_evidence_scope.py", workflow
        )
        self.assertIn(
            "python scripts/classify_playwright_evidence_scope_test.py",
            workflow,
        )
        self.assertIn("- deployment-scope", job_block)
        self.assertIn("- pr-e2e-declaration", job_block)
        self.assertIn(
            "always() && needs.deployment-scope.outputs.skip != 'true'",
            job_block,
        )
        self.assertIn("!cancelled()", job_block)
        self.assertIn("github.event_name != 'pull_request'", job_block)
        self.assertIn(
            "needs.pr-e2e-declaration.outputs.playwright_evidence_changed != 'false'",
            job_block,
        )


if __name__ == "__main__":
    unittest.main()
