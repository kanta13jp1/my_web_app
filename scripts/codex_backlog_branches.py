#!/usr/bin/env python3
"""Batch-audit stale and cleanup-candidate origin/codex/* branches.

Replaces the per-branch shell loop in .github/workflows/codex-backlog-check.yml
that ran `gh pr list --state closed --head "$head"` and `git cherry` serially
for every branch (timing out at 5 minutes once ~1,000 codex/* refs accumulated).
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from typing import Any, Callable, Sequence

REPO_PATTERN = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
ORIGIN_CODEX_PREFIX = "origin/codex/"
DEFAULT_BATCH_SIZE = 50
DEFAULT_CHERRY_WORKERS = 4
DEFAULT_CHERRY_TIMEOUT_SECONDS = 15
DEFAULT_CHERRY_BUDGET_SECONDS = 120
DEFAULT_MIN_AGE_DAYS = 7


@dataclass(frozen=True)
class BranchRef:
    branch: str
    committer_unix: int
    ahead: int
    behind: int

    @property
    def head(self) -> str:
        return self.branch.removeprefix("origin/")


def parse_for_each_ref_lines(output: str) -> list[BranchRef]:
    """Parse `git for-each-ref` lines containing ahead/behind counts."""
    refs: list[BranchRef] = []
    for raw_line in output.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) != 3:
            continue
        branch, ts_text, ab_text = parts
        if not branch.startswith(ORIGIN_CODEX_PREFIX):
            continue
        ab_parts = ab_text.split()
        if len(ab_parts) != 2:
            continue
        try:
            committer_unix = int(ts_text)
            ahead = int(ab_parts[0])
            behind = int(ab_parts[1])
        except ValueError:
            continue
        if ahead > 0:
            refs.append(
                BranchRef(
                    branch=branch,
                    committer_unix=committer_unix,
                    ahead=ahead,
                    behind=behind,
                )
            )
    return refs


def list_unmerged_codex_branches(
    base_ref: str = "origin/main",
    runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
) -> list[BranchRef]:
    """Return origin/codex/* branches with at least one commit ahead of base_ref."""
    fmt = f"%(refname:short)%09%(committerdate:unix)%09%(ahead-behind:{base_ref})"
    proc = runner(
        ["git", "for-each-ref", f"--format={fmt}", "refs/remotes/origin/codex"],
        text=True,
        capture_output=True,
        check=True,
    )
    return parse_for_each_ref_lines(proc.stdout)


def age_days_from_epoch(committer_unix: int, now_epoch: int) -> int:
    return (now_epoch - committer_unix) // 86400


def format_stale_lines(
    branches: Sequence[BranchRef],
    now_epoch: int,
    min_age_days: int = DEFAULT_MIN_AGE_DAYS,
) -> list[str]:
    lines: list[str] = []
    for ref in branches:
        age_days = age_days_from_epoch(ref.committer_unix, now_epoch)
        if age_days >= min_age_days:
            lines.append(f"- `{ref.branch}` ({ref.ahead} commits, {age_days}d old)")
    return lines


def build_closed_pr_graphql_query(
    owner: str,
    name: str,
    heads: Sequence[str],
) -> tuple[str, dict[str, Any]]:
    """Build a parameterized GraphQL query for up to batch_size branch names."""
    var_defs = ["$owner: String!", "$name: String!"]
    variables: dict[str, Any] = {"owner": owner, "name": name}
    fields: list[str] = []
    for idx, head in enumerate(heads):
        var_name = f"h{idx}"
        var_defs.append(f"${var_name}: String!")
        variables[var_name] = head
        fields.append(
            f"    b{idx}: pullRequests("
            f"states: [CLOSED, MERGED], "
            f"headRefName: ${var_name}, "
            f"first: 1, "
            f"orderBy: {{field: CREATED_AT, direction: DESC}}"
            f") {{ nodes {{ number title url mergedAt }} }}"
        )
    query = (
        f"query({', '.join(var_defs)}) {{\n"
        f"  repository(owner: $owner, name: $name) {{\n"
        + "\n".join(fields)
        + "\n  }\n}"
    )
    return query, variables


def format_closed_pr_node(node: dict[str, Any]) -> str:
    number = node.get("number")
    title = node.get("title") or ""
    url = node.get("url") or ""
    if number is None or not url:
        return ""
    return f"#{number} {title} - {url}"


def fetch_closed_prs_batched(
    repo: str,
    heads: Sequence[str],
    *,
    batch_size: int = DEFAULT_BATCH_SIZE,
    max_retries: int = 2,
    runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
    sleep_fn: Callable[[float], None] = time.sleep,
) -> tuple[dict[str, str], int]:
    """Fetch latest closed/merged PR per headRefName using batched GraphQL."""
    if not REPO_PATTERN.fullmatch(repo):
        raise ValueError(f"Invalid repository identifier: {repo!r}")
    if batch_size < 1:
        raise ValueError("batch_size must be at least 1")
    owner, name = repo.split("/", 1)
    found: dict[str, str] = {}
    batches = 0

    for start in range(0, len(heads), batch_size):
        chunk = list(heads[start : start + batch_size])
        batches += 1
        query, variables = build_closed_pr_graphql_query(owner, name, chunk)
        payload = json.dumps({"query": query, "variables": variables})

        parsed: dict[str, Any] | None = None
        for attempt in range(max_retries + 1):
            proc = runner(
                ["gh", "api", "graphql", "--input", "-"],
                input=payload,
                text=True,
                capture_output=True,
                check=False,
            )
            if proc.returncode == 0:
                try:
                    parsed = json.loads(proc.stdout)
                except ValueError:
                    parsed = None
                if isinstance(parsed, dict) and isinstance(
                    parsed.get("data", {}).get("repository"), dict
                ):
                    break
            if attempt < max_retries:
                sleep_fn(min(2.0 * (attempt + 1), 5.0))

        if not isinstance(parsed, dict):
            print(
                f"[codex-backlog] Warning: GraphQL batch {batches} failed; skipping {len(chunk)} branches.",
                file=sys.stderr,
            )
            continue

        repo_data = parsed.get("data", {}).get("repository") or {}
        for idx, head in enumerate(chunk):
            entry = repo_data.get(f"b{idx}")
            nodes = entry.get("nodes") if isinstance(entry, dict) else None
            if isinstance(nodes, list) and nodes and isinstance(nodes[0], dict):
                formatted = format_closed_pr_node(nodes[0])
                if formatted:
                    found[head] = formatted

    return found, batches


def is_patch_equivalent(
    branch: str,
    *,
    base_ref: str = "origin/main",
    timeout_seconds: int = DEFAULT_CHERRY_TIMEOUT_SECONDS,
    runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
) -> bool:
    """Return True when every commit on branch is already patch-equivalent on base_ref."""
    if not branch.startswith(ORIGIN_CODEX_PREFIX):
        return False
    try:
        proc = runner(
            ["git", "cherry", base_ref, branch],
            text=True,
            capture_output=True,
            timeout=timeout_seconds,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return False
    if proc.returncode != 0:
        return False
    plus_count = 0
    minus_count = 0
    for line in proc.stdout.splitlines():
        if line.startswith("+"):
            plus_count += 1
        elif line.startswith("-"):
            minus_count += 1
    return plus_count == 0 and minus_count > 0


def build_cleanup_lines(
    branches: Sequence[BranchRef],
    open_pr_heads: set[str],
    closed_prs: dict[str, str],
    now_epoch: int,
    *,
    base_ref: str = "origin/main",
    cherry_workers: int = DEFAULT_CHERRY_WORKERS,
    cherry_timeout_seconds: int = DEFAULT_CHERRY_TIMEOUT_SECONDS,
    cherry_budget_seconds: float = DEFAULT_CHERRY_BUDGET_SECONDS,
    patch_checker: Callable[[str], bool] | None = None,
    monotonic_fn: Callable[[], float] = time.monotonic,
) -> tuple[list[str], dict[str, int]]:
    """Build cleanup lines, skipping expensive git-cherry checks when a closed PR already proves cleanup."""
    candidates = [ref for ref in branches if ref.head not in open_pr_heads]
    need_cherry = [ref for ref in candidates if ref.head not in closed_prs]
    patch_equiv_branches: set[str] = set()

    checker = (
        patch_checker
        if patch_checker is not None
        else (
            lambda b: is_patch_equivalent(
                b,
                base_ref=base_ref,
                timeout_seconds=cherry_timeout_seconds,
            )
        )
    )

    cherry_checked = 0
    cherry_skipped_budget = 0
    if need_cherry:
        deadline = monotonic_fn() + max(0.0, cherry_budget_seconds)
        if cherry_budget_seconds <= 0:
            cherry_skipped_budget = len(need_cherry)
        else:
            workers = max(1, min(cherry_workers, len(need_cherry)))
            with ThreadPoolExecutor(max_workers=workers) as executor:
                pending_iter = iter(need_cherry)
                in_flight: dict[Any, BranchRef] = {}
                exhausted = False

                while len(in_flight) < workers:
                    if monotonic_fn() >= deadline:
                        break
                    try:
                        ref = next(pending_iter)
                    except StopIteration:
                        exhausted = True
                        break
                    in_flight[executor.submit(checker, ref.branch)] = ref

                while in_flight:
                    remaining = deadline - monotonic_fn()
                    if remaining <= 0:
                        break
                    try:
                        for fut in as_completed(list(in_flight.keys()), timeout=remaining):
                            ref = in_flight.pop(fut)
                            cherry_checked += 1
                            try:
                                if fut.result():
                                    patch_equiv_branches.add(ref.branch)
                            except Exception as exc:
                                print(
                                    f"[codex-backlog] Warning: cherry check failed for {ref.branch}: {type(exc).__name__}",
                                    file=sys.stderr,
                                )
                            if not exhausted and monotonic_fn() < deadline:
                                try:
                                    next_ref = next(pending_iter)
                                    in_flight[executor.submit(checker, next_ref.branch)] = next_ref
                                except StopIteration:
                                    exhausted = True
                            break
                    except TimeoutError:
                        break

                if not exhausted:
                    cherry_skipped_budget += sum(1 for _ in pending_iter)
                if in_flight:
                    for fut in list(in_flight.keys()):
                        fut.cancel()
                    cherry_skipped_budget += len(in_flight)

    lines: list[str] = []
    for ref in candidates:
        closed_pr = closed_prs.get(ref.head, "")
        reason = ""
        if ref.branch in patch_equiv_branches:
            reason = "patch-equivalent to main"
        elif closed_pr:
            reason = "closed PR branch still present"
        if not reason:
            continue
        age_days = age_days_from_epoch(ref.committer_unix, now_epoch)
        line = f"- `{ref.branch}` ({ref.ahead} commits, {age_days}d old): {reason}"
        if closed_pr:
            line = f"{line}; {closed_pr}"
        lines.append(line)

    stats = {
        "candidates": len(candidates),
        "closed_pr_matches": sum(1 for ref in candidates if ref.head in closed_prs),
        "cherry_checked": cherry_checked,
        "cherry_skipped_budget": cherry_skipped_budget,
        "patch_equivalent": len(patch_equiv_branches),
        "cleanup_lines": len(lines),
    }
    return lines, stats


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--base-ref", default="origin/main")
    parser.add_argument("--open-pr-heads-file", required=True)
    parser.add_argument("--stale-out", required=True)
    parser.add_argument("--cleanup-out", required=True)
    parser.add_argument("--min-age-days", type=int, default=DEFAULT_MIN_AGE_DAYS)
    parser.add_argument("--batch-size", type=int, default=DEFAULT_BATCH_SIZE)
    parser.add_argument("--cherry-workers", type=int, default=DEFAULT_CHERRY_WORKERS)
    parser.add_argument(
        "--cherry-timeout-seconds",
        type=int,
        default=DEFAULT_CHERRY_TIMEOUT_SECONDS,
    )
    parser.add_argument(
        "--cherry-budget-seconds",
        type=float,
        default=DEFAULT_CHERRY_BUDGET_SECONDS,
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str] | None = None) -> int:
    started = time.monotonic()
    args = parse_args(argv)
    if not args.repo or not REPO_PATTERN.fullmatch(args.repo):
        print("[-] --repo (or GITHUB_REPOSITORY) must look like OWNER/REPO.", file=sys.stderr)
        return 1

    open_heads_text = Path(args.open_pr_heads_file).read_text(encoding="utf-8")
    open_pr_heads = {line.strip() for line in open_heads_text.splitlines() if line.strip()}

    now_epoch = int(time.time())
    branches = list_unmerged_codex_branches(base_ref=args.base_ref)
    stale_lines = format_stale_lines(branches, now_epoch=now_epoch, min_age_days=args.min_age_days)

    candidate_heads = [ref.head for ref in branches if ref.head not in open_pr_heads]
    closed_prs, batches = fetch_closed_prs_batched(
        args.repo,
        candidate_heads,
        batch_size=args.batch_size,
    )
    cleanup_lines, stats = build_cleanup_lines(
        branches,
        open_pr_heads,
        closed_prs,
        now_epoch=now_epoch,
        base_ref=args.base_ref,
        cherry_workers=args.cherry_workers,
        cherry_timeout_seconds=args.cherry_timeout_seconds,
        cherry_budget_seconds=args.cherry_budget_seconds,
    )

    Path(args.stale_out).write_text(
        ("\n".join(stale_lines) + "\n") if stale_lines else "",
        encoding="utf-8",
    )
    Path(args.cleanup_out).write_text(
        ("\n".join(cleanup_lines) + "\n") if cleanup_lines else "",
        encoding="utf-8",
    )

    elapsed = round(time.monotonic() - started, 2)
    print(
        f"[codex-backlog] unmerged={len(branches)} stale={len(stale_lines)} "
        f"candidates={stats['candidates']} graphql_batches={batches} "
        f"closed_pr_matches={stats['closed_pr_matches']} "
        f"cherry_checked={stats['cherry_checked']} "
        f"cherry_skipped_budget={stats['cherry_skipped_budget']} "
        f"patch_equivalent={stats['patch_equivalent']} "
        f"cleanup={stats['cleanup_lines']} elapsed={elapsed}s",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
