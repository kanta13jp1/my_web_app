#!/usr/bin/env python3
"""Contract tests for Jev expense and Jev Mario GitHub Actions workflow scope."""

from __future__ import annotations

from pathlib import Path, PurePosixPath
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
EXPENSE_WORKFLOW = ROOT / ".github/workflows/jev-expense-contract.yml"
MARIO_WORKFLOW = ROOT / ".github/workflows/jev-mario-lab.yml"
CONTRACT_SCRIPT = "scripts/test_jev_workflow_scope_contract.py"


def extract_pull_request_paths(workflow_text: str) -> list[str]:
    """Extract on.pull_request.paths entries without third-party YAML deps."""
    lines = workflow_text.splitlines()
    in_on = False
    in_pr = False
    in_paths = False
    paths: list[str] = []

    for line in lines:
        if re.match(r"^[A-Za-z0-9_-]+:", line):
            in_on = line.startswith("on:")
            in_pr = False
            in_paths = False
            continue
        if not in_on:
            continue
        if re.match(r"^  [A-Za-z0-9_-]+:", line):
            in_pr = line.strip().startswith("pull_request:")
            in_paths = False
            continue
        if not in_pr:
            continue
        if re.match(r"^    [A-Za-z0-9_-]+:", line):
            in_paths = line.strip().startswith("paths:")
            continue
        if in_paths:
            match = re.match(r"^      -\s+(.+?)\s*(?:#.*)?$", line)
            if match:
                raw = match.group(1).strip().strip("'\"")
                paths.append(raw)
    return paths


def glob_to_regex(pattern: str) -> re.Pattern[str]:
    """Translate a GitHub Actions path filter glob into a regex."""
    out: list[str] = ["^"]
    idx = 0
    length = len(pattern)
    while idx < length:
        if pattern[idx : idx + 3] == "**/":
            out.append("(?:.*/)?")
            idx += 3
        elif pattern[idx : idx + 2] == "**":
            out.append(".*")
            idx += 2
        elif pattern[idx] == "*":
            out.append("[^/]*")
            idx += 1
        elif pattern[idx] == "?":
            out.append("[^/]")
            idx += 1
        else:
            out.append(re.escape(pattern[idx]))
            idx += 1
    out.append("$")
    return re.compile("".join(out))


def matches_any_path(patterns: list[str], candidate: str) -> bool:
    normalized = candidate[2:] if candidate.startswith("./") else candidate
    return any(glob_to_regex(pat).match(normalized) for pat in patterns)


def extract_relative_ts_imports(source_path: Path) -> set[str]:
    text = source_path.read_text(encoding="utf-8")
    rel_dir = PurePosixPath(source_path.relative_to(ROOT).as_posix()).parent
    found: set[str] = set()
    for match in re.finditer(r"""from\s+['"](\.[^'"]+)['"]""", text):
        target = (rel_dir / match.group(1)).as_posix()
        found.add(target)
    return found


def extract_psql_migration_files(workflow_text: str) -> set[str]:
    return set(
        re.findall(r"psql\b[^\n]*-f\s+(supabase/migrations/[^\s'\"]+)", workflow_text)
    )


class JevWorkflowScopeContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.expense_text = EXPENSE_WORKFLOW.read_text(encoding="utf-8")
        cls.mario_text = MARIO_WORKFLOW.read_text(encoding="utf-8")
        cls.expense_paths = extract_pull_request_paths(cls.expense_text)
        cls.mario_paths = extract_pull_request_paths(cls.mario_text)

    def test_expense_workflow_does_not_duplicate_mario_workflow(self) -> None:
        self.assertNotIn("jev-mario-lab.yml", self.expense_text)
        self.assertNotRegex(self.expense_text, r"(?m)^  mario-lab:")

    def test_expense_workflow_avoids_overbroad_ai_hub_and_mario_globs(self) -> None:
        self.assertNotIn("supabase/functions/ai-hub/**", self.expense_paths)
        self.assertNotIn("lib/services/jev*", self.expense_paths)
        unrelated_candidates = [
            "supabase/functions/ai-hub/model_routing_fallback_test.ts",
            "supabase/functions/ai-hub/prompt_cache_1h.ts",
            "supabase/functions/ai-hub/jev_mario.ts",
            "lib/services/jev_mario_compact_service.dart",
            "lib/services/jev_mario_stage_telemetry_service.dart",
        ]
        for candidate in unrelated_candidates:
            self.assertFalse(
                matches_any_path(self.expense_paths, candidate),
                f"unrelated file should not trigger jev-expense-contract: {candidate}",
            )

    def test_expense_workflow_covers_all_ts_and_runtime_dependencies(self) -> None:
        required_files = {
            "supabase/functions/ai-hub/jev_expense.ts",
            "supabase/functions/ai-hub/jev_expense_test.ts",
            "supabase/functions/ai-hub/index.ts",
            "supabase/functions/ai-hub/action_access_policy.ts",
            "supabase/functions/deno.json",
            "supabase/migrations/20260921021418_jev_expense_quota.sql",
            "scripts/ci/install_deno_from_github.sh",
            "lib/widgets/expense_classification_review.dart",
            "lib/widgets/expense_semantic_search.dart",
            "test/widgets/expense_semantic_search_test.dart",
            "integration_test/jev_expense_review_test.dart",
            "test_driver/jev_expense_screenshots.dart",
            ".github/workflows/jev-expense-contract.yml",
            CONTRACT_SCRIPT,
        }
        for ts_rel in (
            "supabase/functions/ai-hub/jev_expense.ts",
            "supabase/functions/ai-hub/jev_expense_test.ts",
        ):
            required_files |= extract_relative_ts_imports(ROOT / ts_rel)

        for candidate in sorted(required_files):
            self.assertTrue(
                matches_any_path(self.expense_paths, candidate),
                f"jev-expense-contract.yml paths missed required dependency: {candidate}",
            )

    def test_expense_workflow_covers_all_non_mario_jev_services(self) -> None:
        services_dir = ROOT / "lib/services"
        non_mario_jev_files = sorted(
            p.relative_to(ROOT).as_posix()
            for p in services_dir.glob("jev*.dart")
            if not p.name.startswith("jev_mario")
        )
        self.assertTrue(non_mario_jev_files, "expected non-Mario jev*.dart services")
        for candidate in non_mario_jev_files:
            self.assertTrue(
                matches_any_path(self.expense_paths, candidate),
                f"jev-expense-contract.yml paths missed service: {candidate}",
            )

    def test_mario_workflow_covers_shared_quota_and_runtime_dependencies(self) -> None:
        required_files = {
            "supabase/functions/ai-hub/jev_mario.ts",
            "supabase/functions/ai-hub/jev_mario_test.ts",
            "supabase/functions/ai-hub/index.ts",
            "supabase/functions/ai-hub/action_access_policy.ts",
            "supabase/functions/deno.json",
            "scripts/ci/install_deno_from_github.sh",
            ".github/workflows/jev-mario-lab.yml",
            CONTRACT_SCRIPT,
        }
        required_files |= extract_psql_migration_files(self.mario_text)
        for ts_rel in (
            "supabase/functions/ai-hub/jev_mario.ts",
            "supabase/functions/ai-hub/jev_mario_test.ts",
        ):
            required_files |= extract_relative_ts_imports(ROOT / ts_rel)

        self.assertIn(
            "supabase/migrations/20260921021418_jev_expense_quota.sql",
            required_files,
        )
        for candidate in sorted(required_files):
            self.assertTrue(
                matches_any_path(self.mario_paths, candidate),
                f"jev-mario-lab.yml paths missed required dependency: {candidate}",
            )

    def test_both_workflows_enforce_hardening_and_least_privilege(self) -> None:
        for label, text in (
            ("jev-expense-contract.yml", self.expense_text),
            ("jev-mario-lab.yml", self.mario_text),
        ):
            with self.subTest(workflow=label):
                self.assertIn("workflow_dispatch:", text)
                self.assertRegex(text, r"(?m)^permissions:\s*\{\}$")
                self.assertRegex(text, r"(?m)^concurrency:\s*$")
                self.assertRegex(text, r"(?m)^  cancel-in-progress:\s*true$")
                self.assertIn("persist-credentials: false", text)
                self.assertNotRegex(text, r"(?m)^\s+[a-z-]+:\s*write\b")
                self.assertRegex(text, r"(?m)^    timeout-minutes:\s*[1-9][0-9]*$")

    def test_both_workflows_run_this_contract_test(self) -> None:
        for label, text in (
            ("jev-expense-contract.yml", self.expense_text),
            ("jev-mario-lab.yml", self.mario_text),
        ):
            with self.subTest(workflow=label):
                self.assertIn(CONTRACT_SCRIPT, text)


if __name__ == "__main__":
    unittest.main()
