#!/usr/bin/env python3
"""Fail-closed PR change classifier for `.github/workflows/sea-shelter-checks.yml`.

Separates the standalone JS/arena `model` job from the Flutter Web `integrated`
job and avoids running either suite when a PR edits shared router/catalog files
(`lib/main.dart`, `lib/data/home_tool_catalog.dart`) without touching Sea
Shelter or its navigation test target (`/focus-capture`).

Non-PR events (such as `workflow_dispatch`), missing parent commits, git diff
errors, or empty changed-file lists always fail closed (`true`, `true`).
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import subprocess
from typing import Iterable, Mapping


BOTH_EXACT_PATHS: tuple[str, ...] = (
    ".github/workflows/sea-shelter-checks.yml",
    "scripts/classify_sea_shelter_scope.py",
    "scripts/classify_sea_shelter_scope_test.py",
    "scripts/build_sea_shelter_arena.mjs",
    "scripts/verify_sea_shelter_arena.mjs",
    "package.json",
    "package-lock.json",
)

BOTH_PREFIX_PATHS: tuple[str, ...] = (
    ".github/actions/prepare-sea-shelter-arena/",
    "web/labs/sea-shelter/",
)

MODEL_ONLY_EXACT_PATHS: tuple[str, ...] = (
    "scripts/sea_shelter_arena_build.test.mjs",
    "test/e2e/sea_shelter.spec.ts",
    "test/e2e/sea_shelter_farm.spec.ts",
    "test/e2e/sea_shelter_viewport.spec.ts",
    "test/e2e/sea_shelter_storage.spec.ts",
    "test/e2e/sea_shelter_residents.spec.ts",
    "test/e2e/sea_shelter_residents_component.spec.ts",
    "test/e2e/sea_shelter_arena.spec.ts",
    "test/e2e/sea_shelter_arena_component.spec.ts",
)

MODEL_ONLY_PREFIX_PATHS: tuple[str, ...] = (
    "test/fixtures/sea_shelter_v2269/",
)

INTEGRATED_DIRECT_EXACT_PATHS: tuple[str, ...] = (
    "lib/pages/sea_shelter_page.dart",
    "test/widgets/sea_shelter_page_test.dart",
    "test/fixtures/sea_shelter_lifecycle_app.dart",
    "test/e2e/sea_shelter_route.spec.ts",
    "test/e2e/sea_shelter_lifecycle.spec.ts",
    "test/e2e/sea_shelter_arena_host.spec.ts",
)

INTEGRATED_DIRECT_PREFIX_PATHS: tuple[str, ...] = (
    "lib/ui/features/sea_shelter/",
)

SHARED_ROUTER_FILES: tuple[str, ...] = (
    "lib/main.dart",
    "lib/data/home_tool_catalog.dart",
)

WORKFLOW_TRIGGER_PATHS: tuple[str, ...] = (
    *BOTH_EXACT_PATHS,
    *(f"{prefix}**" for prefix in BOTH_PREFIX_PATHS),
    *MODEL_ONLY_EXACT_PATHS,
    *(f"{prefix}**" for prefix in MODEL_ONLY_PREFIX_PATHS),
    *INTEGRATED_DIRECT_EXACT_PATHS,
    *(f"{prefix}**" for prefix in INTEGRATED_DIRECT_PREFIX_PATHS),
    *SHARED_ROUTER_FILES,
)

SHARED_DIFF_RELEVANCE_PATTERN = re.compile(
    r"(?:sea[\s_-]?shelter|focus[\s_-]?capture)",
    re.IGNORECASE,
)

_BOTH_EXACT_SET = frozenset(BOTH_EXACT_PATHS)
_MODEL_EXACT_SET = frozenset(MODEL_ONLY_EXACT_PATHS)
_INTEGRATED_EXACT_SET = frozenset(INTEGRATED_DIRECT_EXACT_PATHS)
_SHARED_ROUTER_SET = frozenset(SHARED_ROUTER_FILES)


@dataclass(frozen=True)
class ScopeDecision:
    run_model: bool
    run_integrated: bool
    reason: str
    matched_model: tuple[str, ...] = ()
    matched_integrated: tuple[str, ...] = ()


def normalize_path(raw: str) -> str:
    cleaned = raw.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned


def sanitize_output_value(raw: str) -> str:
    return raw.replace("\r", " ").replace("\n", " ").strip()


def diff_touches_sea_shelter(diff_text: str | None) -> bool:
    """Return True if unified diff adds/removes Sea Shelter or fail-closed input."""
    if diff_text is None:
        return True
    for line in diff_text.splitlines():
        if line.startswith("Binary files ") and line.endswith(" differ"):
            return True
        if line.startswith(("+++", "---")):
            continue
        if line.startswith(("+", "-")):
            if SHARED_DIFF_RELEVANCE_PATTERN.search(line[1:]):
                return True
    return False


def _matches_any_prefix(path: str, prefixes: tuple[str, ...]) -> bool:
    return any(path.startswith(prefix) for prefix in prefixes)


def classify_scope(
    event_name: str,
    changed_files: Iterable[str] | None,
    shared_file_diffs: Mapping[str, str | None] | None = None,
) -> ScopeDecision:
    """Classify which Sea Shelter jobs must run (fail-closed on uncertainty)."""
    normalized_event = event_name.strip().lower()
    if normalized_event != "pull_request":
        return ScopeDecision(
            run_model=True,
            run_integrated=True,
            reason=f"fail_closed_event:{normalized_event or 'unknown'}",
        )

    if changed_files is None:
        return ScopeDecision(
            run_model=True,
            run_integrated=True,
            reason="fail_closed_diff_unavailable",
        )

    normalized = [
        path for raw in changed_files if (path := normalize_path(raw))
    ]
    if not normalized:
        return ScopeDecision(
            run_model=True,
            run_integrated=True,
            reason="fail_closed_empty_changed_files",
        )

    diffs_by_path: dict[str, str | None] = {}
    if shared_file_diffs is not None:
        for raw_path, diff_text in shared_file_diffs.items():
            diffs_by_path[normalize_path(raw_path)] = diff_text

    matched_model: list[str] = []
    matched_integrated: list[str] = []

    for path in sorted(set(normalized)):
        if path in _BOTH_EXACT_SET or _matches_any_prefix(
            path, BOTH_PREFIX_PATHS
        ):
            matched_model.append(path)
            matched_integrated.append(path)
            continue

        if path in _MODEL_EXACT_SET or _matches_any_prefix(
            path, MODEL_ONLY_PREFIX_PATHS
        ):
            matched_model.append(path)
            continue

        if path in _INTEGRATED_EXACT_SET or _matches_any_prefix(
            path, INTEGRATED_DIRECT_PREFIX_PATHS
        ):
            matched_integrated.append(path)
            continue

        if path in _SHARED_ROUTER_SET:
            diff_text = diffs_by_path.get(path)
            if diff_touches_sea_shelter(diff_text):
                matched_integrated.append(f"{path}#sea-shelter-diff")

    run_model = bool(matched_model)
    run_integrated = bool(matched_integrated)

    if run_model and run_integrated:
        reason = "matched_model_and_integrated"
    elif run_model:
        reason = "matched_model_only"
    elif run_integrated:
        reason = "matched_integrated_only"
    else:
        reason = "skipped_unrelated_shared_files"

    return ScopeDecision(
        run_model=run_model,
        run_integrated=run_integrated,
        reason=reason,
        matched_model=tuple(matched_model),
        matched_integrated=tuple(matched_integrated),
    )


def _run_git(repo_root: Path, args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(repo_root), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )


def collect_git_changes(
    repo_root: Path,
    base_ref: str = "HEAD^1",
    head_ref: str = "HEAD",
) -> tuple[list[str] | None, dict[str, str | None]]:
    """Collect changed paths and unified-0 diffs for shared router files."""
    verify_base = _run_git(repo_root, ["rev-parse", "--verify", base_ref])
    if verify_base.returncode != 0:
        return None, {}

    names_proc = _run_git(
        repo_root,
        ["diff", "--no-renames", "--name-only", base_ref, head_ref],
    )
    if names_proc.returncode != 0:
        return None, {}

    changed = [
        path
        for line in names_proc.stdout.splitlines()
        if (path := normalize_path(line))
    ]

    shared_diffs: dict[str, str | None] = {}
    for shared_path in SHARED_ROUTER_FILES:
        if shared_path in changed:
            diff_proc = _run_git(
                repo_root,
                [
                    "diff",
                    "--no-renames",
                    "-U0",
                    base_ref,
                    head_ref,
                    "--",
                    shared_path,
                ],
            )
            shared_diffs[shared_path] = (
                diff_proc.stdout if diff_proc.returncode == 0 else None
            )

    return changed, shared_diffs


def write_github_output(output_path: Path, decision: ScopeDecision) -> None:
    lines = [
        f"run_model={'true' if decision.run_model else 'false'}",
        f"run_integrated={'true' if decision.run_integrated else 'false'}",
        f"reason={sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Classify whether Sea Shelter model and/or integrated jobs must "
            "run (fail-closed)."
        )
    )
    parser.add_argument(
        "--event-name",
        default="pull_request",
        help="GitHub Actions event name.",
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path("."),
        help="Repository root directory.",
    )
    parser.add_argument(
        "--base-ref",
        default="HEAD^1",
        help="Base git ref for PR merge commit diff.",
    )
    parser.add_argument(
        "--head-ref",
        default="HEAD",
        help="Head git ref for PR merge commit diff.",
    )
    parser.add_argument(
        "--github-output",
        type=Path,
        default=None,
        help="Optional GITHUB_OUTPUT path to append outputs.",
    )
    args = parser.parse_args(argv)

    if args.event_name.strip().lower() == "pull_request":
        changed, shared_diffs = collect_git_changes(
            repo_root=args.repo_root,
            base_ref=args.base_ref,
            head_ref=args.head_ref,
        )
    else:
        changed, shared_diffs = None, {}

    decision = classify_scope(
        event_name=args.event_name,
        changed_files=changed,
        shared_file_diffs=shared_diffs,
    )

    if args.github_output is not None:
        write_github_output(args.github_output, decision)

    print(f"run_model={'true' if decision.run_model else 'false'}")
    print(f"run_integrated={'true' if decision.run_integrated else 'false'}")
    print(f"reason={sanitize_output_value(decision.reason)}")
    if decision.matched_model:
        print(f"matched_model={','.join(decision.matched_model)}")
    if decision.matched_integrated:
        print(f"matched_integrated={','.join(decision.matched_integrated)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
