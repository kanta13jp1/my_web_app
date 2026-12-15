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


if __name__ == "__main__":
    unittest.main(verbosity=2)
