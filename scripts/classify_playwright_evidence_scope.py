#!/usr/bin/env python3
"""Fail-closed PR change classifier for the Playwright evidence contract job.

Determines whether a pull request modifies any file exercised by
`playwright-evidence-contract` in `.github/workflows/minimal-e2e-gate.yml`.
Empty, missing, or unreadable changed-file lists fail closed (`true`) so
evidence contract verification is never silently skipped.
"""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Iterable


PLAYWRIGHT_EVIDENCE_WATCH_PATHS: tuple[str, ...] = (
    ".github/workflows/minimal-e2e-gate.yml",
    ".github/workflows/e2e-smoke.yml",
    "package.json",
    "package-lock.json",
    "playwright.config.ts",
    "scripts/summarize_playwright_results.mjs",
    "scripts/summarize_playwright_results_test.mjs",
    "scripts/playwright_report_persistence_test.mjs",
    "scripts/classify_playwright_evidence_scope.py",
    "scripts/classify_playwright_evidence_scope_test.py",
)

_WATCH_SET = frozenset(PLAYWRIGHT_EVIDENCE_WATCH_PATHS)


def normalize_path(raw: str) -> str:
    cleaned = raw.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned


def should_run_playwright_evidence(
    changed_files: Iterable[str],
) -> tuple[bool, list[str]]:
    """Return (should_run, matched_paths). Empty input fails closed."""
    normalized = [
        path for raw in changed_files if (path := normalize_path(raw))
    ]
    if not normalized:
        return True, []
    matched = sorted({path for path in normalized if path in _WATCH_SET})
    return bool(matched), matched


def read_changed_files_fail_closed(path: Path | None) -> list[str]:
    if path is None or not path.is_file():
        return []
    try:
        return path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return []


def write_github_output(output_path: Path, should_run: bool) -> None:
    value = "true" if should_run else "false"
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write(f"playwright_evidence_changed={value}\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Classify whether PR changed files affect the Playwright evidence "
            "contract job (fail-closed)."
        )
    )
    parser.add_argument(
        "--changed-files",
        type=Path,
        required=True,
        help="Path to newline-delimited changed file list.",
    )
    parser.add_argument(
        "--github-output",
        type=Path,
        default=None,
        help="Optional GITHUB_OUTPUT file to append playwright_evidence_changed.",
    )
    args = parser.parse_args(argv)

    changed = read_changed_files_fail_closed(args.changed_files)
    should_run, matched = should_run_playwright_evidence(changed)
    value = "true" if should_run else "false"

    if args.github_output is not None:
        write_github_output(args.github_output, should_run)

    print(f"playwright_evidence_changed={value}")
    if matched:
        print(f"matched_paths={','.join(matched)}")
    elif not [p for p in changed if normalize_path(p)]:
        print("reason=fail_closed_empty_or_unreadable_changed_files")
    else:
        print("reason=no_playwright_evidence_files_changed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
