#!/usr/bin/env python3
"""Tests for the CI standard E2E viewpoint set runner (Issue #6828).

The broken-response cases are the point of the suite: the standard set is
only merge evidence if a 500, a silent empty 200, or an unrejected error
case is recorded as a failure *with its reason* in the report.
"""

from __future__ import annotations

import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import run_e2e_standard_set as runner  # noqa: E402


def case_by_id(report: dict, case_id: str) -> dict:
    for case in report["cases"]:
        if case["id"] == case_id:
            return case
    raise AssertionError(f"case not in report: {case_id}")


def override(area: str, kind: str, response: dict) -> dict:
    return {f"{area}:{kind}": response}


class RunE2EStandardSetTest(unittest.TestCase):
    def test_standard_set_covers_three_areas_with_three_cases_each(self) -> None:
        report = runner.run_standard_set()
        self.assertEqual(report["summary"]["total"], 9)
        ids = [case["id"] for case in report["cases"]]
        self.assertEqual(len(set(ids)), 9)
        for area in ("ai-hub", "growth-hub", "edge-function:shop-checkout"):
            kinds = {
                case["kind"]
                for case in report["cases"]
                if case["area"] == area
            }
            self.assertEqual(
                kinds, {"happy_path", "error_case_1", "error_case_2"}, area
            )

    def test_all_recorded_cases_pass_with_empty_reasons(self) -> None:
        report = runner.run_standard_set()
        self.assertEqual(report["summary"], {"total": 9, "passed": 9, "failed": 0})
        for case in report["cases"]:
            self.assertEqual(case["result"], "pass", case["id"])
            self.assertEqual(case["reason"], "", case["id"])

    def test_report_is_judgable_from_results_alone(self) -> None:
        report = runner.run_standard_set()
        for case in report["cases"]:
            # Input / expected output come from the generated viewpoint, so
            # a reader never has to open the implementation to judge a case.
            self.assertTrue(case["input"], case["id"])
            self.assertGreater(len(case["expected"]), 20, case["id"])
            self.assertTrue(case["actual"].startswith("HTTP "), case["id"])
        markdown = runner.render_markdown(report)
        self.assertIn("9/9 passed", markdown)
        for case in report["cases"]:
            self.assertIn(case["id"], markdown)
            self.assertIn("PASS", markdown)

    def test_happy_path_500_fails_with_reason(self) -> None:
        report = runner.run_standard_set(
            override("ai-hub", "happy_path", {"status": 500, "body": {"error": "boom"}})
        )
        case = case_by_id(report, "ai-hub/happy_path")
        self.assertEqual(case["result"], "fail")
        self.assertIn("expected HTTP 200, got 500", case["reason"])
        self.assertEqual(report["summary"]["failed"], 1)
        markdown = runner.render_markdown(report)
        self.assertIn("FAIL", markdown)
        self.assertIn("expected HTTP 200, got 500", markdown)

    def test_happy_path_silent_empty_200_fails(self) -> None:
        report = runner.run_standard_set(
            override(
                "edge-function:shop-checkout",
                "happy_path",
                {"status": 200, "body": {}},
            )
        )
        case = case_by_id(report, "edge-function:shop-checkout/happy_path")
        self.assertEqual(case["result"], "fail")
        self.assertIn("empty", case["reason"])

    def test_error_case_1_unrejected_request_fails(self) -> None:
        report = runner.run_standard_set(
            override(
                "ai-hub",
                "error_case_1",
                {"status": 200, "body": {"text": "answered anyway"}},
            )
        )
        case = case_by_id(report, "ai-hub/error_case_1")
        self.assertEqual(case["result"], "fail")
        self.assertIn("4xx rejection", case["reason"])

    def test_error_case_1_without_error_message_fails(self) -> None:
        report = runner.run_standard_set(
            override(
                "growth-hub", "error_case_1", {"status": 400, "body": {}}
            )
        )
        case = case_by_id(report, "growth-hub/error_case_1")
        self.assertEqual(case["result"], "fail")
        self.assertIn("no JSON 'error' message", case["reason"])

    def test_ai_hub_error_case_2_silent_empty_200_fails(self) -> None:
        report = runner.run_standard_set(
            override("ai-hub", "error_case_2", {"status": 200, "body": {}})
        )
        case = case_by_id(report, "ai-hub/error_case_2")
        self.assertEqual(case["result"], "fail")
        self.assertIn("silent empty 200", case["reason"])

    def test_error_case_2_unhandled_500_fails(self) -> None:
        for area in ("growth-hub", "edge-function:shop-checkout"):
            report = runner.run_standard_set(
                override(area, "error_case_2", {"status": 500, "body": {}})
            )
            case = case_by_id(report, f"{area}/error_case_2")
            self.assertEqual(case["result"], "fail", area)
            self.assertIn("500", case["reason"], area)

    def test_missing_viewpoint_is_a_failure_with_reason(self) -> None:
        original = runner.gen.generate_checklist
        try:
            runner.gen.generate_checklist = lambda files: ""  # type: ignore[misc]
            report = runner.run_standard_set()
        finally:
            runner.gen.generate_checklist = original  # type: ignore[misc]
        self.assertEqual(report["summary"]["failed"], 9)
        for case in report["cases"]:
            self.assertIn("standard viewpoint missing", case["reason"])

    def test_cli_exit_codes_and_report_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_json = Path(tmp) / "report.json"
            out_md = Path(tmp) / "report.md"
            rc = runner.main(
                ["--out-json", str(out_json), "--out-md", str(out_md)]
            )
            self.assertEqual(rc, 0)
            saved = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertEqual(saved["summary"]["passed"], 9)
            self.assertIn("9/9 passed", out_md.read_text(encoding="utf-8"))

            broken = copy.deepcopy(runner.RECORDED_RESPONSES)
            responses_file = Path(tmp) / "responses.json"
            responses_file.write_text(
                json.dumps(
                    {"ai-hub:happy_path": {"status": 503, "body": {}}}
                ),
                encoding="utf-8",
            )
            rc = runner.main(
                [
                    "--responses-json",
                    str(responses_file),
                    "--out-json",
                    str(out_json),
                    "--out-md",
                    str(out_md),
                ]
            )
            self.assertEqual(rc, 1)
            saved = json.loads(out_json.read_text(encoding="utf-8"))
            case = case_by_id(saved, "ai-hub/happy_path")
            self.assertEqual(case["result"], "fail")
            self.assertIn("got 503", case["reason"])
            self.assertIn("FAIL", out_md.read_text(encoding="utf-8"))

    def test_workflow_runs_the_set_as_a_blocking_ci_job(self) -> None:
        workflow = (
            ROOT / ".github/workflows/e2e-standard-set.yml"
        ).read_text(encoding="utf-8")
        self.assertIn("scripts/run_e2e_standard_set_test.py", workflow)
        self.assertIn("scripts/run_e2e_standard_set.py", workflow)
        self.assertIn("GITHUB_STEP_SUMMARY", workflow)
        # Unlike the advisory #6827 checklist workflow, this job is merge
        # evidence: it must be able to fail.
        self.assertNotIn("continue-on-error", workflow)


if __name__ == "__main__":
    unittest.main()
