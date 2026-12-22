#!/usr/bin/env python3
"""Fail-Closed scope classifier for asset-calendar-reflection-contract.yml."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

WORKFLOW_PATH = ".github/workflows/asset-calendar-reflection-contract.yml"
CLASSIFIER_PATH = "scripts/classify_asset_calendar_reflection_scope.py"
CLASSIFIER_TEST_PATH = (
    "test/scripts/test_classify_asset_calendar_reflection_scope.py"
)
SHARED_ASSET_PAGE_PATH = "lib/pages/asset_management_page.dart"

SELF_AND_WORKFLOW_PATHS = (
    WORKFLOW_PATH,
    CLASSIFIER_PATH,
    CLASSIFIER_TEST_PATH,
)

SQL_EXACT_PATHS = (
    "supabase/migrations/20261015170000_asset_calendar_reflections.sql",
)
SQL_PREFIX_PATHS = ("supabase/tests/asset_calendar_reflection",)

FLUTTER_SHARED_INFRA_EXACT_PATHS = (
    "pubspec.yaml",
    "pubspec.lock",
)
FLUTTER_SHARED_INFRA_PREFIXES = (".github/actions/setup-flutter-sdk/",)

CHROME_AND_FLUTTER_DART_PATHS = (
    "lib/models/asset_calendar_reflection.dart",
    "lib/services/asset_calendar_reflection_repository.dart",
    "lib/widgets/asset_calendar_reflection_panel.dart",
    "test/widgets/asset_calendar_dining_review_candidate_test.dart",
)

FLUTTER_ONLY_DART_PATHS = (
    "lib/widgets/asset_reflection_day_badge.dart",
    "lib/widgets/asset_calendar_refresh_control.dart",
    "lib/widgets/asset_month_end_snapshot_card.dart",
    "lib/services/asset_month_end_snapshot_service.dart",
    "test/models/asset_calendar_reflection_test.dart",
    "test/widgets/asset_calendar_reflection_panel_test.dart",
    "test/widgets/asset_calendar_refresh_control_test.dart",
    "test/e2e/asset_calendar_projection_test.dart",
    "test/services/asset_month_end_snapshot_service_test.dart",
)

EXPECTED_PULL_REQUEST_PATHS = (
    *SQL_EXACT_PATHS,
    "supabase/tests/asset_calendar_reflection*",
    *SELF_AND_WORKFLOW_PATHS,
    "lib/models/asset_calendar_reflection.dart",
    SHARED_ASSET_PAGE_PATH,
    "lib/services/asset_calendar_reflection_repository.dart",
    "lib/widgets/asset_calendar_reflection_panel.dart",
    "lib/widgets/asset_calendar_refresh_control.dart",
    "test/models/asset_calendar_reflection_test.dart",
    "lib/widgets/asset_reflection_day_badge.dart",
    "test/widgets/asset_calendar_reflection_panel_test.dart",
    "test/widgets/asset_calendar_refresh_control_test.dart",
    "test/e2e/asset_calendar_projection_test.dart",
    "test/widgets/asset_calendar_dining_review_candidate_test.dart",
    ".github/actions/setup-flutter-sdk/**",
    *FLUTTER_SHARED_INFRA_EXACT_PATHS,
    "lib/widgets/asset_month_end_snapshot_card.dart",
    "lib/services/asset_month_end_snapshot_service.dart",
    "test/services/asset_month_end_snapshot_service_test.dart",
)

# Patterns matching dining/reflection wiring (requires both flutter-focused and dining-chrome-widget).
REFLECTION_CHANGED_PATTERNS = (
    re.compile(r"asset_calendar_reflection", re.IGNORECASE),
    re.compile(r"AssetCalendarReflection", re.IGNORECASE),
    re.compile(r"AssetDiningReviewCandidate", re.IGNORECASE),
    re.compile(r"diningReviewCandidates", re.IGNORECASE),
    re.compile(r"_calendarReflection", re.IGNORECASE),
    re.compile(r"_calendarFlowReflections", re.IGNORECASE),
    re.compile(r"reflection_\$\{", re.IGNORECASE),
)

REFLECTION_CONTEXT_PATTERNS = (
    re.compile(r"AssetCalendarReflectionPanel", re.IGNORECASE),
    re.compile(r"AssetCalendarReflectionRepository", re.IGNORECASE),
    re.compile(r"AssetDiningReviewCandidate", re.IGNORECASE),
    re.compile(r"diningReviewCandidates", re.IGNORECASE),
    re.compile(r"_calendarFlowReflections", re.IGNORECASE),
    re.compile(r"_calendarReflections", re.IGNORECASE),
    re.compile(r"_calendarReflectionRevision", re.IGNORECASE),
    re.compile(r"_calendarReflectionOwner", re.IGNORECASE),
)

# Patterns matching non-Chrome reflection/snapshot/refresh widgets (requires flutter-focused only).
FLUTTER_ONLY_CHANGED_PATTERNS = (
    re.compile(r"asset_reflection_day_badge", re.IGNORECASE),
    re.compile(r"AssetReflectionDayBadge", re.IGNORECASE),
    re.compile(r"asset_calendar_refresh_control", re.IGNORECASE),
    re.compile(r"AssetCalendarRefreshControl", re.IGNORECASE),
    re.compile(r"asset_month_end_snapshot", re.IGNORECASE),
    re.compile(r"AssetMonthEndSnapshot", re.IGNORECASE),
    re.compile(r"_recentMonthEndSnapshotKeys", re.IGNORECASE),
    re.compile(r"_keyMonthEndRecordsSection", re.IGNORECASE),
    re.compile(r"month-end-\$\{", re.IGNORECASE),
)

FLUTTER_ONLY_CONTEXT_PATTERNS = (
    re.compile(r"AssetReflectionDayBadge", re.IGNORECASE),
    re.compile(r"AssetCalendarRefreshControl", re.IGNORECASE),
    re.compile(r"AssetMonthEndSnapshotCard", re.IGNORECASE),
    re.compile(r"AssetMonthEndSnapshotService", re.IGNORECASE),
    re.compile(r"_recentMonthEndSnapshotKeys", re.IGNORECASE),
    re.compile(r"_keyMonthEndRecordsSection", re.IGNORECASE),
)


@dataclass(frozen=True)
class ScopeDecision:
    run_sql: bool
    run_flutter: bool
    run_chrome: bool
    reason: str


def _sanitize_output_value(value: str) -> str:
    return value.replace("\r", " ").replace("\n", " ").strip()


def _normalize_path(path: str) -> str:
    normalized = path.replace("\\", "/").strip()
    while normalized.startswith("./"):
        normalized = normalized[2:]
    return normalized


def _is_sql_path(path: str) -> bool:
    return path in SQL_EXACT_PATHS or any(
        path.startswith(prefix) for prefix in SQL_PREFIX_PATHS
    )


def _is_flutter_shared_infra_path(path: str) -> bool:
    return path in FLUTTER_SHARED_INFRA_EXACT_PATHS or any(
        path.startswith(prefix) for prefix in FLUTTER_SHARED_INFRA_PREFIXES
    )


def analyze_asset_page_diff(diff_text: str) -> tuple[bool, bool, bool]:
    """Inspect diff of lib/pages/asset_management_page.dart.

    Returns (fail_closed, match_flutter, match_chrome).
    Uses -U4 hunks so neighboring widgets (e.g. AssetPayrollSnapshotConnection)
    outside the immediate 4-line window do not trigger false positives.
    """
    if not diff_text:
        return (True, True, True)

    changed_lines: list[str] = []
    context_lines: list[str] = []
    for line in diff_text.splitlines():
        if line.startswith("Binary files ") or line.startswith("GIT binary patch"):
            return (True, True, True)
        if line.startswith("+++ ") or line.startswith("--- ") or line.startswith("@@ "):
            continue
        if line.startswith("+") or line.startswith("-"):
            changed_lines.append(line[1:])
        elif line.startswith(" "):
            context_lines.append(line[1:])

    if not changed_lines:
        return (True, True, True)

    match_chrome = False
    match_flutter = False

    for body in changed_lines:
        if any(pattern.search(body) for pattern in REFLECTION_CHANGED_PATTERNS):
            match_flutter = True
            match_chrome = True
        elif any(pattern.search(body) for pattern in FLUTTER_ONLY_CHANGED_PATTERNS):
            match_flutter = True

    if not (match_flutter and match_chrome):
        for body in context_lines:
            stripped = body.lstrip()
            if stripped.startswith("import "):
                continue
            if any(pattern.search(body) for pattern in REFLECTION_CONTEXT_PATTERNS):
                match_flutter = True
                match_chrome = True
            elif any(
                pattern.search(body) for pattern in FLUTTER_ONLY_CONTEXT_PATTERNS
            ):
                match_flutter = True

    return (False, match_flutter, match_chrome)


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
                "-U4",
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
            run_sql=True,
            run_flutter=True,
            run_chrome=True,
            reason=f"non_pr_fail_closed:{_sanitize_output_value(event_name or 'unknown')}",
        )

    if changed_files is None:
        return ScopeDecision(
            run_sql=True,
            run_flutter=True,
            run_chrome=True,
            reason="diff_unavailable_fail_closed",
        )

    normalized = [_normalize_path(p) for p in changed_files if p.strip()]
    if not normalized:
        return ScopeDecision(
            run_sql=True,
            run_flutter=True,
            run_chrome=True,
            reason="empty_diff_fail_closed",
        )

    self_set = set(SELF_AND_WORKFLOW_PATHS)
    if any(path in self_set for path in normalized):
        return ScopeDecision(
            run_sql=True,
            run_flutter=True,
            run_chrome=True,
            reason="self_or_workflow_changed",
        )

    run_sql = False
    run_flutter = False
    run_chrome = False
    reasons: list[str] = []

    chrome_dart_set = set(CHROME_AND_FLUTTER_DART_PATHS)
    flutter_only_set = set(FLUTTER_ONLY_DART_PATHS)

    if any(_is_sql_path(path) for path in normalized):
        run_sql = True
        reasons.append("sql_contract_changed")

    if any(_is_flutter_shared_infra_path(path) for path in normalized):
        run_flutter = True
        run_chrome = True
        reasons.append("flutter_infra_changed")

    if any(path in chrome_dart_set for path in normalized):
        run_flutter = True
        run_chrome = True
        reasons.append("reflection_chrome_dart_changed")

    if any(path in flutter_only_set for path in normalized):
        run_flutter = True
        reasons.append("reflection_flutter_dart_changed")

    if SHARED_ASSET_PAGE_PATH in normalized:
        if asset_page_diff is None:
            return ScopeDecision(
                run_sql=True,
                run_flutter=True,
                run_chrome=True,
                reason="asset_page_diff_unavailable_fail_closed",
            )
        fail_closed, match_flutter, match_chrome = analyze_asset_page_diff(
            asset_page_diff
        )
        if fail_closed:
            return ScopeDecision(
                run_sql=True,
                run_flutter=True,
                run_chrome=True,
                reason="asset_page_diff_unparseable_fail_closed",
            )
        if match_chrome:
            run_flutter = True
            run_chrome = True
            reasons.append("asset_page_reflection_wiring")
        elif match_flutter:
            run_flutter = True
            reasons.append("asset_page_snapshot_or_badge_wiring")

    if reasons:
        return ScopeDecision(
            run_sql=run_sql,
            run_flutter=run_flutter,
            run_chrome=run_chrome,
            reason="+".join(reasons),
        )

    if SHARED_ASSET_PAGE_PATH in normalized:
        return ScopeDecision(
            run_sql=False,
            run_flutter=False,
            run_chrome=False,
            reason="unrelated_asset_management_page_only",
        )

    return ScopeDecision(
        run_sql=False,
        run_flutter=False,
        run_chrome=False,
        reason="no_calendar_reflection_paths_matched",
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
        f"run_sql={'true' if decision.run_sql else 'false'}",
        f"run_flutter={'true' if decision.run_flutter else 'false'}",
        f"run_chrome={'true' if decision.run_chrome else 'false'}",
        f"reason={_sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def write_step_summary(summary_path: Path, decision: ScopeDecision) -> None:
    lines = [
        "### Calendar reflection scope decision",
        "",
        f"- `run_sql`: `{'true' if decision.run_sql else 'false'}`",
        f"- `run_flutter`: `{'true' if decision.run_flutter else 'false'}`",
        f"- `run_chrome`: `{'true' if decision.run_chrome else 'false'}`",
        f"- `reason`: `{_sanitize_output_value(decision.reason)}`",
        "",
    ]
    with summary_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Classify pull_request scope for asset-calendar-reflection-contract.yml."
        )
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
    parser.add_argument("--summary-file", type=Path, default=None)
    args = parser.parse_args(argv)

    decision = evaluate_repo_scope(
        repo_root=args.repo_root,
        event_name=args.event_name,
        base_ref=args.base_ref,
        head_ref=args.head_ref,
    )
    if args.github_output is not None:
        write_github_output(args.github_output, decision)
    if args.summary_file is not None:
        write_step_summary(args.summary_file, decision)

    print(
        f"run_sql={'true' if decision.run_sql else 'false'} "
        f"run_flutter={'true' if decision.run_flutter else 'false'} "
        f"run_chrome={'true' if decision.run_chrome else 'false'} "
        f"reason={decision.reason}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
