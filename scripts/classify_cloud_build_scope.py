#!/usr/bin/env python3
"""Fail-closed scope classifier for .github/workflows/cloud-build.yml.

Skips the heavy Flutter Web release build ONLY when a pull_request diff is
strictly limited to documentation or the static contract test file (which the
lightweight `contract` job has already verified). Every other event, build
input change, unknown file, empty diff, or git lookup failure fails closed
(`run_build=true`).
"""

from __future__ import annotations

import argparse
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
import re
import subprocess
import sys

SKIP_BUILD_ONLY_FILES: frozenset[str] = frozenset(
    {
        "docs/CLOUD_FIRST_BUILD.md",
        "scripts/cloud_build_workflow_test.py",
    }
)

_HEX_SHA_RE = re.compile(r"^[0-9a-fA-F]{40}$")
_ZERO_SHA = "0" * 40


@dataclass(frozen=True)
class ScopeDecision:
    run_build: bool
    reason: str
    changed_count: int = 0


def _normalize_path(raw: str) -> str:
    norm = raw.replace("\\", "/").strip()
    while norm.startswith("./"):
        norm = norm[2:]
    return norm.lstrip("/")


def sanitize_output_value(value: str) -> str:
    return value.replace("\r", " ").replace("\n", " ").strip()


def classify_scope(
    event_name: str,
    changed_files: Sequence[str] | None,
) -> ScopeDecision:
    if event_name.strip() != "pull_request":
        return ScopeDecision(
            run_build=True,
            reason="non_pull_request_event",
            changed_count=0,
        )

    if changed_files is None:
        return ScopeDecision(
            run_build=True,
            reason="diff_unavailable_fail_closed",
            changed_count=0,
        )

    normalized = [p for p in (_normalize_path(x) for x in changed_files) if p]
    if not normalized:
        return ScopeDecision(
            run_build=True,
            reason="empty_diff_fail_closed",
            changed_count=0,
        )

    if all(path in SKIP_BUILD_ONLY_FILES for path in normalized):
        return ScopeDecision(
            run_build=False,
            reason="docs_or_contract_test_only",
            changed_count=len(normalized),
        )

    return ScopeDecision(
        run_build=True,
        reason="build_inputs_changed",
        changed_count=len(normalized),
    )


def _run_git(repo_root: Path, args: Sequence[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(repo_root), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        check=False,
    )


def _is_valid_sha(sha: str) -> bool:
    s = sha.strip()
    return bool(_HEX_SHA_RE.match(s)) and s != _ZERO_SHA


def collect_pr_changed_files(
    repo_root: Path,
    base_sha: str,
    head_sha: str,
) -> list[str] | None:
    parent_check = _run_git(repo_root, ["rev-parse", "--verify", "--quiet", "HEAD^1"])
    if parent_check.returncode == 0:
        diff = _run_git(
            repo_root,
            ["diff", "--no-renames", "--name-only", "HEAD^1", "HEAD"],
        )
        if diff.returncode == 0:
            return [line.strip() for line in diff.stdout.splitlines() if line.strip()]

    if _is_valid_sha(base_sha) and _is_valid_sha(head_sha):
        fetch = _run_git(
            repo_root,
            ["fetch", "--no-tags", "--depth=1", "origin", base_sha.strip(), head_sha.strip()],
        )
        if fetch.returncode == 0:
            diff = _run_git(
                repo_root,
                ["diff", "--no-renames", "--name-only", base_sha.strip(), head_sha.strip()],
            )
            if diff.returncode == 0:
                return [line.strip() for line in diff.stdout.splitlines() if line.strip()]

    return None


def write_github_output(output_path: Path, decision: ScopeDecision) -> None:
    run_build_val = "true" if decision.run_build else "false"
    reason_val = sanitize_output_value(decision.reason)
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write(f"run_build={run_build_val}\n")
        handle.write(f"reason={reason_val}\n")


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Fail-closed scope classifier for cloud-build.yml"
    )
    parser.add_argument("--event-name", required=True)
    parser.add_argument("--base-sha", default="")
    parser.add_argument("--head-sha", default="")
    parser.add_argument("--repo-root", default=".")
    parser.add_argument("--github-output", default="")
    args = parser.parse_args(argv)

    changed_files: list[str] | None = None
    if args.event_name.strip() == "pull_request":
        changed_files = collect_pr_changed_files(
            repo_root=Path(args.repo_root).resolve(),
            base_sha=args.base_sha,
            head_sha=args.head_sha,
        )

    decision = classify_scope(args.event_name, changed_files)
    print(
        f"cloud_build_scope run_build={'true' if decision.run_build else 'false'} "
        f"reason={sanitize_output_value(decision.reason)} "
        f"changed_count={decision.changed_count}"
    )

    if args.github_output:
        write_github_output(Path(args.github_output), decision)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
