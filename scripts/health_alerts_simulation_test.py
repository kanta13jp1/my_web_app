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


if __name__ == "__main__":
    unittest.main(verbosity=2)
