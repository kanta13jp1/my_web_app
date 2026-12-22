#!/usr/bin/env python3
"""Unit, git integration, and workflow contract tests for calendar reflection scope."""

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

from scripts import classify_asset_calendar_reflection_scope as classifier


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
        raise AssertionError(f"git {args} failed: {proc.stderr}")


class ClassifierUnitTest(unittest.TestCase):
    def test_non_pull_request_fails_closed(self):
        decision = classifier.classify_paths("workflow_dispatch", None)
        self.assertTrue(decision.run_sql)
        self.assertTrue(decision.run_flutter)
        self.assertTrue(decision.run_chrome)
        self.assertEqual(decision.reason, "non_pr_fail_closed:workflow_dispatch")

    def test_missing_or_empty_diff_fails_closed(self):
        for changed in (None, []):
            decision = classifier.classify_paths("pull_request", changed)
            self.assertTrue(decision.run_sql)
            self.assertTrue(decision.run_flutter)
            self.assertTrue(decision.run_chrome)

    def test_workflow_or_classifier_change_runs_all_jobs(self):
        for path in classifier.SELF_AND_WORKFLOW_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_sql)
            self.assertTrue(decision.run_flutter)
            self.assertTrue(decision.run_chrome)
            self.assertEqual(decision.reason, "self_or_workflow_changed")

    def test_sql_only_change_runs_sql_only(self):
        for path in (
            "supabase/migrations/20261015170000_asset_calendar_reflections.sql",
            "supabase/tests/asset_calendar_reflection_bootstrap.sql",
            "supabase/tests/asset_calendar_reflection_contract.sql",
        ):
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_sql, f"Missed SQL path: {path}")
            self.assertFalse(decision.run_flutter)
            self.assertFalse(decision.run_chrome)
            self.assertEqual(decision.reason, "sql_contract_changed")

    def test_pubspec_or_flutter_setup_runs_flutter_and_chrome_without_sql(self):
        for path in (
            "pubspec.yaml",
            "pubspec.lock",
            ".github/actions/setup-flutter-sdk/action.yml",
        ):
            decision = classifier.classify_paths("pull_request", [path])
            self.assertFalse(decision.run_sql)
            self.assertTrue(decision.run_flutter)
            self.assertTrue(decision.run_chrome)

    def test_chrome_and_flutter_dart_paths_run_both_without_sql(self):
        for path in classifier.CHROME_AND_FLUTTER_DART_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertFalse(decision.run_sql)
            self.assertTrue(decision.run_flutter, f"Missed flutter: {path}")
            self.assertTrue(decision.run_chrome, f"Missed chrome: {path}")

    def test_flutter_only_dart_paths_skip_sql_and_chrome(self):
        for path in classifier.FLUTTER_ONLY_DART_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertFalse(decision.run_sql)
            self.assertTrue(decision.run_flutter, f"Missed flutter: {path}")
            self.assertFalse(decision.run_chrome, f"Unexpected chrome: {path}")

    def test_unrelated_asset_management_page_edit_skips_all_three(self):
        diff_text = "\n".join(
            [
                "diff --git a/lib/pages/asset_management_page.dart b/lib/pages/asset_management_page.dart",
                "--- a/lib/pages/asset_management_page.dart",
                "+++ b/lib/pages/asset_management_page.dart",
                "@@ -100,4 +100,5 @@",
                "   Widget _buildBudgetCard() {",
                "+    return const BudgetPlannerModule();",
                "   }",
            ]
        )
        decision = classifier.classify_paths(
            "pull_request",
            [
                "lib/pages/asset_management_page.dart",
                "lib/widgets/budget_planner_module.dart",
            ],
            asset_page_diff=diff_text,
        )
        self.assertFalse(decision.run_sql)
        self.assertFalse(decision.run_flutter)
        self.assertFalse(decision.run_chrome)
        self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_unrelated_import_near_reflection_imports_skips_all_three(self):
        diff_text = "\n".join(
            [
                "--- a/lib/pages/asset_management_page.dart",
                "+++ b/lib/pages/asset_management_page.dart",
                "@@ -46,4 +46,6 @@",
                " import '../widgets/payslip_preview_panel.dart';",
                "+import '../widgets/payslip_manual_entry_panel.dart';",
                "+import '../services/payslip_registration_service.dart';",
                " import '../services/asset_payroll_snapshot_store.dart';",
                " import '../widgets/asset_reflection_day_badge.dart';",
                " import '../models/asset_calendar_reflection.dart';",
            ]
        )
        decision = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff=diff_text,
        )
        self.assertFalse(decision.run_sql)
        self.assertFalse(decision.run_flutter)
        self.assertFalse(decision.run_chrome)
        self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_payroll_snapshot_neighbor_edit_does_not_false_trigger(self):
        diff_text = "\n".join(
            [
                "--- a/lib/pages/asset_management_page.dart",
                "+++ b/lib/pages/asset_management_page.dart",
                "@@ -29400,6 +29400,6 @@",
                "                 AssetPayrollSnapshotConnection(",
                "                   key: ValueKey(",
                "                       'payroll-snapshot-owner-${_supabase.auth.currentUser?.id}'),",
                "                   ownerId: _supabase.auth.currentUser?.id,",
                "-                  initialMonth: _now,",
                "+                  initialMonth: _selectedMonth,",
                "                   createStore: (owner) => SupabasePayrollSnapshotStore(",
            ]
        )
        decision = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff=diff_text,
        )
        self.assertFalse(decision.run_sql)
        self.assertFalse(decision.run_flutter)
        self.assertFalse(decision.run_chrome)

    def test_reflection_wiring_in_asset_page_runs_flutter_and_chrome(self):
        samples = [
            "+import '../widgets/asset_calendar_reflection_panel.dart';",
            "+              AssetCalendarReflectionPanel(",
            "+                  AssetDiningReviewCandidate.fromOwnedFlows(",
            "+                    _calendarReflections = events;",
        ]
        for line in samples:
            diff_text = (
                "--- a/lib/pages/asset_management_page.dart\n"
                "+++ b/lib/pages/asset_management_page.dart\n"
                "@@ -1 +1 @@\n"
                f"{line}\n"
            )
            decision = classifier.classify_paths(
                "pull_request",
                ["lib/pages/asset_management_page.dart"],
                asset_page_diff=diff_text,
            )
            self.assertFalse(decision.run_sql)
            self.assertTrue(decision.run_flutter, f"Missed flutter: {line}")
            self.assertTrue(decision.run_chrome, f"Missed chrome: {line}")

    def test_snapshot_or_refresh_wiring_in_asset_page_runs_flutter_only(self):
        samples = [
            "+import '../services/asset_month_end_snapshot_service.dart';",
            "+            AssetCalendarRefreshControl(",
            "+                AssetReflectionDayBadge(kinds: kinds),",
            "+                  child: AssetMonthEndSnapshotCard(",
        ]
        for line in samples:
            diff_text = (
                "--- a/lib/pages/asset_management_page.dart\n"
                "+++ b/lib/pages/asset_management_page.dart\n"
                "@@ -1 +1 @@\n"
                f"{line}\n"
            )
            decision = classifier.classify_paths(
                "pull_request",
                ["lib/pages/asset_management_page.dart"],
                asset_page_diff=diff_text,
            )
            self.assertFalse(decision.run_sql)
            self.assertTrue(decision.run_flutter, f"Missed flutter: {line}")
            self.assertFalse(decision.run_chrome, f"Unexpected chrome: {line}")

    def test_argument_edit_inside_reflection_panel_context_runs_flutter_and_chrome(self):
        diff_text = "\n".join(
            [
                "--- a/lib/pages/asset_management_page.dart",
                "+++ b/lib/pages/asset_management_page.dart",
                "@@ -24667,7 +24667,7 @@",
                "                 diningReviewCandidates:",
                "                     AssetDiningReviewCandidate.fromOwnedFlows(",
                "                   currentOwner: _supabase.auth.currentUser?.id,",
                "-                  flowsOwner: _recentFlowsOwnerId,",
                "+                  flowsOwner: _effectiveFlowsOwnerId,",
                "                   reading: _incomeFlowLoading,",
            ]
        )
        decision = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff=diff_text,
        )
        self.assertFalse(decision.run_sql)
        self.assertTrue(decision.run_flutter)
        self.assertTrue(decision.run_chrome)

    def test_missing_or_binary_asset_page_diff_fails_closed(self):
        missing = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff=None,
        )
        self.assertTrue(missing.run_sql)
        self.assertTrue(missing.run_flutter)
        self.assertTrue(missing.run_chrome)

        binary = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff="Binary files a/lib/pages/asset_management_page.dart and b/lib/pages/asset_management_page.dart differ\n",
        )
        self.assertTrue(binary.run_sql)
        self.assertTrue(binary.run_flutter)
        self.assertTrue(binary.run_chrome)

    def test_github_output_and_summary_sanitize_newlines(self):
        with tempfile.TemporaryDirectory() as tmp:
            out_file = Path(tmp) / "gh_output.txt"
            sum_file = Path(tmp) / "gh_summary.md"
            decision = classifier.ScopeDecision(
                run_sql=False,
                run_flutter=True,
                run_chrome=False,
                reason="matched\ninjected=1",
            )
            classifier.write_github_output(out_file, decision)
            classifier.write_step_summary(sum_file, decision)
            lines = out_file.read_text(encoding="utf-8").splitlines()
            self.assertEqual(
                lines,
                [
                    "run_sql=false",
                    "run_flutter=true",
                    "run_chrome=false",
                    "reason=matched injected=1",
                ],
            )
            summary = sum_file.read_text(encoding="utf-8")
            self.assertIn("`run_flutter`: `true`", summary)
            self.assertIn("`matched injected=1`", summary)


class GitIntegrationTest(unittest.TestCase):
    def test_real_git_repo_skips_unrelated_and_triggers_reflection_and_sql(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            _git(repo, "init")
            _git(repo, "config", "user.email", "ci@example.com")
            _git(repo, "config", "user.name", "CI Test")

            asset_page = repo / "lib" / "pages" / "asset_management_page.dart"
            asset_page.parent.mkdir(parents=True, exist_ok=True)
            asset_page.write_text(
                "\n".join(
                    [
                        "import '../widgets/asset_calendar_reflection_panel.dart';",
                        "class Page {",
                        "  void budget() { print('v1'); }",
                        "  void sep1() {}",
                        "  void sep2() {}",
                        "  void sep3() {}",
                        "  void sep4() {}",
                        "  void sep5() {}",
                        "  void render() {",
                        "    AssetCalendarReflectionPanel(start: a);",
                        "  }",
                        "}",
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            # Unrelated edit in asset_management_page.dart -> skip all 3
            asset_page.write_text(
                asset_page.read_text(encoding="utf-8").replace("v1", "v2"),
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "unrelated budget edit")
            d1 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertFalse(d1.run_sql)
            self.assertFalse(d1.run_flutter)
            self.assertFalse(d1.run_chrome)
            self.assertEqual(d1.reason, "unrelated_asset_management_page_only")

            # Reflection panel edit -> flutter + chrome, no sql
            asset_page.write_text(
                asset_page.read_text(encoding="utf-8").replace(
                    "start: a", "start: b"
                ),
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "reflection wiring edit")
            d2 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertFalse(d2.run_sql)
            self.assertTrue(d2.run_flutter)
            self.assertTrue(d2.run_chrome)

            # SQL contract edit -> sql only
            sql_file = (
                repo / "supabase" / "tests" / "asset_calendar_reflection_contract.sql"
            )
            sql_file.parent.mkdir(parents=True, exist_ok=True)
            sql_file.write_text("SELECT 1;\n", encoding="utf-8")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "sql test edit")
            d3 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertTrue(d3.run_sql)
            self.assertFalse(d3.run_flutter)
            self.assertFalse(d3.run_chrome)


class WorkflowContractTest(unittest.TestCase):
    def test_workflow_paths_and_job_guards_match_classifier(self):
        wf_path = REPO_ROOT / classifier.WORKFLOW_PATH
        text = wf_path.read_text(encoding="utf-8")

        pr_paths = _extract_pull_request_paths(text)
        self.assertEqual(
            len(pr_paths), len(set(pr_paths)), "Duplicate path in pull_request.paths"
        )
        self.assertEqual(set(pr_paths), set(classifier.EXPECTED_PULL_REQUEST_PATHS))

        # Every Dart test & SQL file referenced in workflow commands must be covered.
        for invoked in (
            "supabase/tests/asset_calendar_reflection_bootstrap.sql",
            "supabase/migrations/20261015170000_asset_calendar_reflections.sql",
            "supabase/tests/asset_calendar_reflection_contract.sql",
            "test/models/asset_calendar_reflection_test.dart",
            "test/widgets/asset_calendar_refresh_control_test.dart",
            "test/widgets/asset_calendar_reflection_panel_test.dart",
            "test/widgets/asset_calendar_dining_review_candidate_test.dart",
            "test/services/asset_month_end_snapshot_service_test.dart",
            "test/e2e/asset_calendar_projection_test.dart",
            "lib/widgets/asset_calendar_refresh_control.dart",
            "lib/services/asset_month_end_snapshot_service.dart",
        ):
            decision = classifier.classify_paths("pull_request", [invoked])
            self.assertTrue(
                decision.run_sql or decision.run_flutter or decision.run_chrome,
                f"Classifier failed to cover invoked dependency: {invoked}",
            )

        # Security and scope wiring invariants.
        self.assertIn("fetch-depth: 2", text)
        self.assertEqual(text.count("persist-credentials: false"), 4)
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", text)
        self.assertIn("if: needs.scope.outputs.run_sql == 'true'", text)
        self.assertIn("if: needs.scope.outputs.run_flutter == 'true'", text)
        self.assertIn("if: needs.scope.outputs.run_chrome == 'true'", text)
        self.assertIn(
            "python3 -B test/scripts/test_classify_asset_calendar_reflection_scope.py",
            text,
        )
        self.assertIn(
            "python3 -B scripts/classify_asset_calendar_reflection_scope.py",
            text,
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
