"""Exercise the backlog workflow jq selectors and batched branch audit helper."""
import json
from pathlib import Path
import re
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import codex_backlog_branches as backlog_branches  # noqa: E402


def select_prs(variable, prs):
    source = (ROOT / ".github/workflows/codex-backlog-check.yml").read_text(encoding="utf-8")
    block = source.split(variable + "=$(gh pr list", 1)[1]
    expression = re.search(r"--jq '([\s\S]*?)'", block).group(1)
    result = subprocess.run(
        ["jq", "-r", expression],
        input=json.dumps(prs), text=True, capture_output=True, check=True,
    )
    return [row.split("\t") for row in result.stdout.splitlines()]


def fixture(number, branch, draft):
    return {
        "number": number, "headRefName": branch, "isDraft": draft,
        "title": "Synthetic PR", "url": "https://example.invalid/pull/" + str(number),
        "reviewDecision": "",
        "statusCheckRollup": [{"status": "COMPLETED", "conclusion": "SUCCESS"}],
    }


class CodexBacklogSelectionTest(unittest.TestCase):
    def test_conflict_candidates_include_drafts_and_ready_codex_prs(self):
        rows = select_prs("conflicted_prs", [
            fixture(1, "codex/draft", True),
            fixture(2, "codex/ready", False),
            fixture(3, "feature/other", True),
        ])
        self.assertEqual([row[0] for row in rows], ["1", "2"])
        self.assertEqual(rows[0][2], "[Draft] Synthetic PR")
        self.assertEqual(rows[1][2], "Synthetic PR")

    def test_ready_candidates_still_exclude_drafts(self):
        rows = select_prs("ready_prs", [
            fixture(1, "codex/draft", True),
            fixture(2, "codex/ready", False),
        ])
        self.assertEqual([row[0] for row in rows], ["2"])

    def test_failed_checks_do_not_become_ready(self):
        pr = fixture(1, "codex/failing", False)
        pr["statusCheckRollup"][0]["conclusion"] = "FAILURE"
        self.assertEqual(select_prs("ready_prs", [pr]), [])


class CodexBacklogBranchesTest(unittest.TestCase):
    def test_parse_for_each_ref_lines_keeps_only_unmerged_codex_refs(self):
        sample = "\n".join([
            "origin/codex/keep-me\t1700000000\t3 10",
            "origin/codex/merged-zero\t1700000000\t0 5",
            "origin/feature/ignore-me\t1700000000\t2 0",
            "malformed-line",
        ])
        refs = backlog_branches.parse_for_each_ref_lines(sample)
        self.assertEqual(len(refs), 1)
        self.assertEqual(refs[0].branch, "origin/codex/keep-me")
        self.assertEqual(refs[0].head, "codex/keep-me")
        self.assertEqual(refs[0].ahead, 3)

    def test_format_stale_lines_enforces_seven_day_threshold(self):
        now = 1_800_000_000
        refs = [
            backlog_branches.BranchRef("origin/codex/old", now - 7 * 86400, 2, 10),
            backlog_branches.BranchRef("origin/codex/fresh", now - 6 * 86400, 4, 1),
        ]
        lines = backlog_branches.format_stale_lines(refs, now_epoch=now)
        self.assertEqual(lines, ["- `origin/codex/old` (2 commits, 7d old)"])

    def test_graphql_query_uses_variables_without_interpolating_branch_names(self):
        tricky = 'codex/weird-"quote"-branch\n'
        query, variables = backlog_branches.build_closed_pr_graphql_query(
            "owner", "repo", [tricky, "codex/normal"]
        )
        self.assertNotIn(tricky, query)
        self.assertIn("headRefName: $h0", query)
        self.assertIn("headRefName: $h1", query)
        self.assertEqual(variables["h0"], tricky)
        self.assertEqual(variables["h1"], "codex/normal")

    def test_fetch_closed_prs_batched_splits_chunks_and_retries_transient_error(self):
        calls = []

        def fake_runner(cmd, *, input, text, capture_output, check):
            payload = json.loads(input)
            calls.append(payload["variables"])
            if len(calls) == 1:
                return subprocess.CompletedProcess(cmd, 1, "", "HTTP 504")
            repo_obj = {}
            for k, v in payload["variables"].items():
                if k.startswith("h"):
                    idx = k[1:]
                    if v == "codex/b1":
                        repo_obj[f"b{idx}"] = {
                            "nodes": [{
                                "number": 101,
                                "title": "Fix thing",
                                "url": "https://example.invalid/pull/101",
                                "mergedAt": "2026-12-01T00:00:00Z",
                            }]
                        }
                    else:
                        repo_obj[f"b{idx}"] = {"nodes": []}
            return subprocess.CompletedProcess(
                cmd, 0, json.dumps({"data": {"repository": repo_obj}}), ""
            )

        found, batches = backlog_branches.fetch_closed_prs_batched(
            "owner/repo",
            ["codex/b1", "codex/b2", "codex/b3"],
            batch_size=2,
            max_retries=1,
            runner=fake_runner,
            sleep_fn=lambda _s: None,
        )
        self.assertEqual(batches, 2)
        self.assertEqual(len(calls), 3)
        self.assertEqual(found, {"codex/b1": "#101 Fix thing - https://example.invalid/pull/101"})

    def test_build_cleanup_lines_skips_cherry_when_closed_pr_present_and_detects_patch_equiv(self):
        now = 1_800_000_000
        refs = [
            backlog_branches.BranchRef("origin/codex/open-pr", now - 10 * 86400, 1, 0),
            backlog_branches.BranchRef("origin/codex/closed-pr", now - 12 * 86400, 3, 5),
            backlog_branches.BranchRef("origin/codex/cherry-only", now - 15 * 86400, 2, 8),
            backlog_branches.BranchRef("origin/codex/unmerged", now - 20 * 86400, 4, 2),
        ]
        cherry_calls = []

        def fake_patch_checker(branch):
            cherry_calls.append(branch)
            return branch == "origin/codex/cherry-only"

        lines, stats = backlog_branches.build_cleanup_lines(
            refs,
            open_pr_heads={"codex/open-pr"},
            closed_prs={"codex/closed-pr": "#42 Done - https://example.invalid/pull/42"},
            now_epoch=now,
            patch_checker=fake_patch_checker,
        )
        self.assertEqual(sorted(cherry_calls), ["origin/codex/cherry-only", "origin/codex/unmerged"])
        self.assertEqual(
            lines,
            [
                "- `origin/codex/closed-pr` (3 commits, 12d old): closed PR branch still present; #42 Done - https://example.invalid/pull/42",
                "- `origin/codex/cherry-only` (2 commits, 15d old): patch-equivalent to main",
            ],
        )
        self.assertEqual(stats["closed_pr_matches"], 1)
        self.assertEqual(stats["cherry_checked"], 2)
        self.assertEqual(stats["cherry_skipped_budget"], 0)

    def test_build_cleanup_lines_respects_zero_cherry_budget(self):
        now = 1_800_000_000
        refs = [backlog_branches.BranchRef("origin/codex/no-pr", now - 10 * 86400, 1, 0)]
        called = []
        lines, stats = backlog_branches.build_cleanup_lines(
            refs,
            open_pr_heads=set(),
            closed_prs={},
            now_epoch=now,
            cherry_budget_seconds=0,
            patch_checker=lambda b: (called.append(b) or True),
        )
        self.assertEqual(called, [])
        self.assertEqual(lines, [])
        self.assertEqual(stats["cherry_skipped_budget"], 1)

    def test_workflow_uses_batched_helper_and_avoids_n_plus_one_closed_pr_loop(self):
        source = (ROOT / ".github/workflows/codex-backlog-check.yml").read_text(encoding="utf-8")
        self.assertIn("python3 scripts/codex_backlog_branches.py", source)
        self.assertNotIn("gh pr list --state closed --head", source)
        self.assertIn("fetch-tags: false", source)
        self.assertIn("issues: write", source)
        self.assertIn("contents: read", source)
        self.assertIn("pull-requests: read", source)


if __name__ == "__main__":
    unittest.main()
