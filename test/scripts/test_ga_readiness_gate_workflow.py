#!/usr/bin/env python3
"""Contract tests for .github/workflows/ga-readiness-gate.yml."""

from __future__ import annotations

import importlib.util
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github" / "workflows" / "ga-readiness-gate.yml"
GATE_SCRIPT_PATH = ROOT / "scripts" / "check_ga_readiness_gate.py"


def load_gate_module():
    spec = importlib.util.spec_from_file_location(
        "check_ga_readiness_gate", GATE_SCRIPT_PATH
    )
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def extract_indented_block(text: str, anchor: str) -> str:
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        if line.strip() == anchor:
            base_indent = len(line) - len(line.lstrip(" "))
            block = [line]
            for nxt in lines[idx + 1 :]:
                if nxt.strip() == "":
                    block.append(nxt)
                    continue
                indent = len(nxt) - len(nxt.lstrip(" "))
                if indent <= base_indent:
                    break
                block.append(nxt)
            return "\n".join(block)
    return ""


def parse_sparse_checkout_entries(text: str) -> list[str]:
    block = extract_indented_block(text, "sparse-checkout: |")
    entries: list[str] = []
    for line in block.splitlines()[1:]:
        stripped = line.strip()
        if stripped and not stripped.startswith("#"):
            entries.append(stripped)
    return entries


def parse_pull_request_paths(text: str) -> list[str]:
    pr_block = extract_indented_block(text, "pull_request:")
    paths_block = extract_indented_block(pr_block, "paths:")
    entries: list[str] = []
    for line in paths_block.splitlines()[1:]:
        stripped = line.strip()
        if stripped.startswith("- "):
            val = stripped[2:].strip().strip('"').strip("'")
            entries.append(val)
    return entries


def sparse_covers(entries: list[str], rel_path: str) -> bool:
    norm = "/" + rel_path.lstrip("/")
    for entry in entries:
        e = "/" + entry.lstrip("/")
        if e == norm:
            return True
        if e.endswith("/") and norm.startswith(e):
            return True
    return False


def pr_paths_cover(paths: list[str], rel_path: str) -> bool:
    for pattern in paths:
        if pattern == rel_path:
            return True
        if pattern.endswith("/**"):
            prefix = pattern[:-2]
            if rel_path.startswith(prefix):
                return True
    return False


class GaReadinessGateWorkflowContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")
        cls.gate_module = load_gate_module()

    def test_top_level_permissions_empty_and_job_least_privilege(self) -> None:
        self.assertIn("\npermissions: {}\n", self.workflow_text)
        self.assertNotRegex(
            self.workflow_text,
            r":\s*write\b",
            "GA readiness workflow must remain strictly read-only",
        )
        scope_job = extract_indented_block(self.workflow_text, "deployment-scope:")
        ga_job = extract_indented_block(self.workflow_text, "ga-readiness:")
        self.assertIn("actions: read", scope_job)
        self.assertIn("contents: read", ga_job)

    def test_checkout_disables_persist_credentials_and_pins_sha(self) -> None:
        self.assertRegex(
            self.workflow_text,
            r"uses:\s*actions/checkout@[0-9a-f]{40}\b",
        )
        self.assertIn("persist-credentials: false", self.workflow_text)

    def test_sparse_checkout_non_cone_covers_all_required_files_and_deno_deps(
        self,
    ) -> None:
        self.assertIn("sparse-checkout-cone-mode: false", self.workflow_text)
        entries = parse_sparse_checkout_entries(self.workflow_text)
        self.assertTrue(entries, "sparse-checkout block must not be empty")

        required_files = list(self.gate_module.REQUIRED_FILES) + [
            "scripts/check_ga_readiness_gate.py",
            "test/scripts/test_ga_readiness_gate_workflow.py",
            "supabase/functions/deno.json",
            "supabase/functions/app-hub/ga_readiness_test.ts",
            "supabase/functions/_shared/ai_compliance_guard.ts",
            "e2e/critical/smoke.spec.ts",
        ]
        for rel_path in required_files:
            self.assertTrue(
                sparse_covers(entries, rel_path),
                f"sparse-checkout is missing required path: {rel_path}",
            )

    def test_pull_request_paths_cover_all_required_files_and_runtime_deps(
        self,
    ) -> None:
        paths = parse_pull_request_paths(self.workflow_text)
        self.assertTrue(paths, "on.pull_request.paths must not be empty")
        self.assertNotIn("test/**", paths)

        required_targets = list(self.gate_module.REQUIRED_FILES) + [
            "scripts/check_ga_readiness_gate.py",
            "test/scripts/test_ga_readiness_gate_workflow.py",
            "supabase/functions/deno.json",
            "supabase/functions/app-hub/ga_readiness_test.ts",
            "supabase/functions/_shared/ai_compliance_guard.ts",
            "e2e/critical/smoke.spec.ts",
        ]
        for rel_path in required_targets:
            self.assertTrue(
                pr_paths_cover(paths, rel_path),
                f"on.pull_request.paths is missing required path: {rel_path}",
            )

    def test_artifact_upload_has_bounded_retention_days(self) -> None:
        self.assertRegex(
            self.workflow_text,
            r"uses:\s*actions/upload-artifact@[0-9a-f]{40}\b",
        )
        m = re.search(r"retention-days:\s*(\d+)", self.workflow_text)
        self.assertIsNotNone(m, "upload-artifact must set retention-days explicitly")
        assert m is not None
        days = int(m.group(1))
        self.assertGreaterEqual(days, 1)
        self.assertLessEqual(days, 14)

    def test_concurrency_only_cancels_pull_requests(self) -> None:
        self.assertIn(
            "cancel-in-progress: ${{ github.event_name == 'pull_request' }}",
            self.workflow_text,
        )
        self.assertNotIn("cancel-in-progress: true", self.workflow_text)

    def test_production_followup_scope_fail_closed_contract(self) -> None:
        self.assertIn(
            "uses: ./.github/workflows/production-followup-scope.yml",
            self.workflow_text,
        )
        self.assertIn(
            "if: github.event_name == 'workflow_run' && github.event.workflow_run.conclusion == 'success'",
            self.workflow_text,
        )
        self.assertIn(
            "always() && needs.deployment-scope.outputs.skip != 'true'",
            self.workflow_text,
        )

    def test_no_secrets_and_no_flutter_commands(self) -> None:
        self.assertNotIn("secrets.", self.workflow_text)
        self.assertNotIn("flutter analyze", self.workflow_text)
        self.assertNotIn("flutter test", self.workflow_text)

    def test_required_gate_tokens_and_self_contract_test_step_present(self) -> None:
        for token in (
            "GA Launch Readiness Gate",
            "check_ga_readiness_gate.py",
            "test_ga_readiness_gate_workflow.py",
            "deno check",
            "deno test",
            "Critical browser E2E",
        ):
            self.assertIn(token, self.workflow_text)

    def test_triggers_preserve_dispatch_pr_schedule_and_workflow_run(self) -> None:
        for trigger in (
            "workflow_dispatch:",
            "pull_request:",
            "schedule:",
            "workflow_run:",
        ):
            self.assertIn(trigger, self.workflow_text)

    def test_check_ga_readiness_gate_build_report_passes_on_repo(self) -> None:
        report = self.gate_module.build_report()
        self.assertTrue(report["success"], report["failures"])
        self.assertEqual(report["failure_count"], 0)
        self.assertEqual(len(report["axes"]), 5)


if __name__ == "__main__":
    unittest.main()
