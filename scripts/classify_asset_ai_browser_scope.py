#!/usr/bin/env python3
"""Fail-Closed 4-suite scope classifier for asset-ai-browser-integration.yml."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

WORKFLOW_PATH = ".github/workflows/asset-ai-browser-integration.yml"
CLASSIFIER_PATH = "scripts/classify_asset_ai_browser_scope.py"
CLASSIFIER_TEST_PATH = "test/scripts/test_classify_asset_ai_browser_scope.py"
SHARED_ASSET_PAGE_PATH = "lib/pages/asset_management_page.dart"

SUITE_AI_CURRENT_INPUT = "ai_current_input"
SUITE_TRIAGE_WITHDRAWAL = "triage_withdrawal"
SUITE_BORROWING_UNSAVED = "borrowing_unsaved"
SUITE_DINING_SYNTHETIC = "dining_synthetic"

ALL_SUITES = (
    SUITE_AI_CURRENT_INPUT,
    SUITE_TRIAGE_WITHDRAWAL,
    SUITE_BORROWING_UNSAVED,
    SUITE_DINING_SYNTHETIC,
)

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

# Exact direct paths mapped to the suites they affect.
DIRECT_PATH_SUITES: dict[str, tuple[str, ...]] = {
    # AI current input & insight suite
    "lib/models/asset_liability_workbook.dart": (SUITE_AI_CURRENT_INPUT,),
    "lib/models/asset_management_ai_analysis_history.dart": (
        SUITE_AI_CURRENT_INPUT,
    ),
    "lib/services/ai_hub_chat_service.dart": (SUITE_AI_CURRENT_INPUT,),
    "lib/services/asset_management_insight_service.dart": (
        SUITE_AI_CURRENT_INPUT,
    ),
    "lib/services/asset_recurring_fixed_cost_store.dart": (
        SUITE_AI_CURRENT_INPUT,
    ),
    "test/widgets/asset_management_ai_current_input_test.dart": (
        SUITE_AI_CURRENT_INPUT,
    ),
    "integration_test/asset_management_ai_current_input_test.dart": (
        SUITE_AI_CURRENT_INPUT,
    ),
    "integration_test/asset_ai_current_input_scenarios.dart": (
        SUITE_AI_CURRENT_INPUT,
    ),
    # Shared AI summary / integration driver
    "test_driver/asset_ai_integration.dart": (
        SUITE_AI_CURRENT_INPUT,
        SUITE_DINING_SYNTHETIC,
    ),
    # Triage withdrawal suite
    "lib/services/asset_triage_guide_service.dart": (
        SUITE_TRIAGE_WITHDRAWAL,
    ),
    "test/widgets/asset_triage_withdrawal_test.dart": (
        SUITE_TRIAGE_WITHDRAWAL,
    ),
    "integration_test/asset_triage_withdrawal_test.dart": (
        SUITE_TRIAGE_WITHDRAWAL,
    ),
    "integration_test/asset_triage_withdrawal_scenarios.dart": (
        SUITE_TRIAGE_WITHDRAWAL,
    ),
    # Borrowing unsaved suite
    "integration_test/asset_borrowing_unsaved_test.dart": (
        SUITE_BORROWING_UNSAVED,
    ),
    # Shared triage/borrowing driver & planning service
    "test_driver/asset_triage_visual.dart": (
        SUITE_TRIAGE_WITHDRAWAL,
        SUITE_BORROWING_UNSAVED,
    ),
    "lib/services/asset_liability_planning_service.dart": (
        SUITE_TRIAGE_WITHDRAWAL,
        SUITE_BORROWING_UNSAVED,
    ),
    # Shared across AI current input, triage withdrawal, and borrowing unsaved
    "lib/services/asset_liability_monthly_state_store.dart": (
        SUITE_AI_CURRENT_INPUT,
        SUITE_TRIAGE_WITHDRAWAL,
        SUITE_BORROWING_UNSAVED,
    ),
    "lib/services/asset_liability_repository.dart": (
        SUITE_AI_CURRENT_INPUT,
        SUITE_TRIAGE_WITHDRAWAL,
        SUITE_BORROWING_UNSAVED,
    ),
    "lib/services/asset_recurring_tombstone_sync_service.dart": (
        SUITE_AI_CURRENT_INPUT,
        SUITE_TRIAGE_WITHDRAWAL,
        SUITE_BORROWING_UNSAVED,
    ),
    "lib/services/asset_sync_dirty_keys_store.dart": (
        SUITE_AI_CURRENT_INPUT,
        SUITE_TRIAGE_WITHDRAWAL,
        SUITE_BORROWING_UNSAVED,
    ),
    # Dining synthetic & calendar reflection suite
    "lib/models/asset_calendar_reflection.dart": (SUITE_DINING_SYNTHETIC,),
    "lib/widgets/asset_calendar_reflection_panel.dart": (
        SUITE_DINING_SYNTHETIC,
    ),
    "lib/services/asset_calendar_reflection_repository.dart": (
        SUITE_DINING_SYNTHETIC,
    ),
    "lib/services/asset_calendar_reflection_import_parser.dart": (
        SUITE_DINING_SYNTHETIC,
    ),
    "lib/services/asset_waste_training_ai_service.dart": (
        SUITE_DINING_SYNTHETIC,
    ),
    "integration_test/asset_dining_synthetic_integration_test.dart": (
        SUITE_DINING_SYNTHETIC,
    ),
    "test/fixtures/dining_page_stub.py": (SUITE_DINING_SYNTHETIC,),
    "test/fixtures/test_dining_page_stub.py": (SUITE_DINING_SYNTHETIC,),
    "test/fixtures/run_dining_integration.sh": (SUITE_DINING_SYNTHETIC,),
}

AI_SERVICE_GLOB_PATTERN = "lib/services/asset_management_ai_*.dart"
AI_SERVICE_REGEX = re.compile(r"^lib/services/asset_management_ai_[^/]+\.dart$")
AI_SUMMARY_SERVICE_PATH = "lib/services/asset_management_ai_summary_service.dart"

EXPECTED_PULL_REQUEST_PATHS = (
    SHARED_ASSET_PAGE_PATH,
    *sorted(DIRECT_PATH_SUITES.keys()),
    AI_SERVICE_GLOB_PATTERN,
    ".github/actions/setup-flutter-sdk/**",
    *SHARED_INFRA_EXACT_PATHS,
    *SELF_AND_WORKFLOW_PATHS,
)

# Shared boot / page initialization patterns in lib/pages/asset_management_page.dart.
# Any edit matching these triggers all 4 suites (Fail-Closed).
BOOT_CHANGED_PATTERNS = (
    re.compile(r"\binitState\s*\("),
    re.compile(r"\bsuper\.initState\s*\("),
    re.compile(r"_trackInitialLoad\b"),
    re.compile(r"_loadAssetLiabilityBootState\b"),
    re.compile(r"_loadDataFromSupabase\b"),
    re.compile(r"\bdebugInitialAssetData\b"),
    re.compile(r"\bdebugCalendarNow\b"),
    re.compile(r"\bdebugNow\b"),
    re.compile(r"\bassetLiabilityRepository\b"),
    re.compile(r"AssetSyncDirtyKeysStore", re.IGNORECASE),
    re.compile(r"_syncDirtyKeysStore", re.IGNORECASE),
    re.compile(r"AssetRecurringTombstoneSyncService", re.IGNORECASE),
)

BOOT_CONTEXT_PATTERNS = (
    re.compile(r"void\s+initState\s*\("),
    re.compile(r"super\.initState\s*\("),
    re.compile(r"_trackInitialLoad\b"),
    re.compile(r"_loadAssetLiabilityBootState\b"),
    re.compile(r"_loadDataFromSupabase\b"),
    re.compile(r"\bdebugInitialAssetData\b"),
    re.compile(r"\bdebugCalendarNow\b"),
)

# Per-suite patterns matched against added/removed lines and non-import context (-U4).
SUITE_CHANGED_PATTERNS: dict[str, tuple[re.Pattern[str], ...]] = {
    SUITE_AI_CURRENT_INPUT: (
        re.compile(r"aiSummaryService", re.IGNORECASE),
        re.compile(r"aiAnalysisHistoryService", re.IGNORECASE),
        re.compile(r"AssetManagementInsightService", re.IGNORECASE),
        re.compile(r"AssetManagementAi", re.IGNORECASE),
        re.compile(r"_assetManagementAi", re.IGNORECASE),
        re.compile(r"_generateAssetManagementAiSummary\b"),
        re.compile(r"_copyAssetManagementAiSummary\b"),
        re.compile(r"_buildAssetManagementAiAssistantSection\b"),
        re.compile(r"_buildAssetManagementAvailableCard\b"),
        re.compile(r"AI要約を更新"),
        re.compile(r"分析結果をコピー"),
        re.compile(r"計算に取り込まれた台帳の未払いの直接支払"),
        re.compile(r"asset_income_received_"),
        re.compile(r"_toggleIncomeReceived\b"),
        re.compile(r"asset_board_group_history"),
        re.compile(r"recurring_last_billing_date"),
        re.compile(r"asset_calendar_day_"),
        re.compile(r"asset_calendar_expanded_scroll"),
        re.compile(r"\baiEnabled\b"),
    ),
    SUITE_TRIAGE_WITHDRAWAL: (
        re.compile(r"triage_withdrawal_template_"),
        re.compile(r"asset_triage_guide_card"),
        re.compile(r"_createTriageWithdrawalTask\b"),
        re.compile(r"_buildAssetTriageGuideCard\b"),
        re.compile(r"_isSavingTriageWithdrawal\b"),
        re.compile(r"AssetTriageStepKind\b"),
        re.compile(r"withdrawalTemplates\b"),
        re.compile(r"AssetTriageGuideService", re.IGNORECASE),
        re.compile(r"出金タスクを保存できませんでした"),
        re.compile(r"生活費は専用財布へ"),
        re.compile(r"\btriagePlan\b"),
        re.compile(r"asset_board_group_history"),
    ),
    SUITE_BORROWING_UNSAVED: (
        re.compile(r"asset_flow_type_dropdown"),
        re.compile(r"借入受取"),
        re.compile(r"['\"]borrowing['\"]"),
        re.compile(r"\bAssetFlowKind\b"),
        re.compile(r"_selectedFlowType\b"),
        re.compile(r"_flowActionIcon\b"),
        re.compile(r"_flowActionColor\b"),
        re.compile(r"_flowAmountPrefix\b"),
        re.compile(r"_flowLabelToActionType\b"),
        re.compile(r"_actionTypeToFlowLabel\b"),
        re.compile(r"\bdebugInitialRecentFlows\b"),
        re.compile(r"asset_calendar_day_"),
    ),
    SUITE_DINING_SYNTHETIC: (
        re.compile(r"AssetWasteTrainingAiService", re.IGNORECASE),
        re.compile(r"wasteTraining", re.IGNORECASE),
        re.compile(r"AssetCalendarReflection", re.IGNORECASE),
        re.compile(r"_calendarReflections\b"),
        re.compile(r"_calendarFlowReflections\b"),
        re.compile(r"_calendarReflectionRevision\b"),
        re.compile(r"AssetDiningReviewCandidate", re.IGNORECASE),
        re.compile(r"diningReviewCandidates\b"),
        re.compile(r"\baiSummaryService\b"),
        re.compile(r"\baiEnabled\b"),
        re.compile(r"asset_calendar_day_"),
        re.compile(r"外食・飲酒・たばこ購入・読書の振り返り"),
    ),
}

SUITE_CONTEXT_PATTERNS: dict[str, tuple[re.Pattern[str], ...]] = {
    SUITE_AI_CURRENT_INPUT: (
        re.compile(r"_generateAssetManagementAiSummary\b"),
        re.compile(r"_copyAssetManagementAiSummary\b"),
        re.compile(r"_buildAssetManagementAiAssistantSection\b"),
        re.compile(r"_buildAssetManagementAvailableCard\b"),
        re.compile(r"AI要約を更新"),
        re.compile(r"分析結果をコピー"),
        re.compile(r"計算に取り込まれた台帳の未払いの直接支払"),
        re.compile(r"asset_income_received_"),
        re.compile(r"_toggleIncomeReceived\b"),
        re.compile(r"asset_board_group_history"),
        re.compile(r"asset_calendar_day_"),
        re.compile(r"asset_calendar_expanded_scroll"),
    ),
    SUITE_TRIAGE_WITHDRAWAL: (
        re.compile(r"_createTriageWithdrawalTask\b"),
        re.compile(r"_buildAssetTriageGuideCard\b"),
        re.compile(r"triage_withdrawal_template_"),
        re.compile(r"asset_triage_guide_card"),
        re.compile(r"AssetTriageStepKind\b"),
        re.compile(r"出金タスクを保存できませんでした"),
        re.compile(r"asset_board_group_history"),
    ),
    SUITE_BORROWING_UNSAVED: (
        re.compile(r"asset_flow_type_dropdown"),
        re.compile(r"借入受取"),
        re.compile(r"_flowLabelToActionType\b"),
        re.compile(r"_actionTypeToFlowLabel\b"),
        re.compile(r"_flowActionIcon\b"),
        re.compile(r"_flowActionColor\b"),
        re.compile(r"_flowAmountPrefix\b"),
        re.compile(r"asset_calendar_day_"),
    ),
    SUITE_DINING_SYNTHETIC: (
        re.compile(r"AssetCalendarReflectionPanel\b"),
        re.compile(r"AssetDiningReviewCandidate\b"),
        re.compile(r"_calendarFlowReflections\b"),
        re.compile(r"wasteTrainingAiService\b"),
        re.compile(r"外食・飲酒・たばこ購入・読書の振り返り"),
        re.compile(r"asset_calendar_day_"),
    ),
}


@dataclass(frozen=True)
class ScopeDecision:
    run_ai_current_input: bool
    run_triage_withdrawal: bool
    run_borrowing_unsaved: bool
    run_dining_synthetic: bool
    reason: str

    @property
    def run_browser(self) -> bool:
        return (
            self.run_ai_current_input
            or self.run_triage_withdrawal
            or self.run_borrowing_unsaved
            or self.run_dining_synthetic
        )


def _all_suites_decision(reason: str) -> ScopeDecision:
    return ScopeDecision(
        run_ai_current_input=True,
        run_triage_withdrawal=True,
        run_borrowing_unsaved=True,
        run_dining_synthetic=True,
        reason=reason,
    )


def _from_suite_set(suites: set[str], reason: str) -> ScopeDecision:
    return ScopeDecision(
        run_ai_current_input=SUITE_AI_CURRENT_INPUT in suites,
        run_triage_withdrawal=SUITE_TRIAGE_WITHDRAWAL in suites,
        run_borrowing_unsaved=SUITE_BORROWING_UNSAVED in suites,
        run_dining_synthetic=SUITE_DINING_SYNTHETIC in suites,
        reason=reason,
    )


def _normalize_path(raw_path: str) -> str:
    return raw_path.strip().replace("\\", "/")


def _sanitize_output_value(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9_.:/+,-]+", "_", value).strip("_") or "unknown"


def _is_shared_infra_path(path: str) -> bool:
    if path in SHARED_INFRA_EXACT_PATHS:
        return True
    return any(path.startswith(prefix) for prefix in SHARED_INFRA_PREFIXES)


def _direct_suites_for_path(path: str) -> tuple[str, ...]:
    if path in DIRECT_PATH_SUITES:
        return DIRECT_PATH_SUITES[path]
    if AI_SERVICE_REGEX.match(path):
        if path == AI_SUMMARY_SERVICE_PATH:
            return (SUITE_AI_CURRENT_INPUT, SUITE_DINING_SYNTHETIC)
        return (SUITE_AI_CURRENT_INPUT,)
    return ()


def suites_matched_by_asset_page_diff(diff_text: str) -> tuple[set[str], str]:
    """Return (matched_suites, match_kind) for lib/pages/asset_management_page.dart diff."""
    if not diff_text.strip():
        return set(ALL_SUITES), "empty_asset_page_diff_fail_closed"

    matched: set[str] = set()
    for raw_line in diff_text.splitlines():
        if raw_line.startswith("Binary files ") or raw_line.startswith(
            "GIT binary patch"
        ):
            return set(ALL_SUITES), "binary_asset_page_diff_fail_closed"
        if raw_line.startswith(("+++", "---", "diff --git ", "index ", "@@")):
            continue
        if raw_line.startswith(("+", "-")):
            body = raw_line[1:]
            if any(p.search(body) for p in BOOT_CHANGED_PATTERNS):
                return set(ALL_SUITES), "matched_asset_page_boot_or_shared"
            for suite, patterns in SUITE_CHANGED_PATTERNS.items():
                if any(p.search(body) for p in patterns):
                    matched.add(suite)
            continue
        if raw_line.startswith(" "):
            context_body = raw_line[1:]
            stripped = context_body.lstrip()
            if stripped.startswith(("import ", "export ", "part ")):
                continue
            if any(p.search(context_body) for p in BOOT_CONTEXT_PATTERNS):
                return set(ALL_SUITES), "matched_asset_page_boot_or_shared"
            for suite, patterns in SUITE_CONTEXT_PATTERNS.items():
                if any(p.search(context_body) for p in patterns):
                    matched.add(suite)

    if matched:
        ordered = "+".join(s for s in ALL_SUITES if s in matched)
        return matched, f"matched_asset_page:{ordered}"
    return set(), "unrelated_asset_management_page_only"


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
        return _all_suites_decision(
            f"non_pr_fail_closed:{_sanitize_output_value(event_name or 'unknown')}"
        )

    if changed_files is None:
        return _all_suites_decision("diff_unavailable_fail_closed")

    normalized = [_normalize_path(p) for p in changed_files if p.strip()]
    if not normalized:
        return _all_suites_decision("empty_diff_fail_closed")

    self_set = set(SELF_AND_WORKFLOW_PATHS)
    if any(path in self_set for path in normalized):
        return _all_suites_decision("self_or_workflow_changed")

    if any(_is_shared_infra_path(path) for path in normalized):
        return _all_suites_decision("matched_shared_flutter_infra")

    matched_suites: set[str] = set()
    reason_parts: list[str] = []

    direct_suites: set[str] = set()
    for path in normalized:
        direct_suites.update(_direct_suites_for_path(path))
    if direct_suites:
        matched_suites.update(direct_suites)
        ordered = "+".join(s for s in ALL_SUITES if s in direct_suites)
        reason_parts.append(f"direct:{ordered}")

    if SHARED_ASSET_PAGE_PATH in normalized:
        if asset_page_diff is None:
            return _all_suites_decision("asset_page_diff_unavailable_fail_closed")
        page_suites, page_reason = suites_matched_by_asset_page_diff(asset_page_diff)
        if page_suites:
            matched_suites.update(page_suites)
            reason_parts.append(page_reason)
        elif not matched_suites:
            return _from_suite_set(set(), "unrelated_asset_management_page_only")

    if matched_suites:
        return _from_suite_set(matched_suites, ",".join(reason_parts))

    return _from_suite_set(set(), "no_asset_ai_browser_paths_matched")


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


def _bool_str(val: bool) -> str:
    return "true" if val else "false"


def write_github_output(output_path: Path, decision: ScopeDecision) -> None:
    lines = [
        f"run_browser={_bool_str(decision.run_browser)}",
        f"run_ai_current_input={_bool_str(decision.run_ai_current_input)}",
        f"run_triage_withdrawal={_bool_str(decision.run_triage_withdrawal)}",
        f"run_borrowing_unsaved={_bool_str(decision.run_borrowing_unsaved)}",
        f"run_dining_synthetic={_bool_str(decision.run_dining_synthetic)}",
        f"reason={_sanitize_output_value(decision.reason)}",
    ]
    with output_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def write_step_summary(summary_path: Path, decision: ScopeDecision) -> None:
    status = "RUN" if decision.run_browser else "SKIP"
    body = (
        "### Asset AI browser integration scope\n\n"
        f"- Decision: `{status}` (`run_browser={_bool_str(decision.run_browser)}`)\n"
        f"- Suites: "
        f"`ai_current_input={_bool_str(decision.run_ai_current_input)}`, "
        f"`triage_withdrawal={_bool_str(decision.run_triage_withdrawal)}`, "
        f"`borrowing_unsaved={_bool_str(decision.run_borrowing_unsaved)}`, "
        f"`dining_synthetic={_bool_str(decision.run_dining_synthetic)}`\n"
        f"- Reason: `{_sanitize_output_value(decision.reason)}`\n"
    )
    with summary_path.open("a", encoding="utf-8", newline="\n") as handle:
        handle.write(body)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Classify pull_request scope for asset-ai-browser-integration.yml."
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
        f"run_browser={_bool_str(decision.run_browser)} "
        f"ai={_bool_str(decision.run_ai_current_input)} "
        f"triage={_bool_str(decision.run_triage_withdrawal)} "
        f"borrowing={_bool_str(decision.run_borrowing_unsaved)} "
        f"dining={_bool_str(decision.run_dining_synthetic)} "
        f"reason={decision.reason}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
