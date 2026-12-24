#!/usr/bin/env python3
"""Unit, git integration, and workflow contract tests for payment-day prune scope."""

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

from scripts import classify_asset_payment_day_prune_scope as classifier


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


class ClassifyAssetPaymentDayPruneScopeTests(unittest.TestCase):
    def test_non_pull_request_fails_closed(self) -> None:
        for event in ("workflow_dispatch", "push", "schedule", ""):
            decision = classifier.classify_paths(event, ["docs/readme.md"])
            self.assertTrue(decision.run_browser)
            self.assertTrue(decision.reason.startswith("non_pr_fail_closed:"))

    def test_missing_or_empty_diff_fails_closed(self) -> None:
        d1 = classifier.classify_paths("pull_request", None)
        self.assertTrue(d1.run_browser)
        self.assertEqual(d1.reason, "diff_unavailable_fail_closed")

        d2 = classifier.classify_paths("pull_request", [])
        self.assertTrue(d2.run_browser)
        self.assertEqual(d2.reason, "empty_diff_fail_closed")

    def test_self_and_workflow_changes_always_run(self) -> None:
        for path in classifier.SELF_AND_WORKFLOW_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_browser)
            self.assertEqual(decision.reason, "self_or_workflow_changed")

    def test_direct_prune_paths_always_run(self) -> None:
        for path in classifier.DIRECT_PRUNE_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_browser, path)
            self.assertEqual(decision.reason, "matched_direct_prune_path")

    def test_shared_flutter_infra_paths_always_run(self) -> None:
        for path in (
            "pubspec.yaml",
            "pubspec.lock",
            ".github/actions/setup-flutter-sdk/action.yml",
        ):
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_browser, path)
            self.assertEqual(decision.reason, "matched_shared_flutter_infra")

    def test_asset_page_diff_unavailable_or_binary_fails_closed(self) -> None:
        d1 = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=None
        )
        self.assertTrue(d1.run_browser)
        self.assertEqual(d1.reason, "asset_page_diff_unavailable_fail_closed")

        d2 = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=""
        )
        self.assertTrue(d2.run_browser)

        d3 = classifier.classify_paths(
            "pull_request",
            [classifier.SHARED_ASSET_PAGE_PATH],
            asset_page_diff="Binary files a/x and b/x differ\n",
        )
        self.assertTrue(d3.run_browser)

    def test_unrelated_asset_page_diff_skips(self) -> None:
        diff = (
            "diff --git a/lib/pages/asset_management_page.dart b/lib/pages/asset_management_page.dart\n"
            "@@ -10,5 +10,6 @@\n"
            " import 'package:my_web_app/services/asset_debt_payment_day_override.dart';\n"
            " import 'package:my_web_app/widgets/asset_debt_owner_warning.dart';\n"
            "+import 'package:my_web_app/widgets/budget_planner_card.dart';\n"
            " class _AssetManagementPageState {\n"
            "+  Widget _buildBudgetPlannerSection() => const SizedBox.shrink();\n"
            " }\n"
        )
        decision = classifier.classify_paths(
            "pull_request", [classifier.SHARED_ASSET_PAGE_PATH], asset_page_diff=diff
        )
        self.assertFalse(decision.run_browser)
        self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_asset_page_prune_debt_or_boot_diffs_run(self) -> None:
        samples = [
            "@@ -21640,3 +21640,4 @@\n+  final removed = await _pruneAllTombstones();\n",
            "@@ -41715,3 +41715,4 @@\n   width: 140,\n   AssetDebtOwnerWarning(legacyNameRetained: legacyNameRetained),\n+  const SizedBox(height: 4),\n",
            "@@ -41470,3 +41470,4 @@\n+  GlobalKey(debugLabel: 'debt_master_card_$accountId'),\n",
            "@@ -1780,3 +1780,4 @@\n   void initState() {\n     super.initState();\n+    _initNewBanner();\n",
            "@@ -25225,3 +25225,4 @@\n   key: const Key('asset_inflow_rules_button'),\n+  tooltip: '入金ルール',\n",
            "@@ -21738,3 +21738,4 @@\n   key: const Key('asset_tombstone_gc_prune'),\n+  icon: const Icon(Icons.cleaning_services),\n",
        ]
        for diff in samples:
            decision = classifier.classify_paths(
                "pull_request",
                [classifier.SHARED_ASSET_PAGE_PATH],
                asset_page_diff=diff,
            )
            self.assertTrue(decision.run_browser, diff)
            self.assertEqual(
                decision.reason, "matched_asset_page_prune_or_boot_wiring"
            )

    def test_unrelated_non_target_files_skip(self) -> None:
        decision = classifier.classify_paths(
            "pull_request",
            ["lib/pages/home_page.dart", "docs/notes.md"],
        )
        self.assertFalse(decision.run_browser)
        self.assertEqual(decision.reason, "no_payment_day_prune_paths_matched")

    def test_git_integration_unrelated_asset_page_change_skips(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _init_temp_repo(Path(tmp))
            asset_page = repo / "lib/pages/asset_management_page.dart"
            asset_page.parent.mkdir(parents=True)
            asset_page.write_text(
                "import 'package:my_web_app/services/asset_debt_payment_day_override.dart';\n"
                "class AssetManagementPage {\n"
                "  void _buildBudgetCard() {}\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            asset_page.write_text(
                "import 'package:my_web_app/services/asset_debt_payment_day_override.dart';\n"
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
            self.assertFalse(decision.run_browser)
            self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_git_integration_context_inside_debt_override_runs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _init_temp_repo(Path(tmp))
            asset_page = repo / "lib/pages/asset_management_page.dart"
            asset_page.parent.mkdir(parents=True)
            asset_page.write_text(
                "class AssetManagementPage {\n"
                "  Widget _buildDebtPaymentDayInput(row) {\n"
                "    return const SizedBox(width: 140);\n"
                "  }\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            asset_page.write_text(
                "class AssetManagementPage {\n"
                "  Widget _buildDebtPaymentDayInput(row) {\n"
                "    return const SizedBox(width: 160);\n"
                "  }\n"
                "}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "change dropdown width")

            decision = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertTrue(decision.run_browser)
            self.assertEqual(
                decision.reason, "matched_asset_page_prune_or_boot_wiring"
            )

    def test_git_integration_missing_parent_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = _init_temp_repo(Path(tmp))
            (repo / "README.md").write_text("init\n", encoding="utf-8")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "root only")

            decision = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertTrue(decision.run_browser)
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
            self.assertIn("run_browser=true\n", out_txt)
            self.assertIn("reason=non_pr_fail_closed:workflow_dispatch\n", out_txt)
            sum_txt = sum_file.read_text(encoding="utf-8")
            self.assertIn("Payment-day prune browser scope", sum_txt)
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
        self.assertIn(
            "python3 -B test/scripts/test_classify_asset_payment_day_prune_scope.py -v",
            text,
        )
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", text)
        self.assertIn("flutter analyze --no-pub integration_test/asset_payment_day_prune_test.dart", text)
        self.assertIn("flutter analyze --no-pub test_driver/asset_payment_day_prune.dart", text)
        self.assertIn("--driver=test_driver/asset_payment_day_prune.dart", text)
        self.assertIn("--target=integration_test/asset_payment_day_prune_test.dart", text)


if __name__ == "__main__":
    unittest.main()
