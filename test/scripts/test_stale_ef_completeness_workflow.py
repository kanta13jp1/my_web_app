#!/usr/bin/env python3
"""Stdlib-only contract tests for .github/workflows/stale-ef-completeness-check.yml."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github" / "workflows" / "stale-ef-completeness-check.yml"
AUDIT_SCRIPT_PATH = ROOT / "scripts" / "audit_hub_migration_completeness.py"
COVERAGE_SCRIPT_PATH = ROOT / "scripts" / "check_ef_coverage.py"
AUDIT_TEST_PATH = ROOT / "test" / "scripts" / "test_audit_hub_migration_completeness.py"
SELF_TEST_PATH = Path(__file__).resolve()

REQUIRED_WATCH_PATHS = (
    "lib/**/*.dart",
    "supabase/functions/**",
    ".github/workflows/deploy-prod.yml",
    ".github/workflows/stale-ef-completeness-check.yml",
    "scripts/audit_hub_migration_completeness.py",
    "scripts/check_ef_coverage.py",
    "test/scripts/test_audit_hub_migration_completeness.py",
    "test/scripts/test_stale_ef_completeness_workflow.py",
)

REQUIRED_SPARSE_DIRS = (
    ".github",
    "lib",
    "scripts",
    "supabase/functions",
    "test/scripts",
)


def _extract_top_block(source: str, key: str) -> str:
    pattern = rf"(?ms)^{re.escape(key)}:[ \t]*\n(.*?)(?=^[A-Za-z0-9_-]+:|\Z)"
    match = re.search(pattern, source)
    if match is None:
        raise AssertionError(f"Missing top-level section: {key}")
    return match.group(1)


def _extract_event_block(on_block: str, event: str) -> str:
    pattern = rf"(?ms)^  {re.escape(event)}:[ \t]*\n(.*?)(?=^  [a-z_]+:|\Z)"
    match = re.search(pattern, on_block)
    if match is None:
        raise AssertionError(f"Missing trigger block: {event}")
    return match.group(1)


def _extract_paths(event_block: str) -> list[str]:
    match = re.search(
        r"(?ms)^    paths:[ \t]*\n((?:^      - .+\n?)+)",
        event_block,
    )
    if match is None:
        raise AssertionError("Missing paths list")
    items: list[str] = []
    for line in match.group(1).splitlines():
        item = line.strip()
        if item.startswith("- "):
            items.append(item[2:].strip().strip("'\""))
    return items


def _extract_job_block(jobs_block: str, job_name: str) -> str:
    pattern = rf"(?ms)^  {re.escape(job_name)}:[ \t]*\n(.*?)(?=^  [a-z0-9_-]+:[ \t]*\n|\Z)"
    match = re.search(pattern, jobs_block)
    if match is None:
        raise AssertionError(f"Missing job: {job_name}")
    return match.group(1)


def _extract_permissions(job_block: str) -> dict[str, str]:
    match = re.search(
        r"(?ms)^    permissions:[ \t]*\n((?:^      [a-z-]+:[ \t]*[a-z]+\n?)+)",
        job_block,
    )
    if match is None:
        raise AssertionError("Missing job permissions block")
    perms: dict[str, str] = {}
    for line in match.group(1).splitlines():
        stripped = line.strip()
        if ":" in stripped:
            key, val = stripped.split(":", 1)
            perms[key.strip()] = val.strip()
    return perms


def _extract_sparse_checkout(audit_block: str) -> list[str]:
    match = re.search(
        r"(?ms)^          sparse-checkout:[ \t]*\|[ \t]*\n((?:^            \S.*\n?)+)",
        audit_block,
    )
    if match is None:
        raise AssertionError("Missing sparse-checkout block")
    return [line.strip() for line in match.group(1).splitlines() if line.strip()]


class StaleEfCompletenessWorkflowContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")

    def test_required_files_exist(self) -> None:
        for path in (
            WORKFLOW_PATH,
            AUDIT_SCRIPT_PATH,
            COVERAGE_SCRIPT_PATH,
            AUDIT_TEST_PATH,
            SELF_TEST_PATH,
        ):
            self.assertTrue(path.is_file(), f"Missing required file: {path}")

    def test_triggers_preserve_schedule_dispatch_and_complete_paths(self) -> None:
        on_block = _extract_top_block(self.workflow_text, "on")
        self.assertRegex(on_block, r"(?m)^  workflow_dispatch:\s*$")
        schedule_block = _extract_event_block(on_block, "schedule")
        self.assertIn("cron:", schedule_block)

        for event_name in ("pull_request", "push"):
            ev_block = _extract_event_block(on_block, event_name)
            paths = _extract_paths(ev_block)
            self.assertEqual(
                len(paths),
                len(set(paths)),
                f"Duplicate path entries in {event_name}.paths",
            )
            for required in REQUIRED_WATCH_PATHS:
                self.assertIn(
                    required,
                    paths,
                    f"{required} missing from {event_name}.paths",
                )

        push_block = _extract_event_block(on_block, "push")
        self.assertIn("branches: [main]", push_block)

    def test_concurrency_only_cancels_pull_requests(self) -> None:
        concurrency_block = _extract_top_block(self.workflow_text, "concurrency")
        self.assertIn("group: ${{ github.workflow }}-${{ github.ref }}", concurrency_block)
        self.assertIn(
            "cancel-in-progress: ${{ github.event_name == 'pull_request' }}",
            concurrency_block,
        )

    def test_top_level_permissions_default_deny(self) -> None:
        self.assertRegex(self.workflow_text, r"(?m)^permissions:\s*\{\}\s*$")

    def test_least_privilege_permissions_and_failure_job_split(self) -> None:
        jobs_block = _extract_top_block(self.workflow_text, "jobs")
        audit_block = _extract_job_block(jobs_block, "audit")
        report_block = _extract_job_block(jobs_block, "report-failure")

        self.assertEqual(_extract_permissions(audit_block), {"contents": "read"})
        self.assertRegex(audit_block, r"(?m)^    timeout-minutes:\s*5\s*$")
        self.assertNotIn("issues:", audit_block)

        self.assertRegex(report_block, r"(?m)^    needs:\s*audit\s*$")
        self.assertEqual(_extract_permissions(report_block), {"issues": "write"})
        self.assertRegex(report_block, r"(?m)^    timeout-minutes:\s*5\s*$")
        self.assertIn(
            "    if: failure() && github.event_name != 'pull_request'\n",
            report_block,
        )
        self.assertNotIn("actions/checkout@", report_block)

    def test_checkout_uses_pinned_sha_no_persist_credentials_and_sparse_cone(
        self,
    ) -> None:
        jobs_block = _extract_top_block(self.workflow_text, "jobs")
        audit_block = _extract_job_block(jobs_block, "audit")
        checkout_matches = re.findall(r"uses:\s*(actions/checkout@[^\s#]+)", audit_block)
        self.assertEqual(len(checkout_matches), 1)
        self.assertRegex(checkout_matches[0], r"^actions/checkout@[0-9a-f]{40}$")
        self.assertIn("          persist-credentials: false\n", audit_block)

        sparse_entries = _extract_sparse_checkout(audit_block)
        self.assertEqual(len(sparse_entries), len(set(sparse_entries)))
        for required_dir in REQUIRED_SPARSE_DIRS:
            self.assertIn(
                required_dir,
                sparse_entries,
                f"{required_dir} missing from sparse-checkout cone",
            )

    def test_sparse_checkout_covers_all_audit_search_dirs(self) -> None:
        script_src = AUDIT_SCRIPT_PATH.read_text(encoding="utf-8")
        match = re.search(r"search_dirs\s*=\s*\[(.*?)\]", script_src, flags=re.DOTALL)
        self.assertIsNotNone(match, "search_dirs definition not found")
        joined_dirs: list[str] = []
        for call in re.finditer(r"os\.path\.join\(([^)]+)\)", match.group(1)):
            parts = re.findall(r'"([^"]+)"|\'([^\']+)\'', call.group(1))
            tokens = [a or b for a, b in parts]
            if tokens:
                joined_dirs.append("/".join(tokens))

        self.assertTrue(joined_dirs, "No directories extracted from search_dirs")
        jobs_block = _extract_top_block(self.workflow_text, "jobs")
        audit_block = _extract_job_block(jobs_block, "audit")
        sparse_entries = set(_extract_sparse_checkout(audit_block))
        for scanned_dir in joined_dirs:
            self.assertIn(
                scanned_dir,
                sparse_entries,
                f"Audit scanned dir '{scanned_dir}' is missing from sparse-checkout",
            )

    def test_audit_steps_run_contract_tests_and_both_validators(self) -> None:
        jobs_block = _extract_top_block(self.workflow_text, "jobs")
        audit_block = _extract_job_block(jobs_block, "audit")
        self.assertIn("test/scripts/test_audit_hub_migration_completeness.py", audit_block)
        self.assertIn("test/scripts/test_stale_ef_completeness_workflow.py", audit_block)
        self.assertIn("python3 -B scripts/audit_hub_migration_completeness.py", audit_block)
        self.assertIn("python3 -B scripts/check_ef_coverage.py", audit_block)

    def test_report_failure_deduplicates_open_stale_ef_issues(self) -> None:
        jobs_block = _extract_top_block(self.workflow_text, "jobs")
        report_block = _extract_job_block(jobs_block, "report-failure")
        script_uses = re.findall(r"uses:\s*(actions/github-script@[^\s#]+)", report_block)
        self.assertEqual(len(script_uses), 1)
        self.assertRegex(script_uses[0], r"^actions/github-script@[0-9a-f]{40}$")
        self.assertIn("listForRepo", report_block)
        self.assertIn("createComment", report_block)
        self.assertIn("issues.create", report_block)
        self.assertIn("labels: ['ops', 'stale-ef']", report_block)

    def test_no_secrets_or_shell_interpolation_of_untrusted_inputs(self) -> None:
        self.assertNotIn("secrets.", self.workflow_text)
        self.assertNotIn("github.event.pull_request.title", self.workflow_text)
        self.assertNotIn("github.event.pull_request.body", self.workflow_text)
        self.assertNotIn("github.head_ref", self.workflow_text)


if __name__ == "__main__":
    unittest.main()
