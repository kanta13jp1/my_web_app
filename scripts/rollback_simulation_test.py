#!/usr/bin/env python3
"""Tests for the automatic-rollback simulation (Issue #6951).

Acceptance criterion of #6951: a simulation must confirm that the
pre-incident state can be restored. These tests run the harness in
scripts/rollback_simulation.py inside a temporary sandbox and assert
the observable contract from docs/PROD_HEALTH_MONITORING.md §3 / §6:

- after the simulated faulty deploy, rolling back restores the exact
  pre-deploy state (same file set, same SHA-256 per file, including
  removal of files the faulty release added),
- the faulty state is actually different and is detected as critical
  (alert=True) by the merged evaluator before the rollback,
- after the rollback the evaluator is back to ok / alert=False,
- the report is explicitly marked as a simulation,
- the harness refuses to run outside a temporary sandbox, so it can
  never touch the production tree.
"""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[1]
_SPEC = importlib.util.spec_from_file_location(
    "rollback_simulation", _ROOT / "scripts" / "rollback_simulation.py"
)
rollback_simulation = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(rollback_simulation)


class RollbackSimulationTest(unittest.TestCase):
    def _run(self) -> dict:
        tmp = tempfile.TemporaryDirectory(prefix="rollback-sim-test-")
        self.addCleanup(tmp.cleanup)
        return rollback_simulation.run_simulation(Path(tmp.name))

    def test_rollback_restores_previous_state_exactly(self):
        report = self._run()
        self.assertTrue(report["restored"])
        self.assertEqual(
            report["pre_state_manifest"], report["restored_state_manifest"]
        )
        # The faulty release added a file; the rollback must remove it.
        self.assertIn("broken.js", report["faulty_state_manifest"])
        self.assertNotIn("broken.js", report["restored_state_manifest"])

    def test_faulty_deploy_is_detected_before_rollback(self):
        report = self._run()
        # The simulated deploy really changed the live state.
        self.assertNotEqual(
            report["pre_state_manifest"], report["faulty_state_manifest"]
        )
        faulty_step = next(
            s for s in report["steps"] if s["step"] == "faulty_deploy"
        )
        self.assertTrue(faulty_step["state_changed"])
        # Detection: evaluator sees the faulty state as critical + alert.
        self.assertEqual(report["detection_overall"], "critical")
        self.assertTrue(report["detection_alert"])
        # After rollback the evaluator is back to the healthy contract.
        self.assertEqual(report["post_rollback_overall"], "ok")
        self.assertFalse(report["post_rollback_alert"])

    def test_report_is_marked_simulation(self):
        report = self._run()
        self.assertTrue(report["simulation"])
        self.assertIn("[SIMULATION]", report["title"])

    def test_harness_refuses_non_sandbox_root(self):
        with self.assertRaises(ValueError):
            rollback_simulation.run_simulation(_ROOT)
        with self.assertRaises(ValueError):
            rollback_simulation.run_simulation(_ROOT / "docs")



class RollbackWorkflowContractTests(unittest.TestCase):
    WORKFLOW_PATH = _ROOT / ".github" / "workflows" / "rollback-simulation-test.yml"
    EXPECTED_FILES = (
        "scripts/rollback_simulation.py",
        "scripts/rollback_simulation_test.py",
        "scripts/health_alerts.py",
        ".github/workflows/rollback-simulation-test.yml",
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
        self.assertIn("  group: rollback-simulation-test-${{ github.ref }}", text)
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

    def test_rollback_scripts_use_stdlib_only(self):
        import ast
        import sys

        stdlib = set(sys.stdlib_module_names)
        for rel in (
            "scripts/rollback_simulation.py",
            "scripts/rollback_simulation_test.py",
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
