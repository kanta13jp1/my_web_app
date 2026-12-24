import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "release_readiness_gate.py"
spec = importlib.util.spec_from_file_location("release_readiness_gate", SCRIPT)
release_readiness_gate = importlib.util.module_from_spec(spec)
assert spec.loader is not None
sys.modules[spec.name] = release_readiness_gate
spec.loader.exec_module(release_readiness_gate)


class ReleaseReadinessGateTest(unittest.TestCase):
    def test_join_url_normalizes_slashes(self):
        self.assertEqual(
            release_readiness_gate.join_url("https://example.com/", "/project-gantt"),
            "https://example.com/project-gantt",
        )
        self.assertEqual(
            release_readiness_gate.join_url("https://example.com", "referral"),
            "https://example.com/referral",
        )

    def test_success_json_requires_dict_and_no_false_success_flag(self):
        self.assertTrue(release_readiness_gate.success_json({"success": True}))
        self.assertTrue(release_readiness_gate.success_json({"ok": True}))
        self.assertFalse(release_readiness_gate.success_json({"success": False}))
        self.assertFalse(release_readiness_gate.success_json([{"success": True}]))

    def test_render_markdown_counts_failures_and_skips(self):
        results = [
            release_readiness_gate.CheckResult(
                name="route /",
                category="production_http",
                status="success",
                detail="ok",
                target="https://example.com/",
                http_status=200,
            ),
            release_readiness_gate.CheckResult(
                name="Slack webhook",
                category="notification",
                status="skip",
                detail="missing",
            ),
            release_readiness_gate.CheckResult(
                name="tools-hub:wbs.project_overview",
                category="edge_hub",
                status="failure",
                detail="schema mismatch",
                http_status=200,
            ),
        ]
        rendered = "\n".join(release_readiness_gate.render_markdown(results))
        self.assertIn("- Overall: `failure`", rendered)
        self.assertIn("- Failed checks: `1`", rendered)
        self.assertIn("- Skipped checks: `1`", rendered)
        self.assertIn("tools-hub:wbs.project_overview", rendered)

    def test_request_text_retries_transient_5xx(self):
        calls = {"count": 0}
        original = release_readiness_gate._request_text_once

        def flaky_once(url, **kwargs):
            calls["count"] += 1
            if calls["count"] < 3:
                return 503, "propagating"
            return 200, "ok"

        release_readiness_gate._request_text_once = flaky_once
        self.addCleanup(
            setattr, release_readiness_gate, "_request_text_once", original
        )
        sleeps = []
        status, body = release_readiness_gate.request_text(
            "https://example.com/",
            attempts=3,
            retry_delay=30,
            sleep=sleeps.append,
        )
        self.assertEqual((status, body), (200, "ok"))
        self.assertEqual(calls["count"], 3)
        self.assertEqual(sleeps, [30, 30])

    def test_request_text_single_attempt_by_default(self):
        calls = {"count": 0}
        original = release_readiness_gate._request_text_once

        def failing_once(url, **kwargs):
            calls["count"] += 1
            return 503, "down"

        release_readiness_gate._request_text_once = failing_once
        self.addCleanup(
            setattr, release_readiness_gate, "_request_text_once", original
        )
        status, _ = release_readiness_gate.request_text("https://example.com/")
        self.assertEqual(status, 503)
        self.assertEqual(calls["count"], 1)

    def test_write_json_report_preserves_success_flag(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "release-readiness-test.json"
            release_readiness_gate.write_json_report(
                str(output),
                [
                    release_readiness_gate.CheckResult(
                        name="route /",
                        category="production_http",
                        status="success",
                        detail="ok",
                    )
                ],
            )
            payload = json.loads(output.read_text(encoding="utf-8"))
            self.assertTrue(payload["success"])
            self.assertEqual(payload["results"][0]["name"], "route /")


if __name__ == "__main__":
    unittest.main()
