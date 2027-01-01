#!/usr/bin/env python3
"""Simulation test for the health-alerts workflow (Issue #6950).

Feeds the same simulated anomaly snapshots that
.github/workflows/health-alerts.yml builds for its simulate=true dispatch
into the merged evaluator (scripts/health_alerts.py) and asserts the
observable contract from docs/PROD_HEALTH_MONITORING.md:

- two consecutive failures (current + previous snapshot) are critical,
- a critical overall result sets alert=True (owner notification fires),
- a healthy snapshot pair produces no alert.

Also guards the workflow wiring: the simulate path and the [SIMULATION]
labelling must stay in the workflow file.
"""

from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[1]
_SPEC = importlib.util.spec_from_file_location(
    "health_alerts", _ROOT / "scripts" / "health_alerts.py"
)
health_alerts = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(health_alerts)


def simulated_health(firebase_ok: bool, ef_ok: bool) -> dict:
    """Mirror of the fixture built by the workflow's simulate step."""
    return {
        "tickets": {"http_code": "200", "count": 0, "ok": True},
        "infra": {
            "firebase": {"code": "200" if firebase_ok else "000", "ok": firebase_ok},
            "get-home-dashboard": {
                "code": "200" if ef_ok else "500",
                "ok": ef_ok,
            },
            "guitar-recording-studio": {"code": "200", "ok": True},
            "health-check": {"code": "200", "ok": True},
        },
    }


def simulated_infra(firebase_ok: bool) -> dict:
    return {
        "firebase": {"code": "200" if firebase_ok else "000", "ok": firebase_ok},
        "supabase": {"all_ok": True, "results": "simulated"},
    }


class SimulationTest(unittest.TestCase):
    def test_simulated_anomaly_is_critical_and_alerts(self):
        result = health_alerts.evaluate_health(
            simulated_health(False, False),
            simulated_infra(False),
            simulated_health(False, False),
            simulated_infra(False),
            {"deploy_prod_status": "success"},
        )
        self.assertEqual(result["items"]["H1"]["level"], "critical")
        self.assertEqual(result["items"]["H2"]["level"], "critical")
        self.assertEqual(result["overall"], "critical")
        self.assertTrue(result["alert"])
        self.assertTrue(result["alert_reasons"])

    def test_healthy_snapshots_do_not_alert(self):
        result = health_alerts.evaluate_health(
            simulated_health(True, True),
            simulated_infra(True),
            simulated_health(True, True),
            simulated_infra(True),
            {"deploy_prod_status": "success"},
        )
        self.assertEqual(result["overall"], "ok")
        self.assertFalse(result["alert"])

    def test_workflow_wires_simulation_and_labelling(self):
        workflow = (_ROOT / ".github" / "workflows" / "health-alerts.yml").read_text(
            encoding="utf-8"
        )
        self.assertIn("scripts/health_alerts.py", workflow)
        self.assertIn("simulate", workflow)
        self.assertIn("[SIMULATION]", workflow)
        self.assertIn("gh issue create", workflow)



class HealthAlertsWorkflowContractTests(unittest.TestCase):
    WORKFLOW_PATH = _ROOT / ".github" / "workflows" / "health-alerts-test.yml"
    EXPECTED_FILES = (
        "scripts/health_alerts.py",
        "scripts/health_alerts_simulation_test.py",
        ".github/workflows/health-alerts.yml",
        ".github/workflows/health-alerts-test.yml",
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
        self.assertIn("  group: health-alerts-test-${{ github.ref }}", text)
        self.assertIn(
            "  cancel-in-progress: ${{ github.event_name == 'pull_request' }}",
            text,
        )

    def test_workflow_has_no_inline_expression_in_run_steps(self):
        text = self._workflow_text()
        for line in text.splitlines():
            if line.strip().startswith("run:"):
                self.assertNotIn("${{", line)

    def test_health_alerts_and_test_use_stdlib_only(self):
        import ast
        import sys

        stdlib = set(sys.stdlib_module_names)
        for rel in ("scripts/health_alerts.py", "scripts/health_alerts_simulation_test.py"):
            tree = ast.parse((_ROOT / rel).read_text(encoding="utf-8"))
            for node in ast.walk(tree):
                if isinstance(node, ast.Import):
                    for alias in node.names:
                        self.assertIn(alias.name.split(".")[0], stdlib)
                elif isinstance(node, ast.ImportFrom) and node.module:
                    self.assertIn(node.module.split(".")[0], stdlib)


if __name__ == "__main__":
    unittest.main(verbosity=2)
