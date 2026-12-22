#!/usr/bin/env python3
"""Unit, git integration, and workflow contract tests for payroll snapshot scope."""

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

from scripts import classify_payroll_snapshot_scope as classifier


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
        self.assertTrue(decision.run_preflight)
        self.assertEqual(decision.reason, "non_pr_fail_closed:workflow_dispatch")

    def test_missing_or_empty_diff_fails_closed(self):
        for changed in (None, []):
            decision = classifier.classify_paths("pull_request", changed)
            self.assertTrue(decision.run_preflight)

    def test_workflow_or_classifier_change_runs_preflight(self):
        for path in classifier.SELF_AND_WORKFLOW_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_preflight)
            self.assertEqual(decision.reason, "self_or_workflow_changed")

    def test_every_direct_payroll_path_runs_preflight(self):
        for path in classifier.DIRECT_PAYROLL_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_preflight, f"Missed direct path: {path}")
            self.assertEqual(decision.reason, "matched_direct_payroll_path")

    def test_unrelated_asset_management_page_edit_skips_preflight(self):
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
        self.assertFalse(decision.run_preflight)
        self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_unrelated_import_near_payroll_import_skips_preflight(self):
        diff_text = "\n".join(
            [
                "--- a/lib/pages/asset_management_page.dart",
                "+++ b/lib/pages/asset_management_page.dart",
                "@@ -43,4 +43,5 @@",
                " import '../widgets/asset_payroll_deductions_section.dart';",
                "+import '../widgets/budget_planner_module.dart';",
                " import '../widgets/asset_payroll_snapshot_connection.dart';",
                " import '../services/asset_payroll_snapshot_store.dart';",
            ]
        )
        decision = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff=diff_text,
        )
        self.assertFalse(decision.run_preflight)
        self.assertEqual(decision.reason, "unrelated_asset_management_page_only")

    def test_direct_payroll_line_edit_in_asset_page_runs_preflight(self):
        samples = [
            "+import '../widgets/asset_payroll_snapshot_connection.dart';",
            "-import '../services/asset_payroll_snapshot_store.dart';",
            "+                AssetPayrollSnapshotConnection(",
            "+                      'payroll-snapshot-owner-v2'),",
            "+                  createStore: (owner) => SupabasePayrollSnapshotStore(",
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
            self.assertTrue(decision.run_preflight, f"Missed sample: {line}")
            self.assertEqual(decision.reason, "matched_asset_page_payroll_wiring")

    def test_argument_edit_inside_payroll_connection_context_runs_preflight(self):
        diff_text = "\n".join(
            [
                "--- a/lib/pages/asset_management_page.dart",
                "+++ b/lib/pages/asset_management_page.dart",
                "@@ -29400,7 +29400,7 @@",
                "                 AssetPayrollSnapshotConnection(",
                "                   key: ValueKey(",
                "                       'payroll-snapshot-owner-${_supabase.auth.currentUser?.id}'),",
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
        self.assertTrue(decision.run_preflight)
        self.assertEqual(decision.reason, "matched_asset_page_payroll_wiring")

    def test_missing_or_binary_asset_page_diff_fails_closed(self):
        missing = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff=None,
        )
        self.assertTrue(missing.run_preflight)
        self.assertEqual(missing.reason, "asset_page_diff_unavailable_fail_closed")

        binary = classifier.classify_paths(
            "pull_request",
            ["lib/pages/asset_management_page.dart"],
            asset_page_diff="Binary files a/lib/pages/asset_management_page.dart and b/lib/pages/asset_management_page.dart differ\n",
        )
        self.assertTrue(binary.run_preflight)

    def test_github_output_sanitizes_newlines(self):
        with tempfile.TemporaryDirectory() as tmp:
            out_file = Path(tmp) / "gh_output.txt"
            classifier.write_github_output(
                out_file,
                classifier.ScopeDecision(
                    run_preflight=False,
                    reason="unrelated\ninjected=1",
                ),
            )
            lines = out_file.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines), 2)
            self.assertEqual(lines[0], "run_preflight=false")
            self.assertEqual(lines[1], "reason=unrelated injected=1")


class ClassifierGitIntegrationTest(unittest.TestCase):
    def test_real_git_repo_unrelated_and_argument_wiring_edits(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            _git(repo, "init")
            _git(repo, "config", "user.email", "ci-test@example.com")
            _git(repo, "config", "user.name", "CI Test")

            page = repo / "lib" / "pages" / "asset_management_page.dart"
            page.parent.mkdir(parents=True, exist_ok=True)
            base_lines = [
                "import '../widgets/asset_payroll_snapshot_connection.dart';",
                "import '../services/asset_payroll_snapshot_store.dart';",
                *[f"// filler line {idx}" for idx in range(30)],
                "Widget buildPayroll() {",
                "  return AssetPayrollSnapshotConnection(",
                "    key: ValueKey('payroll-snapshot-owner-1'),",
                "    ownerId: 'u1',",
                "    initialMonth: DateTime(2026, 12),",
                "    createStore: (owner) => SupabasePayrollSnapshotStore(client, owner),",
                "  );",
                "}",
                *[f"// tail line {idx}" for idx in range(30)],
            ]
            page.write_text("\n".join(base_lines) + "\n", encoding="utf-8")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            # Commit 1: unrelated edit far from payroll wiring
            c1_lines = list(base_lines)
            c1_lines.append("// unrelated budget card change")
            page.write_text("\n".join(c1_lines) + "\n", encoding="utf-8")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "unrelated edit")
            d1 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertFalse(d1.run_preflight)
            self.assertEqual(d1.reason, "unrelated_asset_management_page_only")

            # Commit 2: argument-only edit inside AssetPayrollSnapshotConnection
            c2_lines = [
                "    initialMonth: DateTime(2027, 1)," if "initialMonth:" in l else l
                for l in c1_lines
            ]
            page.write_text("\n".join(c2_lines) + "\n", encoding="utf-8")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "update payroll initialMonth")
            d2 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertTrue(d2.run_preflight)
            self.assertEqual(d2.reason, "matched_asset_page_payroll_wiring")

            # Commit 3: missing parent ref fails closed
            d3 = classifier.evaluate_repo_scope(
                repo, "pull_request", base_ref="nonexistent_ref"
            )
            self.assertTrue(d3.run_preflight)
            self.assertEqual(d3.reason, "diff_unavailable_fail_closed")


class WorkflowContractTest(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_file = REPO_ROOT / classifier.WORKFLOW_PATH
        self.workflow_text = self.workflow_file.read_text(encoding="utf-8")

    def test_workflow_pull_request_paths_match_classifier_registry(self):
        paths = _extract_pull_request_paths(self.workflow_text)
        self.assertEqual(
            len(paths),
            len(set(paths)),
            "Duplicate entries detected in on.pull_request.paths",
        )
        self.assertEqual(
            set(paths),
            set(classifier.EXPECTED_PULL_REQUEST_PATHS),
            "Workflow on.pull_request.paths drifted from classifier registry",
        )
        # Ensure executed flutter drive driver is watched
        self.assertIn("test_driver/asset_triage_visual.dart", paths)

    def test_workflow_enforces_hardening_and_step_guards(self):
        checkout_count = len(re.findall(r"uses:\s*actions/checkout@", self.workflow_text))
        persist_false_count = len(
            re.findall(r"persist-credentials:\s*false", self.workflow_text)
        )
        self.assertGreaterEqual(checkout_count, 1)
        self.assertEqual(
            checkout_count,
            persist_false_count,
            "Every actions/checkout step must set persist-credentials: false",
        )
        self.assertIn("fetch-depth: 2", self.workflow_text)
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", self.workflow_text)
        self.assertIn("steps.scope.outputs.run_preflight == 'true'", self.workflow_text)
        self.assertIn(
            "if: always() && steps.scope.outputs.run_preflight == 'true'",
            self.workflow_text,
        )
        self.assertIn(
            "python3 -B test/scripts/test_classify_payroll_snapshot_scope.py -v",
            self.workflow_text,
        )
        # Ensure all heavy steps remain guarded by run_preflight
        guard_count = len(
            re.findall(
                r"steps\.scope\.outputs\.run_preflight == 'true'",
                self.workflow_text,
            )
        )
        self.assertGreaterEqual(
            guard_count,
            6,
            "All heavy Flutter, browser, contract, and artifact steps must be gated",
        )


if __name__ == "__main__":
    unittest.main()
