#!/usr/bin/env python3
from __future__ import annotations

import ast
import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts"))

from check_daily_report_freshness import check  # noqa: E402

WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "daily-report-freshness-monitor.yml"
FRESHNESS_SCRIPT = REPO_ROOT / "scripts" / "check_daily_report_freshness.py"
STALENESS_SCRIPT = REPO_ROOT / "scripts" / "report_daily_report_staleness.py"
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


class DailyReportFreshnessTest(unittest.TestCase):
    def test_generic_daily_report_file_alone_is_not_fresh(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            root = Path(tmp_dir)
            report = root / "docs" / "daily-reports" / "2026-05-07.md"
            report.parent.mkdir(parents=True)
            report.write_text("# 自分株式会社 日次レポート 2026-05-07\n\n## AI大学更新\n", encoding="utf-8")

            result = check("2026-05-07", root, None)

        self.assertFalse(result["fresh"])
        self.assertTrue(result["signals"]["report_exists"])
        self.assertFalse(result["signals"]["report_marker"])

    def test_generated_marker_makes_report_fresh(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            root = Path(tmp_dir)
            report = root / "docs" / "daily-reports" / "2026-05-07.md"
            report.parent.mkdir(parents=True)
            report.write_text(
                "# Daily Report\n\n<!-- generated-by: github-actions -->\n",
                encoding="utf-8",
            )

            result = check("2026-05-07", root, None)

        self.assertTrue(result["fresh"])

    def test_matching_metrics_snapshot_can_corrobate_report_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            root = Path(tmp_dir)
            report = root / "docs" / "daily-reports" / "2026-05-07.md"
            metrics = root / "docs" / "metrics" / "daily-metrics.json"
            report.parent.mkdir(parents=True)
            metrics.parent.mkdir(parents=True)
            report.write_text("# Daily Report\n", encoding="utf-8")
            metrics.write_text(json.dumps({"report_date": "2026-05-07"}), encoding="utf-8")

            result = check("2026-05-07", root, None)

        self.assertTrue(result["fresh"])
        self.assertTrue(result["signals"]["metrics_report_date_matches"])


class DailyReportFreshnessWorkflowContractTest(unittest.TestCase):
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
            ".github/workflows/daily-report-freshness-monitor.yml",
            "scripts/check_daily_report_freshness.py",
            "scripts/report_daily_report_staleness.py",
            "test/scripts/test_daily_report_freshness.py",
            "test/scripts/test_daily_report_staleness_issue.py",
        ):
            self.assertIn(f'"{expected_path}"', text)

    def test_least_privilege_job_separation(self) -> None:
        contract_job = _extract_job_block(self.workflow_text, "contract")
        monitor_job = _extract_job_block(self.workflow_text, "monitor")
        report_job = _extract_job_block(self.workflow_text, "report-staleness")

        self.assertIn("if: github.event_name == 'pull_request'", contract_job)
        self.assertIn("contents: read", contract_job)
        self.assertNotIn(": write", contract_job)

        self.assertIn("if: github.event_name != 'pull_request'", monitor_job)
        self.assertIn("contents: read", monitor_job)
        self.assertNotIn(": write", monitor_job)

        self.assertIn("needs: monitor", report_job)
        self.assertIn("needs.monitor.outputs.fresh != 'true'", report_job)
        self.assertIn("issues: write", report_job)

    def test_actions_pinned_sparse_checkout_depth1_and_retention(self) -> None:
        uses_refs = [m.group(1) for line in self.workflow_text.splitlines() if (m := SHA_USES_RE.match(line))]
        self.assertGreaterEqual(len(uses_refs), 5)
        for ref in uses_refs:
            self.assertRegex(ref, FULL_SHA_RE, f"action must be pinned to a full 40-char SHA: {ref}")

        for job_name, expected_script in (
            ("contract", "scripts/check_daily_report_freshness.py"),
            ("monitor", "scripts/check_daily_report_freshness.py"),
            ("report-staleness", "scripts/report_daily_report_staleness.py"),
        ):
            block = _extract_job_block(self.workflow_text, job_name)
            self.assertIn("persist-credentials: false", block, job_name)
            self.assertIn("fetch-depth: 1", block, job_name)
            self.assertIn("sparse-checkout-cone-mode: false", block, job_name)
            self.assertIn("sparse-checkout: |", block, job_name)
            self.assertIn(expected_script, block, job_name)

        self.assertNotIn("fetch-depth: 50", self.workflow_text)
        m = re.search(r"(?m)^\s*retention-days:\s*(\d+)\s*$", self.workflow_text)
        self.assertIsNotNone(m, "upload-artifact must declare retention-days")
        self.assertLessEqual(int(m.group(1)), 14)

    def test_run_blocks_avoid_direct_expression_interpolation(self) -> None:
        blocks = _extract_run_blocks(self.workflow_text)
        self.assertGreaterEqual(len(blocks), 5)
        for block in blocks:
            self.assertNotIn("${{", block, f"direct expression interpolation in run block: {block!r}")

    def test_scripts_use_stdlib_only(self) -> None:
        stdlib = set(sys.stdlib_module_names)
        for script_path in (FRESHNESS_SCRIPT, STALENESS_SCRIPT):
            tree = ast.parse(script_path.read_text(encoding="utf-8"))
            for node in ast.walk(tree):
                if isinstance(node, ast.Import):
                    for alias in node.names:
                        self.assertIn(alias.name.split(".")[0], stdlib)
                elif isinstance(node, ast.ImportFrom) and node.module:
                    self.assertIn(node.module.split(".")[0], stdlib)

    def test_sparse_checkout_depth1_reads_origin_main_blobs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            tmp = Path(tmp_dir)
            bare = tmp / "origin.git"
            seed = tmp / "seed"
            sparse = tmp / "sparse"

            def run_git(args: list[str], cwd: Path) -> None:
                proc = subprocess.run(
                    ["git", *args],
                    cwd=cwd,
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(proc.returncode, 0, f"git {' '.join(args)} failed: {proc.stderr}")

            bare.mkdir()
            run_git(["init", "--bare", "--initial-branch=main"], bare)
            seed.mkdir()
            run_git(["init", "--initial-branch=main"], seed)
            run_git(["config", "user.email", "test@example.com"], seed)
            run_git(["config", "user.name", "Test"], seed)

            (seed / "scripts").mkdir()
            (seed / "scripts" / "check_daily_report_freshness.py").write_text("# stub\n", encoding="utf-8")
            (seed / "docs" / "daily-reports").mkdir(parents=True)
            (seed / "docs" / "daily-reports" / "2026-05-07.md").write_text(
                "# Daily Report\n<!-- generated-by: github-actions -->\n",
                encoding="utf-8",
            )
            (seed / "docs" / "metrics").mkdir(parents=True)
            (seed / "docs" / "metrics" / "daily-metrics.json").write_text(
                json.dumps({"report_date": "2026-05-07"}),
                encoding="utf-8",
            )
            (seed / "unrelated.txt").write_text("unused\n", encoding="utf-8")
            run_git(["add", "."], seed)
            run_git(["commit", "-m", "seed"], seed)
            run_git(["remote", "add", "origin", str(bare)], seed)
            run_git(["push", "origin", "main"], seed)

            run_git(["clone", "--depth=1", "--no-checkout", str(bare), str(sparse)], tmp)
            run_git(["sparse-checkout", "init", "--no-cone"], sparse)
            run_git(["sparse-checkout", "set", "scripts/check_daily_report_freshness.py"], sparse)
            run_git(["checkout", "main"], sparse)
            run_git(["fetch", "--depth=1", "--no-tags", "origin", "main", "--quiet"], sparse)

            self.assertTrue((sparse / "scripts" / "check_daily_report_freshness.py").exists())
            self.assertFalse((sparse / "unrelated.txt").exists())
            self.assertFalse((sparse / "docs" / "daily-reports" / "2026-05-07.md").exists())

            fresh = check("2026-05-07", sparse, "origin/main")
            stale = check("2026-05-08", sparse, "origin/main")

        self.assertTrue(fresh["fresh"])
        self.assertTrue(fresh["signals"]["report_marker"])
        self.assertTrue(fresh["signals"]["metrics_report_date_matches"])
        self.assertFalse(stale["fresh"])


if __name__ == "__main__":
    unittest.main()
