#!/usr/bin/env python3
"""Tests for scripts/prod_health_alert.py (Issue #6950).

Assertions target the evaluator's observable contract — per-item levels,
the overall level, and whether an owner notification (alert) must fire —
against the thresholds in docs/PROD_HEALTH_MONITORING.md.
"""

from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

_SPEC = importlib.util.spec_from_file_location(
    "prod_health_alert", Path(__file__).with_name("prod_health_alert.py")
)
pha = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(pha)


def pair(*, firebase=True, ef_down=(), supabase=True, tickets=True):
    infra_ef = {
        "firebase": {"code": "200" if firebase else "000", "ok": firebase},
        "get-home-dashboard": {"code": "500" if "get-home-dashboard" in ef_down else "200",
                               "ok": "get-home-dashboard" not in ef_down},
        "guitar-recording-studio": {"code": "500" if "guitar-recording-studio" in ef_down else "200",
                                    "ok": "guitar-recording-studio" not in ef_down},
        "health-check": {"code": "200", "ok": True},
    }
    return {
        "health": {
            "tickets": {"http_code": "200" if tickets else "500", "count": 0, "ok": tickets},
            "infra": infra_ef,
        },
        "infra": {
            "firebase": {"code": "200" if firebase else "000", "ok": firebase},
            "supabase": {"all_ok": supabase, "results": ""},
        },
    }


def levels(report):
    return {item["id"]: item["level"] for item in report["items"]}


class EvaluateTest(unittest.TestCase):
    def test_all_ok_no_alert(self):
        report = pha.evaluate(pair(), pair(), deploy_status={"conclusion": "success"})
        self.assertEqual(report["overall"], "ok")
        self.assertFalse(report["should_notify"])

    def test_h1_single_failure_is_warning_no_alert(self):
        report = pha.evaluate(pair(firebase=False), pair())
        self.assertEqual(levels(report)["H1"], "warning")
        self.assertEqual(report["overall"], "warning")
        self.assertFalse(report["should_notify"])

    def test_h1_two_consecutive_failures_is_critical_and_alerts(self):
        report = pha.evaluate(pair(firebase=False), pair(firebase=False))
        self.assertEqual(levels(report)["H1"], "critical")
        self.assertEqual(report["overall"], "critical")
        self.assertTrue(report["should_notify"])

    def test_h2_two_simultaneous_failures_is_critical(self):
        report = pha.evaluate(
            pair(ef_down=("get-home-dashboard", "guitar-recording-studio")), pair())
        self.assertEqual(levels(report)["H2"], "critical")
        self.assertTrue(report["should_notify"])

    def test_h2_single_ef_repeated_failure_is_critical(self):
        down = ("get-home-dashboard",)
        report = pha.evaluate(pair(ef_down=down), pair(ef_down=down))
        self.assertEqual(levels(report)["H2"], "critical")

    def test_h2_single_ef_first_failure_is_warning(self):
        report = pha.evaluate(pair(ef_down=("get-home-dashboard",)), pair())
        self.assertEqual(levels(report)["H2"], "warning")
        self.assertFalse(report["should_notify"])

    def test_h3_two_consecutive_false_is_critical(self):
        report = pha.evaluate(pair(supabase=False), pair(supabase=False))
        self.assertEqual(levels(report)["H3"], "critical")

    def test_h4_two_consecutive_failures_is_critical(self):
        report = pha.evaluate(pair(tickets=False), pair(tickets=False))
        self.assertEqual(levels(report)["H4"], "critical")

    def test_h5_not_evaluated_without_data_source(self):
        report = pha.evaluate(pair(), pair())
        self.assertEqual(levels(report)["H5"], "not_evaluated")
        self.assertEqual(report["overall"], "ok")

    def test_h5_ratio_thresholds(self):
        base = {"events": 100, "prev_events": 100, "new_issues": 1, "prev_new_issues": 1}
        warn = pha.evaluate(pair(), pair(), sentry_status={**base, "events": 250})
        self.assertEqual(levels(warn)["H5"], "warning")
        crit = pha.evaluate(pair(), pair(), sentry_status={**base, "events": 600})
        self.assertEqual(levels(crit)["H5"], "critical")
        fatal = pha.evaluate(pair(), pair(), sentry_status={**base, "fatal_new": True})
        self.assertEqual(levels(fatal)["H5"], "critical")

    def test_h6_failed_deploy_is_critical(self):
        report = pha.evaluate(pair(), pair(), deploy_status={"conclusion": "failure"})
        self.assertEqual(levels(report)["H6"], "critical")
        self.assertTrue(report["should_notify"])

    def test_h7_fallback_less_outage_is_critical(self):
        report = pha.evaluate(
            pair(), pair(),
            external_status=[{"name": "Stripe", "ok": False, "fallback_available": False}])
        self.assertEqual(levels(report)["H7"], "critical")
        degraded = pha.evaluate(
            pair(), pair(),
            external_status=[{"name": "Notion", "ok": False, "fallback_available": True}])
        self.assertEqual(levels(degraded)["H7"], "warning")


class SimulateAndCliTest(unittest.TestCase):
    def test_simulated_anomaly_reaches_critical_and_alerts(self):
        current, previous = pha.simulated_inputs()
        report = pha.evaluate(current, previous, deploy_status={"conclusion": "success"})
        self.assertEqual(report["overall"], "critical")
        self.assertTrue(report["should_notify"])
        self.assertEqual(levels(report)["H1"], "critical")

    def test_simulation_title_and_body_are_labelled(self):
        current, previous = pha.simulated_inputs()
        report = pha.evaluate(current, previous)
        title = pha.alert_title(report, simulation=True)
        self.assertIn("[SIMULATION]", title)
        body = pha.render_issue_body(report, simulation=True)
        self.assertIn("シミュレーション", body)
        real_title = pha.alert_title(report, simulation=False)
        self.assertNotIn("SIMULATION", real_title)

    def test_cli_simulate_writes_report_outputs_and_issue_body(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            rc = pha.main([
                "--simulate",
                "--output", str(tmp_path / "report.json"),
                "--issue-body", str(tmp_path / "issue.md"),
                "--issue-title-output", str(tmp_path / "title.txt"),
                "--github-output", str(tmp_path / "outputs.txt"),
            ])
            self.assertEqual(rc, 0)
            report = json.loads((tmp_path / "report.json").read_text(encoding="utf-8"))
            self.assertEqual(report["overall"], "critical")
            self.assertTrue(report["simulation"])
            outputs = (tmp_path / "outputs.txt").read_text(encoding="utf-8")
            self.assertIn("has_critical=true", outputs)
            self.assertIn("[SIMULATION]", (tmp_path / "title.txt").read_text(encoding="utf-8"))
            self.assertIn("シミュレーション", (tmp_path / "issue.md").read_text(encoding="utf-8"))

    def test_cli_real_files_all_ok(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            snap = pair()
            (tmp_path / "health.json").write_text(
                json.dumps(snap["health"]), encoding="utf-8")
            (tmp_path / "infra.json").write_text(
                json.dumps(snap["infra"]), encoding="utf-8")
            rc = pha.main([
                "--health-status", str(tmp_path / "health.json"),
                "--infra-status", str(tmp_path / "infra.json"),
                "--output", str(tmp_path / "report.json"),
                "--github-output", str(tmp_path / "outputs.txt"),
            ])
            self.assertEqual(rc, 0)
            outputs = (tmp_path / "outputs.txt").read_text(encoding="utf-8")
            self.assertIn("has_critical=false", outputs)
            self.assertIn("overall=ok", outputs)


if __name__ == "__main__":
    unittest.main(verbosity=2)
