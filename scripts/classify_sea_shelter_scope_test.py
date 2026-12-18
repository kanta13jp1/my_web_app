#!/usr/bin/env python3
"""Unit, git-diff integration, and workflow-alignment contract tests for classify_sea_shelter_scope.py."""

from __future__ import annotations

from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
WORKFLOW_PATH = REPO_ROOT / ".github/workflows/sea-shelter-checks.yml"
sys.path.insert(0, str(Path(__file__).resolve().parent))

import classify_sea_shelter_scope as classifier  # noqa: E402


def _extract_pull_request_paths(workflow_text: str) -> list[str]:
    lines = workflow_text.splitlines()
    in_pr = False
    in_paths = False
    extracted: list[str] = []
    for line in lines:
        if re.match(r"^\s{2}pull_request:\s*$", line):
            in_pr = True
            in_paths = False
            continue
        if in_pr and re.match(r"^\s{2}[a-zA-Z0-9_-]+:", line):
            break
        if in_pr and re.match(r"^\s{4}paths:\s*$", line):
            in_paths = True
            continue
        if in_paths:
            match = re.match(r"^\s{6}-\s+['\"]?([^'\"]+)['\"]?\s*$", line)
            if match:
                extracted.append(match.group(1))
            elif line.strip() and not line.lstrip().startswith("#"):
                break
    return extracted


def _extract_job_block(workflow_text: str, job_name: str) -> str:
    pattern = re.compile(
        rf"(?ms)^  {re.escape(job_name)}:\n.*?(?=^  [a-zA-Z0-9_-]+:\n|\Z)"
    )
    match = pattern.search(workflow_text)
    if match is None:
        raise AssertionError(f"Job '{job_name}' not found in {WORKFLOW_PATH}")
    return match.group(0)


def _git(repo: Path, *args: str) -> None:
    proc = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(
            f"git {' '.join(args)} failed ({proc.returncode}): {proc.stderr}"
        )


class ClassifySeaShelterScopeUnitTest(unittest.TestCase):
    def test_unrelated_main_dart_and_catalog_edit_skips_both_jobs(self) -> None:
        diff_main = (
            "@@ -10,0 +11,3 @@\n"
            "+case '/daily-number':\n"
            "+  return MaterialPageRoute(builder: (_) => const DailyNumberPage());\n"
        )
        diff_catalog = (
            "@@ -50,0 +51,3 @@\n"
            "+id: 'daily-number',\n"
            "+onOpen: (context) => Navigator.of(context).pushNamed('/daily-number'),\n"
        )
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=[
                "lib/main.dart",
                "lib/data/home_tool_catalog.dart",
                "lib/pages/daily_number_page.dart",
            ],
            shared_file_diffs={
                "lib/main.dart": diff_main,
                "lib/data/home_tool_catalog.dart": diff_catalog,
            },
        )
        self.assertFalse(decision.run_model)
        self.assertFalse(decision.run_integrated)
        self.assertEqual(decision.reason, "skipped_unrelated_shared_files")

    def test_main_dart_sea_shelter_route_edit_runs_integrated_only(self) -> None:
        diff_main = (
            "@@ -1787,3 +1787,3 @@\n"
            "-case '/sea-shelter':\n"
            "+case '/sea-shelter-v2':\n"
        )
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["lib/main.dart"],
            shared_file_diffs={"lib/main.dart": diff_main},
        )
        self.assertFalse(decision.run_model)
        self.assertTrue(decision.run_integrated)
        self.assertEqual(decision.reason, "matched_integrated_only")

    def test_main_dart_focus_capture_route_edit_runs_integrated_only(self) -> None:
        diff_main = (
            "@@ -900,1 +900,1 @@\n"
            "-case '/focus-capture':\n"
            "+case '/capture':\n"
        )
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["lib/main.dart"],
            shared_file_diffs={"lib/main.dart": diff_main},
        )
        self.assertFalse(decision.run_model)
        self.assertTrue(decision.run_integrated)

    def test_flutter_sea_shelter_page_edit_runs_integrated_only(self) -> None:
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["lib/pages/sea_shelter_page.dart"],
        )
        self.assertFalse(decision.run_model)
        self.assertTrue(decision.run_integrated)
        self.assertEqual(decision.reason, "matched_integrated_only")

    def test_residents_e2e_spec_edit_runs_model_only(self) -> None:
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["test/e2e/sea_shelter_residents.spec.ts"],
        )
        self.assertTrue(decision.run_model)
        self.assertFalse(decision.run_integrated)
        self.assertEqual(decision.reason, "matched_model_only")

    def test_web_labs_or_workflow_edit_runs_both_jobs(self) -> None:
        for path in (
            "web/labs/sea-shelter/app.mjs",
            ".github/workflows/sea-shelter-checks.yml",
            "scripts/classify_sea_shelter_scope.py",
            "package-lock.json",
        ):
            with self.subTest(path=path):
                decision = classifier.classify_scope(
                    event_name="pull_request",
                    changed_files=[path],
                )
                self.assertTrue(decision.run_model)
                self.assertTrue(decision.run_integrated)

    def test_fail_closed_on_workflow_dispatch_empty_or_missing_diff(self) -> None:
        dispatch_decision = classifier.classify_scope(
            event_name="workflow_dispatch",
            changed_files=["lib/main.dart"],
            shared_file_diffs={"lib/main.dart": "+unrelated"},
        )
        self.assertTrue(dispatch_decision.run_model)
        self.assertTrue(dispatch_decision.run_integrated)

        empty_decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=[],
        )
        self.assertTrue(empty_decision.run_model)
        self.assertTrue(empty_decision.run_integrated)

        missing_diff_decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["lib/main.dart"],
            shared_file_diffs={"lib/main.dart": None},
        )
        self.assertFalse(missing_diff_decision.run_model)
        self.assertTrue(missing_diff_decision.run_integrated)

    def test_output_sanitization_strips_newlines(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            out_path = Path(tmpdir) / "github_output.txt"
            decision = classifier.ScopeDecision(
                run_model=False,
                run_integrated=True,
                reason="line1\r\nline2",
            )
            classifier.write_github_output(out_path, decision)
            lines = out_path.read_text(encoding="utf-8").splitlines()
            self.assertEqual(
                lines,
                [
                    "run_model=false",
                    "run_integrated=true",
                    "reason=line1  line2",
                ],
            )


class ClassifySeaShelterScopeGitIntegrationTest(unittest.TestCase):
    def _init_repo(self, root: Path) -> None:
        _git(root, "init")
        _git(root, "config", "user.email", "ci-test@example.com")
        _git(root, "config", "user.name", "CI Test")
        main_dart = root / "lib/main.dart"
        main_dart.parent.mkdir(parents=True, exist_ok=True)
        main_dart.write_text(
            "void main() {\n"
            "  // routes\n"
            "  // case '/sea-shelter':\n"
            "  // case '/other':\n"
            "}\n",
            encoding="utf-8",
            newline="\n",
        )
        _git(root, "add", ".")
        _git(root, "commit", "-m", "base")

    def test_real_git_diff_skips_unrelated_main_dart_and_catches_sea_shelter(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = Path(tmpdir)
            self._init_repo(repo)
            main_dart = repo / "lib/main.dart"
            main_dart.write_text(
                "void main() {\n"
                "  // routes\n"
                "  // case '/sea-shelter':\n"
                "  // case '/other':\n"
                "  // case '/new-feature':\n"
                "}\n",
                encoding="utf-8",
                newline="\n",
            )
            _git(repo, "add", "lib/main.dart")
            _git(repo, "commit", "-m", "unrelated route")

            changed, diffs = classifier.collect_git_changes(repo)
            decision = classifier.classify_scope("pull_request", changed, diffs)
            self.assertFalse(decision.run_model)
            self.assertFalse(decision.run_integrated)

            main_dart.write_text(
                "void main() {\n"
                "  // routes\n"
                "  // case '/sea-shelter-updated':\n"
                "  // case '/other':\n"
                "  // case '/new-feature':\n"
                "}\n",
                encoding="utf-8",
                newline="\n",
            )
            _git(repo, "add", "lib/main.dart")
            _git(repo, "commit", "-m", "sea shelter route")

            changed2, diffs2 = classifier.collect_git_changes(repo)
            decision2 = classifier.classify_scope("pull_request", changed2, diffs2)
            self.assertFalse(decision2.run_model)
            self.assertTrue(decision2.run_integrated)

    def test_real_git_missing_parent_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = Path(tmpdir)
            self._init_repo(repo)
            changed, diffs = classifier.collect_git_changes(repo)
            self.assertIsNone(changed)
            decision = classifier.classify_scope("pull_request", changed, diffs)
            self.assertTrue(decision.run_model)
            self.assertTrue(decision.run_integrated)


class SeaShelterWorkflowContractTest(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")

    def test_pull_request_paths_match_classifier_registry(self) -> None:
        workflow_paths = _extract_pull_request_paths(self.workflow_text)
        self.assertEqual(
            set(workflow_paths),
            set(classifier.WORKFLOW_TRIGGER_PATHS),
            "on.pull_request.paths must stay 1:1 aligned with classifier paths",
        )
        self.assertEqual(
            len(workflow_paths),
            len(set(workflow_paths)),
            "on.pull_request.paths must not contain duplicates",
        )

    def test_every_executed_spec_and_script_is_covered_by_scope(self) -> None:
        model_block = _extract_job_block(self.workflow_text, "model")
        integrated_block = _extract_job_block(self.workflow_text, "integrated")

        model_specs = sorted(
            set(re.findall(r"test/e2e/sea_shelter[a-z0-9_]*\.spec\.ts", model_block))
        )
        self.assertGreaterEqual(len(model_specs), 8)
        for spec in model_specs:
            decision = classifier.classify_scope("pull_request", [spec])
            self.assertTrue(
                decision.run_model,
                f"model job executes {spec} but classifier did not enable run_model",
            )
            self.assertIn(spec, classifier.WORKFLOW_TRIGGER_PATHS)

        integrated_specs = sorted(
            set(
                re.findall(
                    r"test/e2e/sea_shelter[a-z0-9_]*\.spec\.ts",
                    integrated_block,
                )
            )
        )
        self.assertGreaterEqual(len(integrated_specs), 3)
        for spec in integrated_specs:
            decision = classifier.classify_scope("pull_request", [spec])
            self.assertTrue(
                decision.run_integrated,
                f"integrated job executes {spec} but classifier did not enable run_integrated",
            )
            self.assertIn(spec, classifier.WORKFLOW_TRIGGER_PATHS)

    def test_scope_job_wiring_and_no_duplicate_npm_ci_in_integrated(self) -> None:
        scope_block = _extract_job_block(self.workflow_text, "scope")
        model_block = _extract_job_block(self.workflow_text, "model")
        integrated_block = _extract_job_block(self.workflow_text, "integrated")

        self.assertIn("fetch-depth: 2", scope_block)
        self.assertIn("persist-credentials: false", scope_block)
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", scope_block)
        self.assertIn("scripts/classify_sea_shelter_scope_test.py", scope_block)
        self.assertIn("scripts/classify_sea_shelter_scope.py", scope_block)
        self.assertNotIn(
            "${{ github.event_name }}\"",
            scope_block.split("run:", 1)[-1],
        )

        self.assertIn("needs: scope", model_block)
        self.assertIn(
            "if: needs.scope.outputs.run_model == 'true'",
            model_block,
        )
        self.assertIn("needs: scope", integrated_block)
        self.assertIn(
            "if: needs.scope.outputs.run_integrated == 'true'",
            integrated_block,
        )
        self.assertEqual(
            integrated_block.count("npm ci --ignore-scripts"),
            1,
            "integrated job must run npm ci --ignore-scripts only once",
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
