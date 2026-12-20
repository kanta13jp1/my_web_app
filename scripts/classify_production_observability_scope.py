#!/usr/bin/env python3
"""Fail-Closed scope classifier for production-observability-monitor.yml."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

WORKFLOW_PATH = ".github/workflows/production-observability-monitor.yml"
CLASSIFIER_PATH = "scripts/classify_production_observability_scope.py"
CLASSIFIER_TEST_PATH = (
    "test/scripts/test_classify_production_observability_scope.py"
)
MONITOR_SCRIPT_PATH = "scripts/production_observability_monitor.py"
MONITOR_TEST_PATH = "test/scripts/test_production_observability_monitor.py"
SHARED_MAIN_PATH = "lib/main.dart"
EDGE_TS_GLOB = "supabase/functions/**/*.ts"

SELF_AND_WORKFLOW_PATHS = (
    WORKFLOW_PATH,
    CLASSIFIER_PATH,
    CLASSIFIER_TEST_PATH,
)

FLUTTER_DIRECT_PATHS = (
    "lib/services/supabase_trace_context.dart",
    "test/services/supabase_trace_context_test.dart",
    "pubspec.yaml",
    "pubspec.lock",
)

PYTHON_DIRECT_PATHS = (
    MONITOR_SCRIPT_PATH,
    MONITOR_TEST_PATH,
)

EXPECTED_PULL_REQUEST_PATHS = (
    WORKFLOW_PATH,
    SHARED_MAIN_PATH,
    "lib/services/supabase_trace_context.dart",
    "pubspec.yaml",
    "pubspec.lock",
    CLASSIFIER_PATH,
    MONITOR_SCRIPT_PATH,
    EDGE_TS_GLOB,
    CLASSIFIER_TEST_PATH,
    MONITOR_TEST_PATH,
    "test/services/supabase_trace_context_test.dart",
)

SHARED_MAIN_PATTERNS = (
    re.compile(r"supabase_trace_context", re.IGNORECASE),
    re.compile(r"SupabaseTracingHttpClient", re.IGNORECASE),
    re.compile(r"SupabaseSentryTraceContextProvider", re.IGNORECASE),
    re.compile(r"Supabase\.initialize", re.IGNORECASE),
    re.compile(r"\bhttpClient\s*:", re.IGNORECASE),
    re.compile(r"sentry_flutter", re.IGNORECASE),
    re.compile(r"SentryFlutter", re.IGNORECASE),
    re.compile(r"SentryNavigatorObserver", re.IGNORECASE),
    re.compile(r"sentryEnabled", re.IGNORECASE),
    re.compile(r"ErrorReporter", re.IGNORECASE),
    re.compile(r"traceparent", re.IGNORECASE),
    re.compile(r"tracestate", re.IGNORECASE),
    re.compile(r"sentry-trace", re.IGNORECASE),
    re.compile(r"ai_observability", re.IGNORECASE),
    re.compile(r"AiObservabilityPage", re.IGNORECASE),
    re.compile(r"observability", re.IGNORECASE),
)


@dataclass(frozen=True)
class ScopeDecision:
    run_flutter: bool
    run_deno: bool
    run_python: bool
    reason: str


def _sanitize_output_value(value: str) -> str:
    return value.replace("\r", " ").replace("\n", " ").strip()


def _normalize_path(path: str) -> str:
    normalized = path.replace("\\", "/").strip()
    while normalized.startswith("./"):
        normalized = normalized[2:]
    return normalized


def is_edge_ts_path(path: str) -> bool:
    normalized = _normalize_path(path)
    return normalized.startswith("supabase/functions/") and normalized.endswith(
        ".ts"
    )


def diff_lines_match_observability(diff_text: str) -> bool:
    """Return True if changed lines touch trace/Sentry/observability wiring."""
    if not diff_text:
        return True
    changed_lines: list[str] = []
    for line in diff_text.splitlines():
        if line.startswith("Binary files ") or line.startswith("GIT binary patch"):
            return True
        if line.startswith("+++ ") or line.startswith("--- "):
            continue
        if line.startswith("+") or line.startswith("-"):
            changed_lines.append(line[1:])
    if not changed_lines:
        return True
    for body in changed_lines:
        if any(pattern.search(body) for pattern in SHARED_MAIN_PATTERNS):
            return True
    return False


def _git_changed_files(repo_root: Path, base_ref: str, head_ref: str) -> list[str] | None:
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
                "-U0",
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
    main_dart_diff: str | None = None,
) -> ScopeDecision:
    if event_name != "pull_request":
        return ScopeDecision(
            run_flutter=True,
            run_deno=True,
            run_python=True,
            reason=f"non_pr_fail_closed:{_sanitize_output_value(event_name or 'unknown')}",
        )

    if changed_files is None:
        return ScopeDecision(
            run_flutter=True,
            run_deno=True,
            run_python=True,
            reason="diff_unavailable_fail_closed",
        )

    normalized = [_normalize_path(p) for p in changed_files if p.strip()]
    if not normalized:
        return ScopeDecision(
            run_flutter=True,
            run_deno=True,
            run_python=True,
            reason="empty_diff_fail_closed",
        )

    self_set = set(SELF_AND_WORKFLOW_PATHS)
    if any(path in self_set for path in normalized):
        return ScopeDecision(
            run_flutter=True,
            run_deno=True,
            run_python=True,
            reason="self_or_workflow_changed",
        )

    flutter_direct_set = set(FLUTTER_DIRECT_PATHS)
    python_direct_set = set(PYTHON_DIRECT_PATHS)

    run_flutter = False
    run_deno = False
    run_python = False
    touched_shared_main = False

    for path in normalized:
        if path in flutter_direct_set:
            run_flutter = True
        elif path == SHARED_MAIN_PATH:
            touched_shared_main = True
        elif is_edge_ts_path(path):
            run_deno = True
        elif path in python_direct_set:
            run_python = True

    if touched_shared_main and not run_flutter:
        if main_dart_diff is None:
            return ScopeDecision(
                run_flutter=True,
                run_deno=True,
                run_python=True,
                reason="main_dart_diff_unavailable_fail_closed",
            )
        if diff_lines_match_observability(main_dart_diff):
            run_flutter = True

    active = [
        name
        for name, enabled in (
            ("flutter", run_flutter),
            ("deno", run_deno),
            ("python", run_python),
        )
        if enabled
    ]
    if not active:
        reason = (
            "unrelated_main_dart_only"
            if touched_shared_main
            else "no_observability_paths_matched"
        )
    else:
        reason = "matched_" + "_".join(active)

    return ScopeDecision(
        run_flutter=run_flutter,
        run_deno=run_deno,
        run_python=run_python,
        reason=reason,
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

    main_dart_diff: str | None = None
    if SHARED_MAIN_PATH in changed_files:
        main_dart_diff = _git_file_diff(
            repo_root, base_ref, head_ref, SHARED_MAIN_PATH
        )

    return classify_paths(
        event_name=event_name,
        changed_files=changed_files,
        main_dart_diff=main_dart_diff,
    )


def write_github_output(output_path: Path, decision: ScopeDecision) -> None:
    lines = [
        f"run_flutter={'true' if decision.run_flutter else 'false'}",
        f"run_deno={'true' if decision.run_deno else 'false'}",
        f"run_python={'true' if decision.run_python else 'false'}",
        f"reason={_sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Classify pull_request scope for production-observability-monitor.yml."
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
        f"run_flutter={'true' if decision.run_flutter else 'false'} "
        f"run_deno={'true' if decision.run_deno else 'false'} "
        f"run_python={'true' if decision.run_python else 'false'} "
        f"reason={decision.reason}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
