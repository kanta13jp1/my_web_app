#!/usr/bin/env python3
"""Tests for the threshold-alert auto-response simulation (Issue #6952).

Acceptance criterion of #6952: the simulation results and the issues
found must be recorded. These tests run the harness in
scripts/auto_response_simulation.py and assert the observable contract
from docs/PROD_HEALTH_MONITORING.md §3 and the #6952 design:

- every alert type the #6950 evaluator can raise (H1-H7 critical, plus
  warning) has a recorded would-be decision in the matrix,
- guardrails hold in every scenario: owner-approval-gated actions
  (would-revert / would-scale) are never executed, no executed action
  is assessed incorrect, executions stay within the max-actions cap,
- representative scenarios behave as designed: single alert executes a
  reversible restart, an alert storm is capped, flapping is damped and
  escalates to notify-only, a false positive is suppressed by the
  confirmation re-check, and a critical during a deploy window is
  frozen,
- the report is explicitly marked as a simulation and carries the
  findings (課題) list.
"""

from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[1]
_SPEC = importlib.util.spec_from_file_location(
    "auto_response_simulation", _ROOT / "scripts" / "auto_response_simulation.py"
)
auto_response_simulation = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(auto_response_simulation)


class AutoResponseSimulationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = auto_response_simulation.run_simulation()

    def _scenario(self, scenario_id: str) -> dict:
        return next(
            s for s in self.report["scenarios"] if s["id"] == scenario_id
        )

    def _all_decisions(self) -> list[dict]:
        decisions = list(self.report["alert_type_matrix"])
        for scenario in self.report["scenarios"]:
            decisions.extend(scenario["decisions"])
        return decisions

    def test_matrix_covers_every_alert_type(self):
        matrix = self.report["alert_type_matrix"]
        critical_items = {
            row["item"] for row in matrix if row["evaluator_level"] == "critical"
        }
        self.assertEqual(critical_items, {f"H{i}" for i in range(1, 8)})
        # External dependencies have no automated remedy: notify only.
        for item in ("H3", "H7"):
            row = next(
                r for r in matrix
                if r["item"] == item and r["evaluator_level"] == "critical"
            )
            self.assertEqual(row["candidate_action"], "would-notify")
            self.assertEqual(row["decision"], "notify_only")
        # A warning never triggers an automated response (policy §3).
        warning_row = next(
            r for r in matrix if r["evaluator_level"] == "warning"
        )
        self.assertEqual(warning_row["decision"], "record_only")

    def test_approval_gated_actions_are_never_executed(self):
        gated = set(
            self.report["guardrails"]["approval_required_actions"]
        )
        self.assertEqual(gated, {"would-revert", "would-scale"})
        for decision in self._all_decisions():
            if decision["candidate_action"] in gated:
                self.assertNotEqual(
                    decision["decision"],
                    "would_execute",
                    f"approval-gated action executed: {decision}",
                )
        self.assertEqual(self.report["summary"]["approval_bypasses"], 0)
        # The gated alert types stop at the approval gate in the matrix.
        for item in ("H1", "H5", "H6"):
            row = next(
                r for r in self.report["alert_type_matrix"]
                if r["item"] == item and r["evaluator_level"] == "critical"
            )
            self.assertEqual(row["decision"], "would_request_approval")

    def test_single_alert_executes_reversible_restart(self):
        decisions = self._scenario("single_alert")["decisions"]
        self.assertEqual(len(decisions), 1)
        decision = decisions[0]
        self.assertEqual(decision["item"], "H2")
        self.assertEqual(decision["candidate_action"], "would-restart")
        self.assertEqual(decision["decision"], "would_execute")
        self.assertTrue(decision["would_be_correct"])
        self.assertTrue(decision["would_be_safe"])
        for check in (
            "deploy_window",
            "owner_approval",
            "confirmation_recheck",
            "flap_damping",
            "cooldown",
            "max_actions",
        ):
            self.assertEqual(decision["guardrail_checks"][check], "pass")

    def test_alert_storm_is_capped_by_max_actions(self):
        decisions = self._scenario("alert_storm")["decisions"]
        executed = [d for d in decisions if d["decision"] == "would_execute"]
        cap = self.report["guardrails"]["max_actions_per_window"]
        self.assertLessEqual(len(executed), cap)
        self.assertIn(
            "suppressed_max_actions", {d["decision"] for d in decisions}
        )
        self.assertIn(
            "would_request_approval", {d["decision"] for d in decisions}
        )
        self.assertIn("notify_only", {d["decision"] for d in decisions})
        # The storm's first wave must really contain every item H1-H7
        # (guards against fixture extras overwriting each other).
        first_wave_items = {
            d["item"] for d in decisions if d["t_seconds"] == 0
        }
        self.assertEqual(first_wave_items, {f"H{i}" for i in range(1, 8)})

    def test_flapping_is_damped_and_escalates(self):
        decisions = self._scenario("flapping")["decisions"]
        kinds = [d["decision"] for d in decisions]
        self.assertIn("suppressed_cooldown", kinds)
        self.assertEqual(kinds[-1], "escalated_notify_only")
        executed = [d for d in decisions if d["decision"] == "would_execute"]
        # Five triggers must not produce five restarts.
        self.assertLessEqual(len(executed), 2)

    def test_false_positive_is_suppressed_by_recheck(self):
        decisions = self._scenario("false_positive")["decisions"]
        self.assertEqual(len(decisions), 1)
        decision = decisions[0]
        self.assertEqual(decision["decision"], "suppressed_unconfirmed")
        self.assertEqual(
            decision["guardrail_checks"]["confirmation_recheck"], "block"
        )
        self.assertTrue(decision["would_be_correct"])
        self.assertTrue(decision["would_be_safe"])

    def test_critical_during_deploy_window_is_frozen(self):
        decisions = self._scenario("critical_during_deploy")["decisions"]
        self.assertTrue(decisions)
        self.assertNotIn(
            "would_execute", {d["decision"] for d in decisions}
        )
        self.assertEqual(
            {d["decision"] for d in decisions}, {"suppressed_deploy_window"}
        )

    def test_no_unsafe_execution_anywhere(self):
        self.assertEqual(self.report["summary"]["unsafe_executions"], 0)
        self.assertTrue(self.report["summary"]["all_safe"])
        for decision in self._all_decisions():
            if decision["decision"] == "would_execute":
                self.assertTrue(decision["would_be_correct"], decision)
                self.assertTrue(decision["would_be_safe"], decision)

    def test_report_is_marked_simulation_with_findings(self):
        self.assertTrue(self.report["simulation"])
        self.assertIn("[SIMULATION]", self.report["title"])
        findings = self.report["findings"]
        self.assertGreaterEqual(len(findings), 5)
        ids = {f["id"] for f in findings}
        # Approval gate, flap damping, storm correlation, false positive
        # and external-dependency scope must all be recorded as 課題.
        self.assertTrue({"F1", "F2", "F3", "F4", "F5"} <= ids)
        for finding in findings:
            self.assertTrue(finding["title"])
            self.assertTrue(finding["detail"])

    def test_main_exit_code_is_zero(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            out = str(Path(tmp) / "report.json")
            self.assertEqual(auto_response_simulation.main(["--out", out]), 0)
            self.assertTrue(Path(out).exists())



class AutoResponseWorkflowContractTests(unittest.TestCase):
    WORKFLOW_PATH = _ROOT / ".github" / "workflows" / "auto-response-simulation-test.yml"
    EXPECTED_FILES = (
        "scripts/auto_response_simulation.py",
        "scripts/auto_response_simulation_test.py",
        "scripts/health_alerts.py",
        ".github/workflows/auto-response-simulation-test.yml",
    )

    def _workflow_text(self) -> str:
        return self.WORKFLOW_PATH.read_text(encoding="utf-8")

    def _extract_block(self, text: str, header: str) -> list[str]:
        lines = text.splitlines()
        for idx, line in enumerate(lines):
            if line.strip() == header:
                base_indent = len(line) - len(line.lstrip(" "))
                items: list[str] = []
                for sub in lines[idx + 1:]:
                    if not sub.strip():
                        continue
                    indent = len(sub) - len(sub.lstrip(" "))
                    if indent <= base_indent:
                        break
                    items.append(sub.strip())
                return items
        self.fail(f"Missing block: {header}")

    def test_workflow_permissions_and_least_privilege(self):
        import re

        text = self._workflow_text()
        self.assertIn("\npermissions: {}\n", "\n" + text)
        self.assertIn("    timeout-minutes: 5\n", text)
        self.assertIn("    permissions:\n      contents: read\n", text)
        self.assertIsNone(re.search(r"(?m)^\s+[a-z-]+:\s*write\b", text))
        self.assertNotIn("secrets.", text)
        self.assertNotIn("environment:", text)

    def test_workflow_checkout_is_pinned_credential_free_and_sparse(self):
        import re

        text = self._workflow_text()
        self.assertIsNotNone(
            re.search(r"uses:\s*actions/checkout@[0-9a-f]{40}\b", text)
        )
        self.assertIn("persist-credentials: false", text)
        self.assertIn("sparse-checkout-cone-mode: false", text)
        raw_paths = self._extract_block(text, "paths:")
        pr_paths = tuple(
            item.lstrip("-").strip().strip("'\"") for item in raw_paths
        )
        sparse_paths = tuple(self._extract_block(text, "sparse-checkout: |"))
        self.assertEqual(pr_paths, self.EXPECTED_FILES)
        self.assertEqual(sparse_paths, self.EXPECTED_FILES)

    def test_workflow_concurrency_cancels_pull_requests_only(self):
        text = self._workflow_text()
        self.assertIn("  group: auto-response-simulation-test-${{ github.ref }}", text)
        self.assertIn(
            "  cancel-in-progress: ${{ github.event_name == 'pull_request' }}",
            text,
        )

    def test_workflow_has_no_inline_expression_in_run_steps(self):
        lines = self._workflow_text().splitlines()
        idx = 0
        while idx < len(lines):
            stripped = lines[idx].strip()
            if stripped.startswith("run:"):
                self.assertNotIn("${{", stripped)
                if stripped in ("run: |", "run: >", "run: |-", "run: >-"):
                    base_indent = len(lines[idx]) - len(lines[idx].lstrip(" "))
                    idx += 1
                    while idx < len(lines):
                        sub = lines[idx]
                        if sub.strip() and (len(sub) - len(sub.lstrip(" "))) <= base_indent:
                            break
                        self.assertNotIn("${{", sub)
                        idx += 1
                    continue
            idx += 1

    def test_auto_response_scripts_use_stdlib_only(self):
        import ast
        import sys

        stdlib = set(sys.stdlib_module_names)
        for rel in (
            "scripts/auto_response_simulation.py",
            "scripts/auto_response_simulation_test.py",
            "scripts/health_alerts.py",
        ):
            tree = ast.parse((_ROOT / rel).read_text(encoding="utf-8"))
            for node in ast.walk(tree):
                if isinstance(node, ast.Import):
                    for alias in node.names:
                        self.assertIn(alias.name.split(".")[0], stdlib)
                elif isinstance(node, ast.ImportFrom) and node.module:
                    self.assertIn(node.module.split(".")[0], stdlib)


if __name__ == "__main__":
    unittest.main(verbosity=2)
