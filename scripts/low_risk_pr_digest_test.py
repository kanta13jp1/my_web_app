#!/usr/bin/env python3
from __future__ import annotations

import ast
import re
import sys
import unittest
from pathlib import Path

from low_risk_pr_digest import classify_issue, classify_pr


REPO_ROOT = Path(__file__).resolve().parents[1]
WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "low-risk-pr-digestion.yml"
SCRIPT_PATH = REPO_ROOT / "scripts" / "low_risk_pr_digest.py"
SHA_USES_RE = re.compile(r"^\s*-?\s*uses:\s*([^\s#]+)")
FULL_SHA_RE = re.compile(r"^[^@]+@[0-9a-f]{40}$")


def _extract_run_blocks(text: str) -> list[str]:
    blocks: list[str] = []
    lines = text.splitlines()
    idx = 0
    while idx < len(lines):
        line = lines[idx]
        m = re.match(r"^(\s*)(?:-\s+)?run:\s*(.*)$", line)
        if not m:
            idx += 1
            continue
        base_indent = len(m.group(1))
        rest = m.group(2).strip()
        if rest in ("|", "|-", "|+", ">", ">-", ">+"):
            collected: list[str] = []
            idx += 1
            while idx < len(lines):
                nxt = lines[idx]
                if nxt.strip() and (len(nxt) - len(nxt.lstrip(" "))) <= base_indent:
                    break
                collected.append(nxt)
                idx += 1
            blocks.append("\n".join(collected))
        else:
            blocks.append(rest)
            idx += 1
    return blocks


def _extract_job_block(text: str, job_name: str) -> str:
    lines = text.splitlines()
    start = None
    for idx, line in enumerate(lines):
        if re.match(rf"^  {re.escape(job_name)}:\s*$", line):
            start = idx
            break
    if start is None:
        raise AssertionError(f"job {job_name!r} not found")
    end = len(lines)
    for idx in range(start + 1, len(lines)):
        if re.match(r"^  [a-zA-Z0-9_-]+:\s*$", lines[idx]):
            end = idx
            break
    return "\n".join(lines[start:end])


class LowRiskPrDigestTest(unittest.TestCase):
    def test_docs_only_pr_is_candidate(self) -> None:
        result = classify_pr(
            {
                "number": 1,
                "title": "docs: update runbook",
                "labels": [{"name": "documentation"}],
                "files": [{"path": "docs/automation/example.md", "additions": 12, "deletions": 2}],
            }
        )

        self.assertTrue(result["candidate"])
        self.assertEqual(result["risk"], "low")

    def test_migration_path_blocks_candidate(self) -> None:
        result = classify_pr(
            {
                "number": 2,
                "title": "fix migration",
                "labels": [{"name": "automation"}],
                "files": [{"path": "supabase/migrations/20260501000000_change.sql"}],
            }
        )

        self.assertFalse(result["candidate"])
        self.assertTrue(any("High-risk path" in reason for reason in result["stop_reasons"]))

    def test_workflow_with_secrets_keyword_blocks_candidate(self) -> None:
        result = classify_pr(
            {
                "number": 3,
                "title": "ci: adjust secret deploy",
                "labels": [{"name": "automation"}],
                "files": [{"path": ".github/workflows/deploy-prod.yml"}],
            }
        )

        self.assertFalse(result["candidate"])
        self.assertGreaterEqual(len(result["stop_reasons"]), 2)

    def test_large_file_count_blocks_candidate(self) -> None:
        result = classify_pr(
            {
                "number": 4,
                "title": "docs: bulk update",
                "labels": [{"name": "documentation"}],
                "files": [{"path": f"docs/bulk/{idx}.md"} for idx in range(13)],
            }
        )

        self.assertFalse(result["candidate"])
        self.assertTrue(any("Changed file count" in reason for reason in result["stop_reasons"]))

    def test_low_risk_issue_requires_low_risk_label(self) -> None:
        result = classify_issue(
            {
                "number": 5,
                "title": "Document a workflow",
                "labels": [{"name": "documentation"}],
            }
        )

        self.assertTrue(result["candidate"])

    def test_secret_issue_is_not_candidate(self) -> None:
        result = classify_issue(
            {
                "number": 6,
                "title": "Rotate production secret",
                "labels": [{"name": "documentation"}],
            }
        )

        self.assertFalse(result["candidate"])


class LowRiskPrDigestionWorkflowContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")

    def test_workflow_defaults_and_pr_concurrency_contract(self) -> None:
        text = self.workflow_text
        self.assertIn("\npermissions: {}\n", text)
        self.assertIn("cancel-in-progress: ${{ github.event_name == 'pull_request' }}", text)
        self.assertNotIn("secrets.", text)
        self.assertNotRegex(text, r"(?m)^\s*environment:")
        for expected_path in (
            ".github/workflows/low-risk-pr-digestion.yml",
            "scripts/low_risk_pr_digest.py",
            "scripts/low_risk_pr_digest_test.py",
        ):
            self.assertIn(f'"{expected_path}"', text)

    def test_least_privilege_job_separation(self) -> None:
        contract_job = _extract_job_block(self.workflow_text, "contract")
        digest_job = _extract_job_block(self.workflow_text, "digest")
        comment_job = _extract_job_block(self.workflow_text, "comment")

        self.assertIn("if: github.event_name == 'pull_request'", contract_job)
        self.assertIn("contents: read", contract_job)
        self.assertNotIn(": write", contract_job)

        self.assertIn("if: github.event_name != 'pull_request'", digest_job)
        self.assertIn("contents: read", digest_job)
        self.assertIn("pull-requests: read", digest_job)
        self.assertIn("issues: read", digest_job)
        self.assertNotIn(": write", digest_job)

        self.assertIn("needs: digest", comment_job)
        self.assertIn("github.event_name == 'workflow_dispatch'", comment_job)
        self.assertIn("inputs.comment_on_pr == 'true'", comment_job)
        self.assertIn("issues: write", comment_job)
        self.assertNotIn("actions/checkout@", comment_job)

    def test_all_actions_sha_pinned_and_sparse_checkout_hardened(self) -> None:
        uses_refs = [m.group(1) for line in self.workflow_text.splitlines() if (m := SHA_USES_RE.match(line))]
        self.assertGreaterEqual(len(uses_refs), 4)
        for ref in uses_refs:
            self.assertRegex(ref, FULL_SHA_RE, f"action must be pinned to a full 40-char SHA: {ref}")

        contract_job = _extract_job_block(self.workflow_text, "contract")
        digest_job = _extract_job_block(self.workflow_text, "digest")
        for job_name, block in (("contract", contract_job), ("digest", digest_job)):
            self.assertIn("persist-credentials: false", block, job_name)
            self.assertIn("sparse-checkout-cone-mode: false", block, job_name)
            self.assertIn("sparse-checkout: |", block, job_name)
            self.assertIn("scripts/low_risk_pr_digest.py", block, job_name)

    def test_artifact_retention_is_bounded(self) -> None:
        m = re.search(r"(?m)^\s*retention-days:\s*(\d+)\s*$", self.workflow_text)
        self.assertIsNotNone(m, "upload-artifact must declare retention-days")
        self.assertLessEqual(int(m.group(1)), 14)

    def test_run_blocks_avoid_direct_expression_interpolation(self) -> None:
        blocks = _extract_run_blocks(self.workflow_text)
        self.assertGreaterEqual(len(blocks), 4)
        for block in blocks:
            self.assertNotIn("${{", block, f"direct expression interpolation in run block: {block!r}")

    def test_digest_script_uses_stdlib_only(self) -> None:
        tree = ast.parse(SCRIPT_PATH.read_text(encoding="utf-8"))
        stdlib = set(sys.stdlib_module_names)
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    self.assertIn(alias.name.split(".")[0], stdlib)
            elif isinstance(node, ast.ImportFrom) and node.module:
                self.assertIn(node.module.split(".")[0], stdlib)


if __name__ == "__main__":
    unittest.main()
