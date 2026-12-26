#!/usr/bin/env python3
"""Fail-Closed scope classifier and result verifier for home-calendar-browser.yml."""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

WORKFLOW_PATH = ".github/workflows/home-calendar-browser.yml"
CLASSIFIER_PATH = "scripts/classify_home_calendar_browser_scope.py"
CLASSIFIER_TEST_PATH = "test/scripts/test_classify_home_calendar_browser_scope.py"
README_FEATURES_TEST_PATH = "test/readme_features_test.dart"

SELF_AND_WORKFLOW_PATHS = (
    WORKFLOW_PATH,
    CLASSIFIER_PATH,
    CLASSIFIER_TEST_PATH,
)

SHARED_INFRA_EXACT_PATHS = (
    "pubspec.yaml",
    "pubspec.lock",
)
SHARED_INFRA_PREFIXES = (".github/actions/setup-flutter-sdk/",)

DIRECT_EXACT_PATHS = (
    "lib/pages/home_page.dart",
    "lib/widgets/home_curated_calendar_section.dart",
    "lib/widgets/home_visibility_policy.dart",
    "lib/widgets/collapsible_home_section.dart",
    "lib/widgets/global_header_clock_bar.dart",
    "lib/models/home_daily_cashflow_summary.dart",
    "lib/utils/home_cashflow_bundle_loader.dart",
    "lib/services/abstinence_guard_store.dart",
    "lib/services/theme_service.dart",
)

DIRECT_GLOB_PATTERNS = (
    "lib/widgets/home_calendar_*.dart",
    "lib/utils/home_calendar_*.dart",
)

DIRECT_PREFIXES = ("lib/widgets/home_tier/",)

WORKFLOW_EXPECTED_PATHS = (
    WORKFLOW_PATH,
    CLASSIFIER_PATH,
    CLASSIFIER_TEST_PATH,
    "lib/pages/home_page.dart",
    "lib/widgets/home_calendar_*.dart",
    "lib/widgets/home_curated_calendar_section.dart",
    "lib/widgets/home_visibility_policy.dart",
    "lib/widgets/collapsible_home_section.dart",
    "lib/widgets/global_header_clock_bar.dart",
    "lib/widgets/home_tier/**",
    "lib/models/home_daily_cashflow_summary.dart",
    "lib/utils/home_calendar_*.dart",
    "lib/utils/home_cashflow_bundle_loader.dart",
    "lib/services/abstinence_guard_store.dart",
    "lib/services/theme_service.dart",
    README_FEATURES_TEST_PATH,
    ".github/actions/setup-flutter-sdk/**",
    "pubspec.yaml",
    "pubspec.lock",
)

TARGET_TEST_PREFIXES = (
    "Feature: HomePage follows system theme",
    "Feature: HomePage calendar can move between months",
    "Feature: HomePage default uses curated navigation sections",
    "Feature: HomePage calendar summary pills filter highlights",
    "Feature: HomePage calendar day shows slips and missing items",
)

COMBINED_TEST_NAME_REGEX = (
    "^(README Features Smoke Test )?Feature: HomePage "
    "(follows system theme"
    "|calendar can move between months"
    "|default uses curated navigation sections"
    "|calendar summary pills filter highlights"
    "|calendar day shows slips and missing items)"
)

EXPECTED_BROWSER_TEST_NAMES = (
    "README Features Smoke Test Feature: HomePage follows system theme (Brightness.dark)",
    "README Features Smoke Test Feature: HomePage follows system theme (Brightness.light)",
    "README Features Smoke Test Feature: HomePage calendar can move between months",
    "README Features Smoke Test Feature: HomePage default uses curated navigation sections",
    "README Features Smoke Test Feature: HomePage calendar summary pills filter highlights",
    "README Features Smoke Test Feature: HomePage calendar day shows slips and missing items",
)

_HUNK_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")
_GROUP_START_RE = re.compile(r"^\s*group\(\s*'README Features Smoke Test'\s*,")


@dataclass(frozen=True)
class ScopeDecision:
    run_calendar: bool
    reason: str
    changed_files: tuple[str, ...] = ()


@dataclass(frozen=True)
class TestBlock:
    start_line: int
    end_line: int
    is_target: bool
    label: str


@dataclass(frozen=True)
class VerificationResult:
    ok: bool
    passed_expected: tuple[str, ...]
    missing_expected: tuple[str, ...]
    failed_tests: tuple[str, ...]
    skipped_expected: tuple[str, ...]
    error_message: str = ""


def _sanitize_output_value(value: str) -> str:
    return value.replace("\r", " ").replace("\n", " ").strip()


def _normalize_path(path: str) -> str:
    return path.replace("\\", "/").strip()


def _is_direct_dependency(path: str) -> bool:
    if path in DIRECT_EXACT_PATHS:
        return True
    if any(path.startswith(prefix) for prefix in DIRECT_PREFIXES):
        return True
    return any(fnmatch.fnmatch(path, pattern) for pattern in DIRECT_GLOB_PATTERNS)


def _is_shared_infra(path: str) -> bool:
    if path in SHARED_INFRA_EXACT_PATHS:
        return True
    return any(path.startswith(prefix) for prefix in SHARED_INFRA_PREFIXES)


def _run_git(repo_root: Path, args: list[str]) -> tuple[int, str, str]:
    proc = subprocess.run(
        ["git", *args],
        cwd=str(repo_root),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return proc.returncode, proc.stdout, proc.stderr


def parse_readme_test_blocks(source: str) -> list[TestBlock] | None:
    """Parse top-level test blocks inside README Features Smoke Test group.

    Returns None when the structure cannot be parsed unambiguously (fail closed).
    """
    lines = source.splitlines()
    group_line_idx: int | None = None
    group_indent: int | None = None
    for idx, line in enumerate(lines):
        if _GROUP_START_RE.match(line):
            if group_line_idx is not None:
                return None
            group_line_idx = idx
            group_indent = len(line) - len(line.lstrip(" "))

    if group_line_idx is None or group_indent is None:
        return None

    group_end_idx: int | None = None
    for idx in range(group_line_idx + 1, len(lines)):
        line = lines[idx]
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip(" "))
        if indent == group_indent and line.strip() == "});":
            group_end_idx = idx
            break
    if group_end_idx is None:
        return None

    blocks: list[TestBlock] = []
    idx = group_line_idx + 1
    while idx < group_end_idx:
        raw = lines[idx]
        stripped = raw.strip()
        if not stripped or stripped.startswith("//"):
            idx += 1
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        if indent != group_indent + 2:
            return None

        if stripped.startswith("testWidgets("):
            end_marker = "});"
        elif stripped.startswith("for ("):
            end_marker = "}"
        else:
            return None

        start_idx = idx
        end_idx: int | None = None
        for scan in range(start_idx + 1, group_end_idx):
            scan_raw = lines[scan]
            if not scan_raw.strip():
                continue
            scan_indent = len(scan_raw) - len(scan_raw.lstrip(" "))
            if scan_indent == indent and scan_raw.strip() == end_marker:
                end_idx = scan
                break
        if end_idx is None:
            return None

        snippet = "\n".join(lines[start_idx : end_idx + 1])
        matched_prefixes = [p for p in TARGET_TEST_PREFIXES if p in snippet]
        label = matched_prefixes[0] if matched_prefixes else stripped[:80]
        blocks.append(
            TestBlock(
                start_line=start_idx + 1,
                end_line=end_idx + 1,
                is_target=bool(matched_prefixes),
                label=label,
            )
        )
        idx = end_idx + 1

    target_found = {
        prefix
        for block in blocks
        if block.is_target
        for prefix in TARGET_TEST_PREFIXES
        if prefix in "\n".join(lines[block.start_line - 1 : block.end_line])
    }
    if len(target_found) != len(TARGET_TEST_PREFIXES):
        return None
    return blocks


def extract_diff_changed_line_numbers(
    diff_text: str,
) -> tuple[set[int], set[int]] | None:
    """Return (old_lines, new_lines) touched in a -U0 unified diff."""
    if not diff_text.strip():
        return None
    old_lines: set[int] = set()
    new_lines: set[int] = set()
    saw_hunk = False
    for line in diff_text.splitlines():
        match = _HUNK_RE.match(line)
        if not match:
            continue
        saw_hunk = True
        old_start = int(match.group(1))
        old_count = 1 if match.group(2) is None else int(match.group(2))
        new_start = int(match.group(3))
        new_count = 1 if match.group(4) is None else int(match.group(4))
        if old_count > 0:
            old_lines.update(range(old_start, old_start + old_count))
        else:
            # Pure insertion: anchor line in old file must also be inside an unrelated block.
            old_lines.add(old_start)
        if new_count > 0:
            new_lines.update(range(new_start, new_start + new_count))
        else:
            # Pure deletion: anchor line in new file must also be inside an unrelated block.
            new_lines.add(new_start)
    if not saw_hunk:
        return None
    return old_lines, new_lines


def _all_lines_strictly_inside_unrelated_blocks(
    line_numbers: set[int],
    blocks: list[TestBlock],
) -> bool:
    if not line_numbers:
        return False
    unrelated = [b for b in blocks if not b.is_target]
    for ln in line_numbers:
        if not any(b.start_line <= ln <= b.end_line for b in unrelated):
            return False
    return True


def classify_readme_test_change(
    old_source: str,
    new_source: str,
    diff_text: str,
) -> ScopeDecision:
    old_blocks = parse_readme_test_blocks(old_source)
    new_blocks = parse_readme_test_blocks(new_source)
    if old_blocks is None or new_blocks is None:
        return ScopeDecision(
            run_calendar=True,
            reason="readme_test_parse_fail_closed",
        )
    touched = extract_diff_changed_line_numbers(diff_text)
    if touched is None:
        return ScopeDecision(
            run_calendar=True,
            reason="readme_test_diff_empty_fail_closed",
        )
    old_lines, new_lines = touched
    if _all_lines_strictly_inside_unrelated_blocks(
        old_lines, old_blocks
    ) and _all_lines_strictly_inside_unrelated_blocks(new_lines, new_blocks):
        return ScopeDecision(
            run_calendar=False,
            reason="readme_test_unrelated_blocks_only",
        )
    return ScopeDecision(
        run_calendar=True,
        reason="readme_test_target_or_shared_changed",
    )


def classify_changes(
    repo_root: Path,
    event_name: str,
    changed_files: list[str] | None = None,
) -> ScopeDecision:
    if event_name != "pull_request":
        return ScopeDecision(
            run_calendar=True,
            reason=f"non_pr_event:{_sanitize_output_value(event_name or 'unknown')}",
        )

    if changed_files is None:
        rc, out, _ = _run_git(
            repo_root,
            ["diff", "--no-renames", "--name-only", "HEAD^1", "HEAD"],
        )
        if rc != 0:
            return ScopeDecision(
                run_calendar=True,
                reason="git_diff_failed_fail_closed",
            )
        normalized = tuple(
            _normalize_path(line) for line in out.splitlines() if line.strip()
        )
    else:
        normalized = tuple(
            _normalize_path(item) for item in changed_files if item.strip()
        )

    if not normalized:
        return ScopeDecision(
            run_calendar=True,
            reason="empty_changed_files_fail_closed",
        )

    if any(path in SELF_AND_WORKFLOW_PATHS for path in normalized):
        return ScopeDecision(
            run_calendar=True,
            reason="self_or_workflow_changed",
            changed_files=normalized,
        )

    if any(_is_shared_infra(path) for path in normalized):
        return ScopeDecision(
            run_calendar=True,
            reason="shared_infra_changed",
            changed_files=normalized,
        )

    if any(_is_direct_dependency(path) for path in normalized):
        return ScopeDecision(
            run_calendar=True,
            reason="direct_dependency_changed",
            changed_files=normalized,
        )

    if README_FEATURES_TEST_PATH in normalized:
        rc_old, old_src, _ = _run_git(
            repo_root,
            ["show", f"HEAD^1:{README_FEATURES_TEST_PATH}"],
        )
        rc_new, new_src, _ = _run_git(
            repo_root,
            ["show", f"HEAD:{README_FEATURES_TEST_PATH}"],
        )
        rc_diff, diff_text, _ = _run_git(
            repo_root,
            [
                "diff",
                "--no-renames",
                "-U0",
                "HEAD^1",
                "HEAD",
                "--",
                README_FEATURES_TEST_PATH,
            ],
        )
        if rc_old != 0 or rc_new != 0 or rc_diff != 0:
            return ScopeDecision(
                run_calendar=True,
                reason="readme_test_git_lookup_failed_fail_closed",
                changed_files=normalized,
            )
        sub = classify_readme_test_change(old_src, new_src, diff_text)
        return ScopeDecision(
            run_calendar=sub.run_calendar,
            reason=sub.reason,
            changed_files=normalized,
        )

    return ScopeDecision(
        run_calendar=False,
        reason="no_watched_files_changed",
        changed_files=normalized,
    )


def verify_flutter_json_results(results_path: Path) -> VerificationResult:
    """Verify all expected browser test cases ran and passed in Flutter JSON output."""
    if not results_path.is_file():
        return VerificationResult(
            ok=False,
            passed_expected=(),
            missing_expected=EXPECTED_BROWSER_TEST_NAMES,
            failed_tests=(),
            skipped_expected=(),
            error_message=f"Result file not found: {results_path}",
        )

    try:
        raw_lines = results_path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        return VerificationResult(
            ok=False,
            passed_expected=(),
            missing_expected=EXPECTED_BROWSER_TEST_NAMES,
            failed_tests=(),
            skipped_expected=(),
            error_message=f"Failed to read result file: {exc}",
        )

    test_names_by_id: dict[int, str] = {}
    done_by_name: dict[str, tuple[str, bool, bool]] = {}
    failed_tests: list[str] = []

    for line in raw_lines:
        stripped = line.strip()
        if not stripped:
            continue
        try:
            event = json.loads(stripped)
        except json.JSONDecodeError as exc:
            return VerificationResult(
                ok=False,
                passed_expected=(),
                missing_expected=EXPECTED_BROWSER_TEST_NAMES,
                failed_tests=(),
                skipped_expected=(),
                error_message=f"Invalid JSON line in test results: {exc}",
            )
        if not isinstance(event, dict):
            continue
        ev_type = event.get("type")
        if ev_type == "testStart":
            test_obj = event.get("test")
            if isinstance(test_obj, dict) and isinstance(test_obj.get("id"), int):
                name = test_obj.get("name")
                if isinstance(name, str):
                    test_names_by_id[test_obj["id"]] = name
        elif ev_type == "testDone":
            tid = event.get("testID")
            if not isinstance(tid, int) or tid not in test_names_by_id:
                continue
            name = test_names_by_id[tid]
            result = str(event.get("result", ""))
            skipped = bool(event.get("skipped", False))
            hidden = bool(event.get("hidden", False))
            done_by_name[name] = (result, skipped, hidden)
            if not hidden and result != "success":
                failed_tests.append(name)

    passed_expected: list[str] = []
    missing_expected: list[str] = []
    skipped_expected: list[str] = []

    for expected in EXPECTED_BROWSER_TEST_NAMES:
        entry = done_by_name.get(expected)
        if entry is None:
            missing_expected.append(expected)
            continue
        result, skipped, hidden = entry
        if skipped or hidden:
            skipped_expected.append(expected)
        elif result == "success":
            passed_expected.append(expected)
        else:
            if expected not in failed_tests:
                failed_tests.append(expected)

    ok = (
        len(passed_expected) == len(EXPECTED_BROWSER_TEST_NAMES)
        and not missing_expected
        and not skipped_expected
        and not failed_tests
    )
    return VerificationResult(
        ok=ok,
        passed_expected=tuple(passed_expected),
        missing_expected=tuple(missing_expected),
        failed_tests=tuple(failed_tests),
        skipped_expected=tuple(skipped_expected),
    )


def _write_github_output(path: Path, decision: ScopeDecision) -> None:
    lines = [
        f"run_calendar={'true' if decision.run_calendar else 'false'}",
        f"reason={_sanitize_output_value(decision.reason)}",
    ]
    with path.open("a", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")


def _write_scope_summary(path: Path, decision: ScopeDecision) -> None:
    action = "RUN" if decision.run_calendar else "SKIP"
    lines = [
        "### Home calendar browser scope",
        "",
        f"- **Decision**: `{action}` (`run_calendar={'true' if decision.run_calendar else 'false'}`)",
        f"- **Reason**: `{_sanitize_output_value(decision.reason)}`",
        f"- **Changed files inspected**: `{len(decision.changed_files)}`",
        "",
    ]
    with path.open("a", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))


def _write_verify_summary(path: Path, result: VerificationResult) -> None:
    status = "PASS" if result.ok else "FAIL"
    lines = [
        "### Home calendar browser single-compile test verification",
        "",
        f"- **Status**: `{status}` (`{len(result.passed_expected)}/{len(EXPECTED_BROWSER_TEST_NAMES)}` expected tests passed)",
        "",
        "| Expected Test Case | Status |",
        "| --- | --- |",
    ]
    for name in EXPECTED_BROWSER_TEST_NAMES:
        if name in result.passed_expected:
            mark = "PASS"
        elif name in result.skipped_expected:
            mark = "SKIPPED (FAIL)"
        elif name in result.failed_tests:
            mark = "FAILED"
        else:
            mark = "MISSING (FAIL)"
        lines.append(f"| `{name}` | `{mark}` |")
    lines.append("")
    with path.open("a", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Scope classifier and result verifier for home-calendar-browser.yml"
    )
    parser.add_argument("--repo-root", default=".", help="Git repository root")
    parser.add_argument(
        "--event-name",
        default=os.environ.get("GITHUB_EVENT_NAME", ""),
        help="GitHub Actions event name",
    )
    parser.add_argument("--github-output", default="", help="GITHUB_OUTPUT path")
    parser.add_argument("--summary-file", default="", help="GITHUB_STEP_SUMMARY path")
    parser.add_argument(
        "--verify-results",
        default="",
        help="Path to Flutter JSONL test results to verify",
    )
    args = parser.parse_args(argv)

    if args.verify_results:
        res = verify_flutter_json_results(Path(args.verify_results))
        if args.summary_file:
            _write_verify_summary(Path(args.summary_file), res)
        print(
            f"home_calendar_browser_verify ok={res.ok} "
            f"passed={len(res.passed_expected)}/{len(EXPECTED_BROWSER_TEST_NAMES)} "
            f"missing={len(res.missing_expected)} skipped={len(res.skipped_expected)} "
            f"failed={len(res.failed_tests)}"
        )
        if res.error_message:
            print(f"ERROR: {res.error_message}", file=sys.stderr)
        if res.missing_expected:
            print(f"MISSING: {list(res.missing_expected)}", file=sys.stderr)
        if res.skipped_expected:
            print(f"SKIPPED: {list(res.skipped_expected)}", file=sys.stderr)
        if res.failed_tests:
            print(f"FAILED: {list(res.failed_tests)}", file=sys.stderr)
        return 0 if res.ok else 1

    decision = classify_changes(Path(args.repo_root), args.event_name)
    if args.github_output:
        _write_github_output(Path(args.github_output), decision)
    if args.summary_file:
        _write_scope_summary(Path(args.summary_file), decision)
    print(
        f"run_calendar={'true' if decision.run_calendar else 'false'} "
        f"reason={_sanitize_output_value(decision.reason)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
