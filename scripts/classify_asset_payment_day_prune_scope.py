#!/usr/bin/env python3
"""Fail-Closed scope classifier for asset-payment-day-prune-browser.yml."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

WORKFLOW_PATH = ".github/workflows/asset-payment-day-prune-browser.yml"
CLASSIFIER_PATH = "scripts/classify_asset_payment_day_prune_scope.py"
CLASSIFIER_TEST_PATH = (
    "test/scripts/test_classify_asset_payment_day_prune_scope.py"
)
SHARED_ASSET_PAGE_PATH = "lib/pages/asset_management_page.dart"

SELF_AND_WORKFLOW_PATHS = (
    WORKFLOW_PATH,
    CLASSIFIER_PATH,
    CLASSIFIER_TEST_PATH,
)

DIRECT_PRUNE_PATHS = (
    "integration_test/asset_payment_day_prune_test.dart",
    "test_driver/asset_payment_day_prune.dart",
    "lib/services/mirror_tombstone_store.dart",
    "lib/services/asset_debt_payment_day_override.dart",
    "lib/services/asset_expected_inflow_store.dart",
    "lib/services/asset_recurring_tombstone_sync_service.dart",
    "lib/services/asset_sync_dirty_keys_store.dart",
    "lib/widgets/asset_debt_owner_warning.dart",
)

SHARED_INFRA_EXACT_PATHS = (
    "pubspec.yaml",
    "pubspec.lock",
)
SHARED_INFRA_PREFIXES = (".github/actions/setup-flutter-sdk/",)

EXPECTED_PULL_REQUEST_PATHS = (
    *DIRECT_PRUNE_PATHS,
    SHARED_ASSET_PAGE_PATH,
    ".github/actions/setup-flutter-sdk/**",
    *SHARED_INFRA_EXACT_PATHS,
    *SELF_AND_WORKFLOW_PATHS,
)

# Patterns matched against added/removed lines in lib/pages/asset_management_page.dart.
CHANGED_LINE_PATTERNS = (
    re.compile(r"tombstone", re.IGNORECASE),
    re.compile(r"pruneDeleted", re.IGNORECASE),
    re.compile(r"_pruneAllTombstones", re.IGNORECASE),
    re.compile(r"_pruneTombstones", re.IGNORECASE),
    re.compile(r"古い削除記録"),
    re.compile(r"今回の一括掃除"),
    re.compile(r"今すぐ古い記録を掃除"),
    re.compile(r"asset_inflow_rules_button"),
    re.compile(r"asset_expected_inflow_deleted"),
    re.compile(r"inflow_tombstone_gc"),
    re.compile(r"debt_payment_day_override", re.IGNORECASE),
    re.compile(r"DebtPaymentDayOverride", re.IGNORECASE),
    re.compile(r"_debtPaymentDayOverrides", re.IGNORECASE),
    re.compile(r"_buildDebtPaymentDayInput", re.IGNORECASE),
    re.compile(r"hasAssetDebtLegacyNameOverride", re.IGNORECASE),
    re.compile(r"resolveAssetDebtPaymentDayOverride", re.IGNORECASE),
    re.compile(r"AssetDebtOwnerWarning", re.IGNORECASE),
    re.compile(r"asset_debt_owner_warning", re.IGNORECASE),
    re.compile(r"legacyNameRetained", re.IGNORECASE),
    re.compile(r"debt_master_card_"),
    re.compile(r"この欄では解除できません"),
    re.compile(r"\binitState\s*\("),
    re.compile(r"\bsuper\.initState\s*\("),
    re.compile(r"_trackInitialLoad\b"),
    re.compile(r"AssetSyncDirtyKeysStore", re.IGNORECASE),
    re.compile(r"_syncDirtyKeysStore", re.IGNORECASE),
)

# Patterns matched against non-import unified-diff context lines (-U4) so edits
# to arguments, copy, or sizing inside payment-day / tombstone / initState blocks
# are still detected without false positives from unrelated adjacent imports.
CONTEXT_LINE_PATTERNS = (
    re.compile(r"_initTombstoneGcAndPull\b"),
    re.compile(r"_applyLocalTombstoneGcConfig\b"),
    re.compile(r"_loadTombstoneGcConfig\b"),
    re.compile(r"_pruneTombstonesNow\b"),
    re.compile(r"_pruneAllTombstones\b"),
    re.compile(r"_pruneTombstonesOnBoot\b"),
    re.compile(r"_showTombstoneGcSettings\b"),
    re.compile(r"asset_tombstone_gc_"),
    re.compile(r"asset_inflow_rules_button"),
    re.compile(r"_debtOverrideTombstones\b"),
    re.compile(r"_setDebtPaymentDayOverride\b"),
    re.compile(r"_recordDebtOverrideTombstone\b"),
    re.compile(r"_mirrorDebtOverrideDeleted\b"),
    re.compile(r"_pullDebtOverrideDeleted\b"),
    re.compile(r"_saveDebtPaymentDayOverrides\b"),
    re.compile(r"_buildDebtPaymentDayInput\b"),
    re.compile(r"AssetDebtOwnerWarning\b"),
    re.compile(r"debt_master_card_"),
    re.compile(r"legacyNameRetained\b"),
    re.compile(r"void\s+initState\s*\("),
    re.compile(r"super\.initState\s*\("),
)


@dataclass(frozen=True)
class ScopeDecision:
    run_browser: bool
    reason: str


def _normalize_path(raw_path: str) -> str:
    return raw_path.strip().replace("\\", "/")


def _sanitize_output_value(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9_.:/-]+", "_", value).strip("_") or "unknown"


def _is_shared_infra_path(path: str) -> bool:
    if path in SHARED_INFRA_EXACT_PATHS:
        return True
    return any(path.startswith(prefix) for prefix in SHARED_INFRA_PREFIXES)


def diff_matches_payment_day_prune(diff_text: str) -> bool:
    """Return True when an asset_management_page.dart diff touches prune/debt/boot wiring."""
    if not diff_text.strip():
        return True

    for raw_line in diff_text.splitlines():
        if raw_line.startswith("Binary files ") or raw_line.startswith("GIT binary patch"):
            return True
        if raw_line.startswith(("+++", "---", "diff --git ", "index ", "@@")):
            continue
        if raw_line.startswith(("+", "-")):
            body = raw_line[1:]
            if any(pattern.search(body) for pattern in CHANGED_LINE_PATTERNS):
                return True
            continue
        if raw_line.startswith(" "):
            context_body = raw_line[1:]
            stripped = context_body.lstrip()
            if stripped.startswith(("import ", "export ", "part ")):
                continue
            if any(pattern.search(context_body) for pattern in CONTEXT_LINE_PATTERNS):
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
    return [_normalize_path(line) for line in proc.stdout.splitlines() if line.strip()]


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
            run_browser=True,
            reason=f"non_pr_fail_closed:{_sanitize_output_value(event_name or 'unknown')}",
        )

    if changed_files is None:
        return ScopeDecision(
            run_browser=True,
            reason="diff_unavailable_fail_closed",
        )

    normalized = [_normalize_path(p) for p in changed_files if p.strip()]
    if not normalized:
        return ScopeDecision(
            run_browser=True,
            reason="empty_diff_fail_closed",
        )

    self_set = set(SELF_AND_WORKFLOW_PATHS)
    if any(path in self_set for path in normalized):
        return ScopeDecision(
            run_browser=True,
            reason="self_or_workflow_changed",
        )

    if any(_is_shared_infra_path(path) for path in normalized):
        return ScopeDecision(
            run_browser=True,
            reason="matched_shared_flutter_infra",
        )

    direct_set = set(DIRECT_PRUNE_PATHS)
    if any(path in direct_set for path in normalized):
        return ScopeDecision(
            run_browser=True,
            reason="matched_direct_prune_path",
        )

    if SHARED_ASSET_PAGE_PATH in normalized:
        if asset_page_diff is None:
            return ScopeDecision(
                run_browser=True,
                reason="asset_page_diff_unavailable_fail_closed",
            )
        if diff_matches_payment_day_prune(asset_page_diff):
            return ScopeDecision(
                run_browser=True,
                reason="matched_asset_page_prune_or_boot_wiring",
            )
        return ScopeDecision(
            run_browser=False,
            reason="unrelated_asset_management_page_only",
        )

    return ScopeDecision(
        run_browser=False,
        reason="no_payment_day_prune_paths_matched",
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
        f"run_browser={'true' if decision.run_browser else 'false'}",
        f"reason={_sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def write_step_summary(summary_path: Path, decision: ScopeDecision) -> None:
    status = "RUN" if decision.run_browser else "SKIP"
    body = (
        "### Payment-day prune browser scope\n\n"
        f"- Decision: `{status}` (`run_browser={'true' if decision.run_browser else 'false'}`)\n"
        f"- Reason: `{_sanitize_output_value(decision.reason)}`\n"
    )
    with summary_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write(body)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Classify pull_request scope for asset-payment-day-prune-browser.yml."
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
        f"run_browser={'true' if decision.run_browser else 'false'} "
        f"reason={decision.reason}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
