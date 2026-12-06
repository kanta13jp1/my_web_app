#!/usr/bin/env python3
"""Classify isolated sub-suites inside visual-regression.yml (Fail-Closed).

Keeps the core Flutter Web visual baseline, budget balance, and Lumen Path
checks running whenever visual-regression.yml triggers, while scoping
completely isolated fixture builds (chat_replay, inbox_adaptive) and static
web/labs/** suites to PRs that touch their transitive dependencies or shared
build/harness infrastructure.
"""

from __future__ import annotations

import argparse
from collections import deque
from pathlib import Path
import re
import subprocess
import sys

SUITE_NAMES: tuple[str, ...] = (
    "chat_replay",
    "inbox_adaptive",
    "jwenv",
    "hiragana",
    "blur_studio",
    "lab_json_download",
    "lab_api_reference",
)

DART_DIRECTIVE_RE = re.compile(
    r"""^\s*(?:import|export|part)\s+['"]([^'"]+)['"]""",
    re.MULTILINE,
)

PACKAGE_PREFIX = "package:my_web_app/"

DART_FIXTURE_ENTRIES: dict[str, tuple[str, ...]] = {
    "chat_replay": (
        "test/fixtures/chat_replay_app.dart",
        "test/pages/chat_replay_page_test.dart",
        "test/pages/asset_chat_history_page_test.dart",
    ),
    "inbox_adaptive": (
        "test/fixtures/inbox_adaptive_app.dart",
    ),
}

SUITE_EXACT_WATCH_PATHS: dict[str, frozenset[str]] = {
    "chat_replay": frozenset(
        {
            "test/fixtures/chat_replay_app.dart",
            "test/pages/chat_replay_page_test.dart",
            "test/pages/asset_chat_history_page_test.dart",
            "test/e2e/chat_replay.spec.ts",
        }
    ),
    "inbox_adaptive": frozenset(
        {
            "test/fixtures/inbox_adaptive_app.dart",
            "test/e2e/inbox_adaptive.spec.ts",
        }
    ),
    "jwenv": frozenset(
        {
            "firebase.json",
            "web/jwenv-lab",
            "web/jwenv-lab.html",
            "test/web/jwenv_hosting.test.mjs",
            "test/web/jwenv_validation.test.mjs",
            "test/e2e/jwenv_lab.spec.ts",
        }
    ),
    "hiragana": frozenset(
        {
            "test/e2e/hiragana_garden.spec.ts",
        }
    ),
    "blur_studio": frozenset(
        {
            "test/e2e/blur_studio.spec.ts",
        }
    ),
    "lab_json_download": frozenset(
        {
            "test/e2e/lab_json_download.spec.ts",
        }
    ),
    "lab_api_reference": frozenset(
        {
            "test/e2e/lab_api_reference.spec.ts",
        }
    ),
}

SUITE_PREFIX_WATCH_PATHS: dict[str, tuple[str, ...]] = {
    "chat_replay": (),
    "inbox_adaptive": (),
    "jwenv": (
        "web/labs/jwenv/",
        "web/labs/shared/",
    ),
    "hiragana": (
        "web/labs/hiragana-garden/",
        "web/labs/shared/",
        "test/hiragana/",
    ),
    "blur_studio": (
        "web/labs/blur-studio/",
        "web/labs/shared/",
    ),
    "lab_json_download": (
        "web/labs/shared/",
        "web/labs/sound-bloom/",
        "web/labs/jev-mario/",
    ),
    "lab_api_reference": (
        "web/labs/shared/",
    ),
}

ALL_SUITES_EXACT_WATCH_PATHS: frozenset[str] = frozenset(
    {
        ".github/workflows/visual-regression.yml",
        "pubspec.yaml",
        "pubspec.lock",
        "package.json",
        "package-lock.json",
        "playwright.config.ts",
        "scripts/flutter_spa_server.py",
        "scripts/classify_visual_regression_scope.py",
        "scripts/classify_visual_regression_scope_test.py",
    }
)

ALL_SUITES_PREFIX_WATCH_PATHS: tuple[str, ...] = (
    ".github/actions/setup-flutter-sdk/",
)


def normalize_repo_path(path: str) -> str:
    cleaned = path.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned


def _resolve_relative_path(base_file: str, target: str) -> str | None:
    base_dir = base_file.rsplit("/", 1)[0] if "/" in base_file else ""
    parts = f"{base_dir}/{target}".split("/") if base_dir else target.split("/")
    normalized: list[str] = []
    for part in parts:
        if part in ("", "."):
            continue
        if part == "..":
            if not normalized:
                return None
            normalized.pop()
        else:
            normalized.append(part)
    return "/".join(normalized) if normalized else None


def trace_dart_transitive_deps(
    repo_root: Path,
    entry_paths: tuple[str, ...],
) -> tuple[frozenset[str], bool]:
    """Trace local Dart imports/exports/parts starting from entry_paths.

    Returns (resolved_repo_paths, complete). When complete is False (e.g.,
    missing or unreadable local file), callers MUST fail closed and run the
    suite.
    """
    seen: set[str] = set()
    queue: deque[str] = deque(normalize_repo_path(p) for p in entry_paths)
    complete = True

    while queue:
        rel_path = queue.popleft()
        if not rel_path or rel_path in seen:
            continue
        seen.add(rel_path)

        disk_path = repo_root / rel_path
        if not disk_path.is_file():
            complete = False
            continue
        try:
            content = disk_path.read_text(encoding="utf-8")
        except OSError:
            complete = False
            continue

        for directive in DART_DIRECTIVE_RE.findall(content):
            if directive.startswith("dart:"):
                continue
            if directive.startswith("package:"):
                if not directive.startswith(PACKAGE_PREFIX):
                    continue
                nxt = normalize_repo_path("lib/" + directive[len(PACKAGE_PREFIX) :])
            else:
                resolved = _resolve_relative_path(rel_path, directive)
                if resolved is None:
                    complete = False
                    continue
                nxt = resolved
            if nxt not in seen:
                queue.append(nxt)

    return frozenset(seen), complete


def _is_non_lab_web_shell(path: str) -> bool:
    return path.startswith("web/") and not path.startswith("web/labs/")


def _all_true() -> dict[str, bool]:
    return {suite: True for suite in SUITE_NAMES}


def classify_suites(
    changed_files: list[str] | None,
    *,
    repo_root: Path,
    event_name: str = "pull_request",
    force_all: bool = False,
) -> dict[str, bool]:
    """Return {suite_name: should_run} using strict Fail-Closed semantics."""
    if force_all or event_name != "pull_request" or changed_files is None:
        return _all_true()

    normalized = [normalize_repo_path(p) for p in changed_files if p and p.strip()]
    if not normalized:
        return _all_true()

    for path in normalized:
        if (
            path in ALL_SUITES_EXACT_WATCH_PATHS
            or path.startswith(ALL_SUITES_PREFIX_WATCH_PATHS)
            or _is_non_lab_web_shell(path)
        ):
            return _all_true()

    changed_set = set(normalized)
    result: dict[str, bool] = {}

    for suite in SUITE_NAMES:
        exact_watch = SUITE_EXACT_WATCH_PATHS[suite]
        prefix_watch = SUITE_PREFIX_WATCH_PATHS[suite]

        matched = bool(changed_set & exact_watch) or any(
            path.startswith(prefix_watch) for path in normalized
        )

        if not matched and suite in DART_FIXTURE_ENTRIES:
            dart_deps, complete = trace_dart_transitive_deps(
                repo_root, DART_FIXTURE_ENTRIES[suite]
            )
            if not complete or bool(changed_set & dart_deps):
                matched = True

        result[suite] = matched

    return result


def collect_pr_changed_files(repo_root: Path) -> list[str] | None:
    """Collect changed files from a pull_request merge commit via HEAD^1..HEAD.

    Returns None on any git error or missing parent so callers fail closed.
    """
    try:
        verify = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", "HEAD^1"],
            cwd=repo_root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )
        if verify.returncode != 0 or not verify.stdout.strip():
            return None

        diff = subprocess.run(
            [
                "git",
                "-c",
                "core.quotepath=false",
                "diff",
                "--name-only",
                "--no-renames",
                "HEAD^1",
                "HEAD",
            ],
            cwd=repo_root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )
        if diff.returncode != 0:
            return None
    except OSError:
        return None

    files = [line.strip() for line in diff.stdout.splitlines() if line.strip()]
    return files if files else None


def _sanitize_output_value(value: str) -> str:
    return value.replace("\r", "").replace("\n", "")


def write_github_outputs(output_path: Path, decisions: dict[str, bool]) -> None:
    lines = []
    for suite in SUITE_NAMES:
        val = _sanitize_output_value("true" if decisions.get(suite, True) else "false")
        lines.append(f"{suite}={val}\n")
    with output_path.open("a", encoding="utf-8", newline="\n") as fh:
        fh.writelines(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Classify isolated visual-regression.yml suites (Fail-Closed)."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path("."),
        help="Repository root directory for dynamic Dart dependency tracing.",
    )
    parser.add_argument(
        "--event-name",
        default="pull_request",
        help="GitHub Actions event name.",
    )
    parser.add_argument(
        "--changed-files",
        type=Path,
        default=None,
        help="Optional newline-delimited changed files list (defaults to git diff HEAD^1..HEAD).",
    )
    parser.add_argument(
        "--all",
        action="store_true",
        dest="force_all",
        help="Force all isolated suites to run.",
    )
    parser.add_argument(
        "--github-output",
        type=Path,
        default=None,
        help="Path to GITHUB_OUTPUT file.",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    changed_files: list[str] | None
    if args.force_all or args.event_name != "pull_request":
        changed_files = None
    elif args.changed_files is not None:
        if args.changed_files.is_file():
            try:
                raw = args.changed_files.read_text(encoding="utf-8")
                changed_files = [l.strip() for l in raw.splitlines() if l.strip()]
            except OSError:
                changed_files = None
        else:
            changed_files = None
    else:
        changed_files = collect_pr_changed_files(repo_root)

    decisions = classify_suites(
        changed_files,
        repo_root=repo_root,
        event_name=args.event_name,
        force_all=args.force_all,
    )

    if args.github_output is not None:
        write_github_outputs(args.github_output, decisions)

    for suite in SUITE_NAMES:
        print(f"{suite}={'true' if decisions[suite] else 'false'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
