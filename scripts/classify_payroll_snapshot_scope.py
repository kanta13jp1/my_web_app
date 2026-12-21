#!/usr/bin/env python3
"""Fail-Closed scope classifier for payroll-snapshot-preflight.yml."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

WORKFLOW_PATH = ".github/workflows/payroll-snapshot-preflight.yml"
CLASSIFIER_PATH = "scripts/classify_payroll_snapshot_scope.py"
CLASSIFIER_TEST_PATH = "test/scripts/test_classify_payroll_snapshot_scope.py"
SHARED_ASSET_PAGE_PATH = "lib/pages/asset_management_page.dart"

SELF_AND_WORKFLOW_PATHS = (
    WORKFLOW_PATH,
    CLASSIFIER_PATH,
    CLASSIFIER_TEST_PATH,
)

DIRECT_PAYROLL_PATHS = (
    "lib/services/asset_payroll_snapshot_store.dart",
    "lib/services/asset_payroll_snapshot_goal.dart",
    "test/services/asset_payroll_snapshot_goal_test.dart",
    "test/widgets/asset_payroll_snapshot_goal_test.dart",
    "lib/widgets/asset_payroll_snapshot_section.dart",
    "lib/widgets/asset_payroll_snapshot_connection.dart",
    "test/widgets/asset_payroll_snapshot_section_test.dart",
    "integration_test/payroll_snapshot_test.dart",
    "integration_test/payroll_snapshot_fixture.dart",
    "test_driver/asset_triage_visual.dart",
)

EXPECTED_PULL_REQUEST_PATHS = (
    *DIRECT_PAYROLL_PATHS,
    SHARED_ASSET_PAGE_PATH,
    *SELF_AND_WORKFLOW_PATHS,
)

CHANGED_LINE_PATTERNS = (
    re.compile(r"asset_payroll_snapshot_", re.IGNORECASE),
    re.compile(r"payroll[-_]snapshot", re.IGNORECASE),
    re.compile(r"PayrollSnapshot", re.IGNORECASE),
)

CONTEXT_WIRING_PATTERNS = (
    re.compile(r"AssetPayrollSnapshotConnection", re.IGNORECASE),
    re.compile(r"AssetPayrollSnapshotSection", re.IGNORECASE),
    re.compile(r"SupabasePayrollSnapshotStore", re.IGNORECASE),
    re.compile(r"payroll-snapshot-owner", re.IGNORECASE),
)


@dataclass(frozen=True)
class ScopeDecision:
    run_preflight: bool
    reason: str


def _sanitize_output_value(value: str) -> str:
    return value.replace("\r", " ").replace("\n", " ").strip()


def _normalize_path(path: str) -> str:
    normalized = path.replace("\\", "/").strip()
    while normalized.startswith("./"):
        normalized = normalized[2:]
    return normalized


def diff_matches_payroll_snapshot(diff_text: str) -> bool:
    """Return True if changed lines or widget-call context touch payroll snapshot wiring."""
    if not diff_text:
        return True

    changed_lines: list[str] = []
    context_lines: list[str] = []
    for line in diff_text.splitlines():
        if line.startswith("Binary files ") or line.startswith("GIT binary patch"):
            return True
        if line.startswith("+++ ") or line.startswith("--- ") or line.startswith("@@ "):
            continue
        if line.startswith("+") or line.startswith("-"):
            changed_lines.append(line[1:])
        elif line.startswith(" "):
            context_lines.append(line[1:])

    if not changed_lines:
        return True

    for body in changed_lines:
        if any(pattern.search(body) for pattern in CHANGED_LINE_PATTERNS):
            return True

    for body in context_lines:
        stripped = body.lstrip()
        if stripped.startswith("import "):
            continue
        if any(pattern.search(body) for pattern in CONTEXT_WIRING_PATTERNS):
            return True

    return False


def _git_changed_files(
    repo_root: Path, base_ref: str, head_ref: str
) -> list[str] | None:
    try:
        proc = subprocess.run(
            [
                "git",
                "-C",
                str(repo_root),
                "diff",
                "--no-renames",
                "--name-only",
                base_ref,
                head_ref,
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
    except OSError:
        return None
    if proc.returncode != 0:
        return None
    return [
        _normalize_path(line)
        for line in proc.stdout.splitlines()
        if line.strip()
    ]


def _git_file_diff(
    repo_root: Path, base_ref: str, head_ref: str, rel_path: str
) -> str | None:
    try:
        proc = subprocess.run(
            [
                "git",
                "-C",
                str(repo_root),
                "diff",
                "--no-renames",
                "-U10",
                base_ref,
                head_ref,
                "--",
                rel_path,
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
    except OSError:
        return None
    if proc.returncode != 0:
        return None
    return proc.stdout


def classify_paths(
    event_name: str,
    changed_files: list[str] | None,
    asset_page_diff: str | None = None,
) -> ScopeDecision:
    if event_name != "pull_request":
        return ScopeDecision(
            run_preflight=True,
            reason=f"non_pr_fail_closed:{_sanitize_output_value(event_name or 'unknown')}",
        )

    if changed_files is None:
        return ScopeDecision(
            run_preflight=True,
            reason="diff_unavailable_fail_closed",
        )

    normalized = [_normalize_path(p) for p in changed_files if p.strip()]
    if not normalized:
        return ScopeDecision(
            run_preflight=True,
            reason="empty_diff_fail_closed",
        )

    self_set = set(SELF_AND_WORKFLOW_PATHS)
    if any(path in self_set for path in normalized):
        return ScopeDecision(
            run_preflight=True,
            reason="self_or_workflow_changed",
        )

    direct_set = set(DIRECT_PAYROLL_PATHS)
    if any(path in direct_set for path in normalized):
        return ScopeDecision(
            run_preflight=True,
            reason="matched_direct_payroll_path",
        )

    if SHARED_ASSET_PAGE_PATH in normalized:
        if asset_page_diff is None:
            return ScopeDecision(
                run_preflight=True,
                reason="asset_page_diff_unavailable_fail_closed",
            )
        if diff_matches_payroll_snapshot(asset_page_diff):
            return ScopeDecision(
                run_preflight=True,
                reason="matched_asset_page_payroll_wiring",
            )
        return ScopeDecision(
            run_preflight=False,
            reason="unrelated_asset_management_page_only",
        )

    return ScopeDecision(
        run_preflight=False,
        reason="no_payroll_snapshot_paths_matched",
    )


def evaluate_repo_scope(
    repo_root: Path,
    event_name: str,
    base_ref: str = "HEAD^1",
    head_ref: str = "HEAD",
) -> ScopeDecision:
    if event_name != "pull_request":
        return classify_paths(event_name=event_name, changed_files=None)

    changed_files = _git_changed_files(repo_root, base_ref, head_ref)
    if changed_files is None:
        return classify_paths(event_name=event_name, changed_files=None)

    asset_page_diff: str | None = None
    if SHARED_ASSET_PAGE_PATH in changed_files:
        asset_page_diff = _git_file_diff(
            repo_root, base_ref, head_ref, SHARED_ASSET_PAGE_PATH
        )

    return classify_paths(
        event_name=event_name,
        changed_files=changed_files,
        asset_page_diff=asset_page_diff,
    )


def write_github_output(output_path: Path, decision: ScopeDecision) -> None:
    lines = [
        f"run_preflight={'true' if decision.run_preflight else 'false'}",
        f"reason={_sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Classify pull_request scope for payroll-snapshot-preflight.yml."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path.cwd(),
        help="Repository root directory.",
    )
    parser.add_argument(
        "--event-name",
        default=os.environ.get("EVENT_NAME", ""),
        help="GitHub Actions event name.",
    )
    parser.add_argument("--base-ref", default="HEAD^1")
    parser.add_argument("--head-ref", default="HEAD")
    parser.add_argument("--github-output", type=Path, default=None)
    args = parser.parse_args(argv)

    decision = evaluate_repo_scope(
        repo_root=args.repo_root,
        event_name=args.event_name,
        base_ref=args.base_ref,
        head_ref=args.head_ref,
    )
    if args.github_output is not None:
        write_github_output(args.github_output, decision)

    print(
        f"run_preflight={'true' if decision.run_preflight else 'false'} "
        f"reason={decision.reason}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
