#!/usr/bin/env python3
"""Unit, git integration, and workflow contract tests for asset AI browser scope."""

from __future__ import annotations

import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from scripts import classify_asset_ai_browser_scope as classifier


def _extract_pull_request_paths(workflow_text: str) -> list[str]:
    lines = workflow_text.splitlines()
    in_pr = False
    in_paths = False
    collected: list[str] = []
    for line in lines:
        if re.match(r"^  pull_request:\s*$", line):
            in_pr = True
            in_paths = False
            continue
        if in_pr and re.match(r"^  [a-zA-Z0-9_-]+:", line):
            break
        if in_pr and re.match(r"^    paths:\s*$", line):
            in_paths = True
            continue
        if in_paths:
            match = re.match(r'^\s+-\s+["\']?([^"\']+)["\']?\s*$', line)
            if match:
                collected.append(match.group(1))
            elif line.strip() and not line.strip().startswith("#"):
                break
    return collected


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


def _init_temp_repo(tmp_dir: Path) -> Path:
    repo = tmp_dir / "repo"
    repo.mkdir()
    _git(repo, "init", "-b", "main")
    _git(repo, "config", "user.name", "Test Bot")
    _git(repo, "config", "user.email", "test@example.com")
    return repo


class ClassifyAssetAiBrowserScopeTests(unittest.TestCase):
    def _assert_all_true(self, d: classifier.ScopeDecision) -> None:
        self.assertTrue(d.run_browser)
        self.assertTrue(d.run_ai_current_input)
        self.assertTrue(d.run_triage_withdrawal)
        self.assertTrue(d.run_borrowing_unsaved)
        self.assertTrue(d.run_dining_synthetic)

    def _assert_all_false(self, d: classifier.ScopeDecision) -> None:
        self.assertFalse(d.run_browser)
        self.assertFalse(d.run_ai_current_input)
        self.assertFalse(d.run_triage_withdrawal)
        self.assertFalse(d.run_borrowing_unsaved)
        self.assertFalse(d.run_dining_synthetic)

    def test_non_pull_request_fails_closed(self) -> None:
        for event in ("workflow_dispatch", "push", "schedule", ""):
            decision = classifier.classify_paths(event, ["docs/readme.md"])
            self._assert_all_true(decision)
            self.assertTrue(decision.reason.startswith("non_pr_fail_closed:"))

    def test_missing_or_empty_diff_fails_closed(self) -> None:
        d1 = classifier.classify_paths("pull_request", None)
        self._assert_all_true(d1)
        self.assertEqual(d1.reason, "diff_unavailable_fail_closed")

        d2 = classifier.classify_paths("pull_request", [])
        self._assert_all_true(d2)
        self.assertEqual(d2.reason, "empty_diff_fail_closed")

    def test_self_and_workflow_changes_run_all_suites(self) -> None:
        for path in classifier.SELF_AND_WORKFLOW_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self._assert_all_true(decision)
            self.assertEqual(decision.reason, "self_or_workflow_changed")

    def test_shared_flutter_infra_paths_run_all_suites(self) -> None:
        for path in (
            "pubspec.yaml",
            "pubspec.lock",
            ".github/actions/setup-flutter-sdk/action.yml",
        ):
            decision = classifier.classify_paths("pull_request", [path])
            self._assert_all_true(decision)
            self.assertEqual(decision.reason, "matched_shared_flutter_infra")

    def test_direct_paths_activate_only_expected_suites(self) -> None:
        for path, expected_suites in classifier.DIRECT_PATH_SUITES.items():
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_browser, path)
            self.assertEqual(
                decision.run_ai_current_input,
                classifier.SUITE_AI_CURRENT_INPUT in expected_suites,
                path,
            )
            self.assertEqual(
                decision.run_triage_withdrawal,
                classifier.SUITE_TRIAGE_WITHDRAWAL in expected_suites,
                path,
            )
            self.assertEqual(
                decision.run_borrowing_unsaved,
                classifier.SUITE_BORROWING_UNSAVED in expected_suites,
                path,
            )
            self.assertEqual(
                decision.run_dining_synthetic,
                classifier.SUITE_DINING_SYNTHETIC in expected_suites,
                path,
            )

    def test_ai_service_glob_routes_summary_to_both_and_others_to_ai(self) -> None:
        d_summary = classifier.classify_paths(
            "pull_request", [classifier.AI_SUMMARY_SERVICE_PATH]
        )
        self.assertTrue(d_summary.run_ai_current_input)
        self.assertFalse(d_summary.run_triage_withdrawal)
        self.assertFalse(d_summary.run_borrowing_unsaved)
        self.assertTrue(d_summary.run_dining_synthetic)

        d_history = classifier.classify_paths(
            "pull_request",
            ["lib/services/asset_management_ai_analysis_history_service.dart"],
        )
        self.assertTrue(d_history.run_ai_current_input)
        self.assertFalse(d_history.run_triage_withdrawal)
        self.assertFalse(d_history.run_borrowing_unsaved)
        self.assertFalse(d_history.run_dining_synthetic)

    def test_asset_page_diff_unavailable_empty_or_binary_fails_closed(self) -> None:
        d1 = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=None
        )
        self._assert_all_true(d1)
        self.assertEqual(d1.reason, "asset_page_diff_unavailable_fail_closed")

        d2 = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=""
        )
        self._assert_all_true(d2)

        d3 = classifier.classify_paths(
            "pull_request",
            [classifier.SHARED_ASSET_PAGE_PATH],
            asset_page_diff="Binary files a/x and b/x differ\n",
        )
        self._assert_all_true(d3)

    def test_unrelated_asset_page_diff_skips_even_near_imports(self) -> None:
        diff = (
            "diff --git a/lib/pages/asset_management_page.dart b/lib/pages/asset_management_page.dart\n"
            "@@ -154,5 +154,6 @@\n"
            " import 'package:my_web_app/services/asset_triage_guide_service.dart';\n"
            " import 'package:my_web_app/services/asset_waste_training_ai_service.dart';\n"
            "+import 'package:my_web_app/widgets/budget_planner_module.dart';\n"
            " class _AssetManagementPageState {\n"
            "+  Widget _buildBudgetPlannerSection() => const SizedBox.shrink();\n"
            " }\n"
        )
        decision = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=diff
        )
        self._assert_all_false(decision)
        self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_asset_page_boot_change_runs_all_suites(self) -> None:
        diff = (
            "@@ -1955,5 +1955,6 @@\n"
            "     unawaited(_trackInitialLoad(bootPrefMirrorFuture.then<void>((_) {})));\n"
            "+    unawaited(_loadLegacyMigrationPreview());\n"
            "     unawaited(_trackInitialLoad(_loadDataFromSupabase()));\n"
        )
        decision = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=diff
        )
        self._assert_all_true(decision)
        self.assertEqual(decision.reason, "matched_asset_page_boot_or_shared")

    def test_asset_page_suite_specific_diffs_route_precisely(self) -> None:
        cases = [
            (
                "@@ -30920,3 +30920,4 @@\n"
                "   OutlinedButton.icon(\n"
                "+    tooltip: 'copy',\n"
                "     label: const Text('分析結果をコピー'),\n",
                (True, False, False, False),
            ),
            (
                "@@ -32204,3 +32204,4 @@\n"
                "   key: Key('triage_withdrawal_template_${amount.round()}'),\n"
                "+  tooltip: 'withdraw',\n",
                (False, True, False, False),
            ),
            (
                "@@ -44656,3 +44656,4 @@\n"
                "   key: const Key('asset_flow_type_dropdown'),\n"
                "+  isDense: true,\n",
                (False, False, True, False),
            ),
            (
                "@@ -24662,3 +24662,4 @@\n"
                "   AssetCalendarReflectionPanel(\n"
                "+    key: ValueKey('r'),\n",
                (False, False, False, True),
            ),
            (
                "@@ -25290,3 +25290,4 @@\n"
                "   key: Key('asset_calendar_day_${day.day}'),\n"
                "+  padding: EdgeInsets.zero,\n",
                (True, False, True, True),
            ),
        ]
        for diff, expected in cases:
            d = classifier.classify_paths(
                "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=diff
            )
            self.assertEqual(
                (
                    d.run_ai_current_input,
                    d.run_triage_withdrawal,
                    d.run_borrowing_unsaved,
                    d.run_dining_synthetic,
                ),
                expected,
                diff,
            )

    def test_unrelated_non_target_files_skip(self) -> None:
        decision = classifier.classify_paths(
            "pull_request",
            ["lib/pages/home_page.dart", "docs/notes.md"],
        )
        self._assert_all_false(decision)
        self.assertEqual(decision.reason, "no_asset_ai_browser_paths_matched")

    def test_git_integration_unrelated_asset_page_change_skips(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _init_temp_repo(Path(tmp))
            asset_page = repo / "lib/pages/asset_management_page.dart"
            asset_page.parent.mkdir(parents=True)
            asset_page.write_text(
                "import 'package:my_web_app/services/asset_triage_guide_service.dart';\n"
                "class AssetManagementPage {\n"
                "  void _buildBudgetCard() {}\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            asset_page.write_text(
                "import 'package:my_web_app/services/asset_triage_guide_service.dart';\n"
                "import 'package:my_web_app/widgets/budget_card.dart';\n"
                "class AssetManagementPage {\n"
                "  void _buildBudgetCard() {\n"
                "    // unrelated ui tweak\n"
                "  }\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "unrelated change")

            decision = classifier.evaluate_repo_scope(repo, "pull_request")
            self._assert_all_false(decision)
            self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_git_integration_context_inside_triage_runs_only_triage(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _init_temp_repo(Path(tmp))
            asset_page = repo / "lib/pages/asset_management_page.dart"
            asset_page.parent.mkdir(parents=True)
            asset_page.write_text(
                "class AssetManagementPage {\n"
                "  Widget _buildAssetTriageGuideCard(plan) {\n"
                "    return const SizedBox(height: 6);\n"
                "  }\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            asset_page.write_text(
                "class AssetManagementPage {\n"
                "  Widget _buildAssetTriageGuideCard(plan) {\n"
                "    return const SizedBox(height: 10);\n"
                "  }\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "adjust triage card spacing")

            decision = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertTrue(decision.run_browser)
            self.assertFalse(decision.run_ai_current_input)
            self.assertTrue(decision.run_triage_withdrawal)
            self.assertFalse(decision.run_borrowing_unsaved)
            self.assertFalse(decision.run_dining_synthetic)

    def test_git_integration_missing_parent_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _init_temp_repo(Path(tmp))
            (repo / "README.md").write_text("init\n", encoding="utf-8")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "root only")

            decision = classifier.evaluate_repo_scope(repo, "pull_request")
            self._assert_all_true(decision)
            self.assertEqual(decision.reason, "diff_unavailable_fail_closed")

    def test_cli_writes_github_output_and_summary(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            out_file = tmp_path / "out.txt"
            sum_file = tmp_path / "summary.md"
            rc = classifier.main(
                [
                    "--repo-root",
                    str(tmp_path),
                    "--event-name",
                    "workflow_dispatch",
                    "--github-output",
                    str(out_file),
                    "--summary-file",
                    str(sum_file),
                ]
            )
            self.assertEqual(rc, 0)
            out_txt = out_file.read_text(encoding="utf-8")
            for key in (
                "run_browser=true",
                "run_ai_current_input=true",
                "run_triage_withdrawal=true",
                "run_borrowing_unsaved=true",
                "run_dining_synthetic=true",
                "reason=non_pr_fail_closed:workflow_dispatch",
            ):
                self.assertIn(f"{key}\n", out_txt)
            sum_txt = sum_file.read_text(encoding="utf-8")
            self.assertIn("Asset AI browser integration scope", sum_txt)
            self.assertIn("`RUN`", sum_txt)

    def test_workflow_contract_sync_and_hardening(self) -> None:
        workflow_file = REPO_ROOT / classifier.WORKFLOW_PATH
        self.assertTrue(workflow_file.is_file(), f"Missing {workflow_file}")
        text = workflow_file.read_text(encoding="utf-8")

        pr_paths = _extract_pull_request_paths(text)
        self.assertEqual(len(pr_paths), len(set(pr_paths)), "Duplicate PR paths found")
        self.assertEqual(
            set(pr_paths),
            set(classifier.EXPECTED_PULL_REQUEST_PATHS),
            "Workflow pull_request.paths drifted from classifier contract",
        )
        self.assertIn("  workflow_dispatch:", text)
        self.assertIn("permissions: {}", text)
        self.assertIn("fetch-depth: 2", text)
        self.assertGreaterEqual(text.count("persist-credentials: false"), 2)
        self.assertIn("needs: scope", text)
        self.assertIn("if: needs.scope.outputs.run_browser == 'true'", text)
        self.assertIn("if: needs.scope.outputs.run_ai_current_input == 'true'", text)
        self.assertIn("if: needs.scope.outputs.run_triage_withdrawal == 'true'", text)
        self.assertIn("if: needs.scope.outputs.run_borrowing_unsaved == 'true'", text)
        self.assertIn("if: needs.scope.outputs.run_dining_synthetic == 'true'", text)
        self.assertIn(
            "python3 -B test/scripts/test_classify_asset_ai_browser_scope.py -v",
            text,
        )
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", text)
        self.assertIn(
            "--target=integration_test/asset_management_ai_current_input_test.dart",
            text,
        )
        self.assertIn(
            "--target=integration_test/asset_triage_withdrawal_test.dart",
            text,
        )
        self.assertIn(
            "--target=integration_test/asset_borrowing_unsaved_test.dart",
            text,
        )
        self.assertIn(
            "bash test/fixtures/run_dining_integration.sh",
            text,
        )


if __name__ == "__main__":
    unittest.main()
