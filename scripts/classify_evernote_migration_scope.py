#!/usr/bin/env python3
"""Fail-closed PR change classifier for `.github/workflows/evernote-migration-cloud-check.yml`.

Separates the Flutter `validate` job from the PostgreSQL `hierarchy-db-contract`
job and skips both when a PR only edits shared router files (`lib/main.dart`,
`test/routes/app_route_names.dart`) for unrelated features.

Non-PR events (such as `workflow_dispatch` and `push`), missing parent commits,
git diff errors, binary diffs, or empty changed-file lists always fail closed
(`run_validate=true`, `run_db_contract=true`).
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import subprocess
from typing import Iterable, Mapping


BOTH_EXACT_PATHS: tuple[str, ...] = (
    ".github/workflows/evernote-migration-cloud-check.yml",
    "scripts/classify_evernote_migration_scope.py",
    "scripts/classify_evernote_migration_scope_test.py",
)

VALIDATE_GLOB_PATHS: tuple[str, ...] = (
    "lib/**/*evernote*.dart",
    "lib/**/*enex*.dart",
    "test/**/*evernote*.dart",
    "test/**/*enex*.dart",
)

VALIDATE_DIRECT_EXACT_PATHS: tuple[str, ...] = (
    "lib/pages/import_page.dart",
    "lib/pages/note_editor_page.dart",
    "lib/services/auto_save_service.dart",
    "test/services/auto_save_service_test.dart",
    "lib/ui/features/spreadsheet/view_models/spreadsheet_view_model.dart",
    "test/ui/features/spreadsheet/spreadsheet_view_model_test.dart",
    "lib/services/note_version_history_service.dart",
    "lib/controllers/note_version_history_controller.dart",
    "lib/widgets/note_version_history_sheet.dart",
    "test/services/note_version_history_service_test.dart",
    "test/controllers/note_version_history_controller_test.dart",
    "test/widgets/note_version_history_sheet_test.dart",
    "lib/pages/note_tasks_page.dart",
    "lib/pages/note_navigation_page.dart",
    "lib/pages/note_collections_page.dart",
    "lib/pages/space_sharing_page.dart",
    "lib/pages/note_tags_page.dart",
    "lib/services/space_sharing_service.dart",
    "lib/services/note_task_service.dart",
    "lib/services/note_tag_hierarchy_service.dart",
    "lib/services/note_navigation_service.dart",
    "lib/services/note_collection_service.dart",
    "lib/widgets/note_tasks_panel.dart",
    "lib/pages/note_list_page.dart",
    "lib/utils/note_route_parameters.dart",
    "test/utils/note_route_parameters_test.dart",
    "test/routes/route_url_sync_test.dart",
    "test/routes/direct_path_routes_test.dart",
    "lib/services/import_service.dart",
    "test/services/import_service_test.dart",
    "test/services/notification_service_web_guard_test.dart",
    "lib/widgets/markdown_preview.dart",
    "test/pages/import_page_test.dart",
    "test/pages/note_editor_page_test.dart",
    "test/pages/note_tasks_page_test.dart",
    "test/pages/note_navigation_page_test.dart",
    "test/pages/note_collections_page_test.dart",
    "test/pages/space_sharing_page_test.dart",
    "test/pages/note_tags_page_test.dart",
    "test/services/note_collection_service_test.dart",
    "test/services/business_csv_import_service_test.dart",
    "test/services/business_csv_import_schema_test.dart",
    "test/services/note_tag_hierarchy_service_test.dart",
    "test/widgets/note_tasks_panel_test.dart",
    "test/pages/note_list_page_test.dart",
    "test/widgets/markdown_preview_test.dart",
    "pubspec.yaml",
    "pubspec.lock",
)

ARCHIVE_GLOB_PATHS: tuple[str, ...] = (
    "**/*.enex",
    "**/*.enex.gz",
    "**/*.enex.zip",
)

DB_CONTRACT_GLOB_PATHS: tuple[str, ...] = (
    "supabase/migrations/*evernote*.sql",
    "supabase/tests/evernote_*.sql",
)

DB_CONTRACT_EXACT_PATHS: tuple[str, ...] = (
    "supabase/migrations/20260831023000_add_note_task_assignees.sql",
    "supabase/migrations/20260831031500_add_note_feature_notifications.sql",
)

SHARED_ROUTER_FILES: tuple[str, ...] = (
    "lib/main.dart",
    "test/routes/app_route_names.dart",
)

WORKFLOW_TRIGGER_PATHS: tuple[str, ...] = (
    *BOTH_EXACT_PATHS,
    *VALIDATE_GLOB_PATHS,
    *VALIDATE_DIRECT_EXACT_PATHS,
    *ARCHIVE_GLOB_PATHS,
    *DB_CONTRACT_GLOB_PATHS,
    *DB_CONTRACT_EXACT_PATHS,
    *SHARED_ROUTER_FILES,
)

_EVERNOTE_DART_RE = re.compile(
    r"^(?:lib|test)/(?:.+/)?[^/]*(?:evernote|enex)[^/]*\.dart$",
    re.IGNORECASE,
)
_DB_MIGRATION_GLOB_RE = re.compile(
    r"^supabase/migrations/[^/]*evernote[^/]*\.sql$",
    re.IGNORECASE,
)
_DB_TEST_GLOB_RE = re.compile(
    r"^supabase/tests/evernote_[^/]*\.sql$",
    re.IGNORECASE,
)
_ARCHIVE_SUFFIXES: tuple[str, ...] = (".enex", ".enex.gz", ".enex.zip")

SHARED_DIFF_RELEVANCE_PATTERN = re.compile(
    r"(?:"
    r"evernote|enex|"
    r"notes?[\s_-]?(?:editor|list|tasks?|navigation|collections?|tags?|comments|library|route|version)|"
    r"['\"]/notes(?:['\"/?#])|"
    r"['\"]/import(?:['\"/?#])|"
    r"import[\s_-]?(?:page|service)|importer_page|claude[-_]design[-_]importer|"
    r"space[\s_-]?sharing|"
    r"spreadsheet|"
    r"markdown_preview|auto_save"
    r")",
    re.IGNORECASE,
)

_BOTH_EXACT_SET = frozenset(BOTH_EXACT_PATHS)
_VALIDATE_EXACT_SET = frozenset(VALIDATE_DIRECT_EXACT_PATHS)
_DB_EXACT_SET = frozenset(DB_CONTRACT_EXACT_PATHS)
_SHARED_ROUTER_SET = frozenset(SHARED_ROUTER_FILES)


@dataclass(frozen=True)
class ScopeDecision:
    run_validate: bool
    run_db_contract: bool
    reason: str
    matched_validate: tuple[str, ...] = ()
    matched_db_contract: tuple[str, ...] = ()


def normalize_path(raw: str) -> str:
    cleaned = raw.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned


def sanitize_output_value(raw: str) -> str:
    return raw.replace("\r", " ").replace("\n", " ").strip()


def diff_touches_evernote_scope(diff_text: str | None) -> bool:
    """Return True if unified diff touches Evernote/notes routes or is unavailable."""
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


def is_validate_direct_path(path: str) -> bool:
    return (
        path in _VALIDATE_EXACT_SET
        or bool(_EVERNOTE_DART_RE.match(path))
        or path.lower().endswith(_ARCHIVE_SUFFIXES)
    )


def is_db_contract_path(path: str) -> bool:
    return (
        path in _DB_EXACT_SET
        or bool(_DB_MIGRATION_GLOB_RE.match(path))
        or bool(_DB_TEST_GLOB_RE.match(path))
    )


def classify_scope(
    event_name: str,
    changed_files: Iterable[str] | None,
    shared_file_diffs: Mapping[str, str | None] | None = None,
) -> ScopeDecision:
    """Classify which Evernote check jobs must run (fail-closed on uncertainty)."""
    normalized_event = event_name.strip().lower()
    if normalized_event != "pull_request":
        return ScopeDecision(
            run_validate=True,
            run_db_contract=True,
            reason=f"fail_closed_event:{normalized_event or 'unknown'}",
        )

    if changed_files is None:
        return ScopeDecision(
            run_validate=True,
            run_db_contract=True,
            reason="fail_closed_diff_unavailable",
        )

    normalized = [
        path for raw in changed_files if (path := normalize_path(raw))
    ]
    if not normalized:
        return ScopeDecision(
            run_validate=True,
            run_db_contract=True,
            reason="fail_closed_empty_changed_files",
        )

    diffs_by_path: dict[str, str | None] = {}
    if shared_file_diffs is not None:
        for raw_path, diff_text in shared_file_diffs.items():
            diffs_by_path[normalize_path(raw_path)] = diff_text

    matched_validate: list[str] = []
    matched_db_contract: list[str] = []

    for path in sorted(set(normalized)):
        if path in _BOTH_EXACT_SET:
            matched_validate.append(path)
            matched_db_contract.append(path)
            continue

        if is_db_contract_path(path):
            matched_db_contract.append(path)
            continue

        if is_validate_direct_path(path):
            matched_validate.append(path)
            continue

        if path in _SHARED_ROUTER_SET:
            diff_text = diffs_by_path.get(path)
            if diff_touches_evernote_scope(diff_text):
                matched_validate.append(f"{path}#evernote-diff")

    run_validate = bool(matched_validate)
    run_db_contract = bool(matched_db_contract)

    if run_validate and run_db_contract:
        reason = "matched_validate_and_db_contract"
    elif run_validate:
        reason = "matched_validate_only"
    elif run_db_contract:
        reason = "matched_db_contract_only"
    else:
        reason = "skipped_unrelated_shared_files"

    return ScopeDecision(
        run_validate=run_validate,
        run_db_contract=run_db_contract,
        reason=reason,
        matched_validate=tuple(matched_validate),
        matched_db_contract=tuple(matched_db_contract),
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
        f"run_validate={'true' if decision.run_validate else 'false'}",
        f"run_db_contract={'true' if decision.run_db_contract else 'false'}",
        f"reason={sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Classify whether Evernote validate and/or hierarchy-db-contract "
            "jobs must run (fail-closed)."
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

    print(f"run_validate={'true' if decision.run_validate else 'false'}")
    print(f"run_db_contract={'true' if decision.run_db_contract else 'false'}")
    print(f"reason={sanitize_output_value(decision.reason)}")
    if decision.matched_validate:
        print(f"matched_validate={','.join(decision.matched_validate)}")
    if decision.matched_db_contract:
        print(f"matched_db_contract={','.join(decision.matched_db_contract)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
