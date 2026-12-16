#!/usr/bin/env python3
"""Tests for the E2E soak runner (Issue #6831).

The anomaly detectors are the point of the suite: a soak that cannot
distinguish chatter, an exception burst, and steady load degradation
from a healthy long run is not evidence. Every detector is tested both
as a pure function over a synthetic series (fast, deterministic) and
end to end through ``run_soak`` with injected scenario entries.
"""

from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import run_e2e_soak as soak  # noqa: E402


def flat_scenario(iterations: int, latency_ms: float = 10.0) -> dict:
    """Scenario pinning every iteration's latency (deterministic trend)."""
    return {i: {"latency_ms": latency_ms} for i in range(iterations)}


class ChatterDetectionTest(unittest.TestCase):
    def test_chatter_above_threshold_is_flagged(self) -> None:
        anomalies = soak.detect_chatter([9, 9, 40, 9], max_requests=27)
        self.assertEqual(len(anomalies), 1)
        self.assertEqual(anomalies[0]["kind"], "request_chatter")
        self.assertEqual(anomalies[0]["iteration"], 2)
        self.assertEqual(anomalies[0]["request_count"], 40)

    def test_chatter_at_threshold_is_not_flagged(self) -> None:
        self.assertEqual(soak.detect_chatter([9, 27, 9], max_requests=27), [])

    def test_chatter_integration_via_scenario(self) -> None:
        scenario = flat_scenario(6)
        scenario[3] = {"latency_ms": 10.0, "extra_requests": 30}
        report = soak.run_soak(iterations=6, scenario=scenario)
        self.assertTrue(report["summary"]["anomaly_detected"])
        self.assertIn("request_chatter", report["summary"]["anomaly_kinds"])
        self.assertEqual(report["iterations"][3]["request_count"], 39)


class ExceptionBurstDetectionTest(unittest.TestCase):
    def test_clustered_failures_are_flagged_as_one_burst(self) -> None:
        anomalies = soak.detect_exception_bursts(
            [0, 2, 2, 2, 0], window=3, min_failures=5
        )
        self.assertEqual(len(anomalies), 1)
        self.assertEqual(anomalies[0]["kind"], "exception_burst")
        self.assertEqual(anomalies[0]["failures_in_window"], 6)

    def test_spread_out_failures_are_not_a_burst(self) -> None:
        anomalies = soak.detect_exception_bursts(
            [2, 0, 0, 2, 0, 0, 2], window=3, min_failures=5
        )
        self.assertEqual(anomalies, [])

    def test_burst_integration_via_scenario(self) -> None:
        scenario = flat_scenario(6)
        for index in range(3):
            scenario[index] = {
                "latency_ms": 10.0,
                "force_fail": True,
                "extra_failures": 2,
            }
        report = soak.run_soak(iterations=6, scenario=scenario)
        self.assertTrue(report["summary"]["anomaly_detected"])
        self.assertIn("exception_burst", report["summary"]["anomaly_kinds"])
        self.assertEqual(report["iterations"][0]["failed"], 3)


class LoadDegradationDetectionTest(unittest.TestCase):
    def test_rising_latency_is_flagged(self) -> None:
        anomalies = soak.detect_load_degradation(
            [10.0, 10.0, 10.0, 40.0, 40.0, 40.0],
            ratio=1.5,
            min_delta_ms=5.0,
        )
        self.assertEqual(len(anomalies), 1)
        self.assertEqual(anomalies[0]["kind"], "load_degradation")
        self.assertEqual(anomalies[0]["first_half_mean_ms"], 10.0)
        self.assertEqual(anomalies[0]["second_half_mean_ms"], 40.0)

    def test_flat_latency_is_not_flagged(self) -> None:
        self.assertEqual(
            soak.detect_load_degradation(
                [10.0] * 6, ratio=1.5, min_delta_ms=5.0
            ),
            [],
        )

    def test_small_absolute_rise_is_not_flagged(self) -> None:
        # Ratio alone is not enough: a 1 ms -> 2 ms rise is 2x but trivial.
        self.assertEqual(
            soak.detect_load_degradation(
                [1.0, 1.0, 1.0, 2.0, 2.0, 2.0],
                ratio=1.5,
                min_delta_ms=5.0,
            ),
            [],
        )

    def test_trend_integration_via_scenario(self) -> None:
        scenario = {
            i: {"latency_ms": 10.0 + i * 10.0} for i in range(8)
        }
        report = soak.run_soak(iterations=8, scenario=scenario)
        self.assertTrue(report["summary"]["anomaly_detected"])
        self.assertIn("load_degradation", report["summary"]["anomaly_kinds"])


class CleanRunAndReportTest(unittest.TestCase):
    def test_clean_run_has_no_anomaly_and_full_series(self) -> None:
        report = soak.run_soak(iterations=6, scenario=flat_scenario(6))
        self.assertFalse(report["summary"]["anomaly_detected"])
        self.assertEqual(report["summary"]["anomaly_kinds"], [])
        self.assertEqual(report["summary"]["iterations"], 6)
        self.assertEqual(report["summary"]["failed"], 0)
        self.assertEqual(report["summary"]["passed"], 54)
        for item in report["iterations"]:
            self.assertEqual(item["request_count"], 9)
            self.assertEqual(item["result"], "pass")

    def test_report_states_raf_boundary_instead_of_faking_it(self) -> None:
        report = soak.run_soak(iterations=4, scenario=flat_scenario(4))
        boundary = report["boundaries"]["request_animation_frame"]
        self.assertIn("not_measured", boundary)
        self.assertIn("no browser", boundary)
        markdown = soak.render_markdown(report)
        self.assertIn("Measurement boundaries", markdown)
        self.assertIn("request_animation_frame", markdown)
        self.assertIn("not_measured", markdown)
        self.assertIn("No production endpoint is contacted", markdown)

    def test_report_markdown_lists_series_and_anomalies(self) -> None:
        scenario = flat_scenario(6)
        scenario[2] = {"latency_ms": 10.0, "extra_requests": 30}
        report = soak.run_soak(iterations=6, scenario=scenario)
        markdown = soak.render_markdown(report)
        self.assertIn("anomaly detected: YES", markdown)
        self.assertIn("request_chatter", markdown)
        self.assertIn("Per-iteration series", markdown)
        self.assertIn("| 2 | 10.0 | 39 |", markdown)

    def test_simulation_is_marked_honestly(self) -> None:
        expected_kind = {
            "chatter": "request_chatter",
            "burst": "exception_burst",
            "trend": "load_degradation",
        }
        for kind in soak.SIMULATION_KINDS:
            report = soak.run_soak(
                iterations=8,
                scenario=flat_scenario(8) if kind != "trend" else None,
                simulation_kind=kind,
            )
            self.assertTrue(report["simulation"], kind)
            self.assertTrue(report["summary"]["anomaly_detected"], kind)
            self.assertIn(
                expected_kind[kind], report["summary"]["anomaly_kinds"], kind
            )
            markdown = soak.render_markdown(report)
            self.assertIn("[SIMULATION]", markdown, kind)


class CliTest(unittest.TestCase):
    def test_cli_exit_zero_on_clean_run_and_writes_reports(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            scenario_file = Path(tmp) / "scenario.json"
            scenario_file.write_text(
                json.dumps({str(i): {"latency_ms": 10.0} for i in range(4)}),
                encoding="utf-8",
            )
            out_json = Path(tmp) / "report.json"
            out_md = Path(tmp) / "report.md"
            rc = soak.main(
                [
                    "--iterations", "4",
                    "--scenario-json", str(scenario_file),
                    "--out-json", str(out_json),
                    "--out-md", str(out_md),
                ]
            )
            self.assertEqual(rc, 0)
            saved = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertFalse(saved["summary"]["anomaly_detected"])
            self.assertIn("anomaly detected: no", out_md.read_text(encoding="utf-8"))

    def test_cli_exit_one_on_anomaly(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_json = Path(tmp) / "report.json"
            out_md = Path(tmp) / "report.md"
            rc = soak.main(
                [
                    "--iterations", "6",
                    "--simulate", "chatter",
                    "--out-json", str(out_json),
                    "--out-md", str(out_md),
                ]
            )
            self.assertEqual(rc, 1)
            saved = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertTrue(saved["simulation"])
            self.assertIn(
                "request_chatter", saved["summary"]["anomaly_kinds"]
            )
            self.assertIn("[SIMULATION]", out_md.read_text(encoding="utf-8"))


class WorkflowContractTest(unittest.TestCase):
    def test_workflow_is_scheduled_and_dispatch_only_not_pr_blocking(self) -> None:
        workflow = (
            ROOT / ".github/workflows/e2e-soak.yml"
        ).read_text(encoding="utf-8")
        self.assertIn("schedule:", workflow)
        self.assertIn("workflow_dispatch:", workflow)
        self.assertNotIn("pull_request", workflow)
        # Bounded, configurable duration.
        self.assertIn("duration_seconds", workflow)
        self.assertIn("iterations", workflow)
        self.assertIn("timeout-minutes:", workflow)
        # Full report to Job Summary + artifact.
        self.assertIn("GITHUB_STEP_SUMMARY", workflow)
        self.assertIn("upload-artifact", workflow)
        # Runner + its tests are executed.
        self.assertIn("scripts/run_e2e_soak_test.py", workflow)
        self.assertIn("scripts/run_e2e_soak.py", workflow)
        # Anomaly fails the job and notifies via the repo's alert-issue
        # pattern (dedupe by exact title, comment when already open).
        self.assertIn("gh issue create", workflow)
        self.assertIn("gh issue comment", workflow)
        self.assertIn("[SIMULATION]", workflow)


if __name__ == "__main__":
    unittest.main()
