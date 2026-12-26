#!/usr/bin/env python3
"""Stdlib-only unit, git integration, and workflow contract tests for home-calendar-browser.yml."""

from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from scripts import classify_home_calendar_browser_scope as mod  # noqa: E402

SAMPLE_README_TEST = """@TestOn('browser')
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget createTestWidget(Widget child) => child;

  group('README Features Smoke Test', () {
    testWidgets('Feature: HomePage default uses curated navigation sections',
        (WidgetTester tester) async {
      expect(true, isTrue);
    });

    for (final brightness in Brightness.values) {
      testWidgets('Feature: HomePage follows system theme ($brightness)', (
        tester,
      ) async {
        expect(brightness, isNotNull);
      });
    }

    testWidgets('Feature: HomePage calendar day shows slips and missing items',
        (WidgetTester tester) async {
      expect(true, isTrue);
    });

    testWidgets('Feature: HomePage calendar summary pills filter highlights',
        (WidgetTester tester) async {
      expect(true, isTrue);
    });

    testWidgets('Feature: HomePage calendar can move between months',
        (WidgetTester tester) async {
      expect(true, isTrue);
    });

    testWidgets('Feature: NoteListPage renders correctly',
        (WidgetTester tester) async {
      expect(find.byKey(const Key('note_list_page_fab')), findsOneWidget);
    });
  });
}
"""


def _extract_pull_request_paths(workflow_text: str) -> list[str]:
    lines = workflow_text.splitlines()
    in_pr = False
    in_paths = False
    collected: list[str] = []
    for line in lines:
        if re.match(r"^  pull_request:\s*$", line):
            in_pr = True
            in_paths = False
            continue
        if in_pr and re.match(r"^  [a-zA-Z0-9_-]+:", line):
            break
        if in_pr and re.match(r"^    paths:\s*$", line):
            in_paths = True
            continue
        if in_paths:
            match = re.match(r'^\s+-\s+["\']?([^"\']+)["\']?\s*$', line)
            if match:
                collected.append(match.group(1))
            elif line.strip() and not line.strip().startswith("#"):
                break
    return collected


def _extract_job_section(workflow_text: str, job_name: str) -> str:
    lines = workflow_text.splitlines()
    start_idx: int | None = None
    for idx, line in enumerate(lines):
        if re.match(rf"^  {re.escape(job_name)}:\s*$", line):
            start_idx = idx
            break
    if start_idx is None:
        return ""
    end_idx = len(lines)
    for idx in range(start_idx + 1, len(lines)):
        if re.match(r"^  [a-zA-Z0-9_-]+:\s*$", lines[idx]) or re.match(
            r"^[a-zA-Z0-9_-]+:", lines[idx]
        ):
            end_idx = idx
            break
    return "\n".join(lines[start_idx:end_idx])


def _git(cwd: Path, *args: str) -> str:
    proc = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        capture_output=True,
        text=True,
        encoding="utf-8",
        check=True,
    )
    return proc.stdout


def _init_repo(tmp: Path, initial_files: dict[str, str]) -> None:
    _git(tmp, "init", "-q")
    _git(tmp, "config", "user.email", "ci-test@example.com")
    _git(tmp, "config", "user.name", "CI Test")
    for rel, content in initial_files.items():
        target = tmp / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8", newline="\n")
    _git(tmp, "add", ".")
    _git(tmp, "commit", "-q", "-m", "base")


def _commit_files(tmp: Path, updates: dict[str, str], msg: str = "update") -> None:
    for rel, content in updates.items():
        target = tmp / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8", newline="\n")
    _git(tmp, "add", ".")
    _git(tmp, "commit", "-q", "-m", msg)


class WorkflowContractTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_path = REPO_ROOT / mod.WORKFLOW_PATH
        self.workflow_text = self.workflow_path.read_text(encoding="utf-8")

    def test_permissions_are_least_privilege_and_read_only(self) -> None:
        self.assertRegex(self.workflow_text, r"(?m)^permissions:\s*\{\}\s*$")
        self.assertNotRegex(self.workflow_text, r"(?m):\s*write\s*$")
        for job_name in ("scope", "calendar"):
            section = _extract_job_section(self.workflow_text, job_name)
            self.assertTrue(section, f"Missing job {job_name}")
            self.assertRegex(section, r"(?m)^    permissions:\s*$")
            self.assertRegex(section, r"(?m)^      contents:\s*read\s*$")

    def test_checkout_steps_disable_persist_credentials_and_scope_uses_depth_2(
        self,
    ) -> None:
        scope_sec = _extract_job_section(self.workflow_text, "scope")
        cal_sec = _extract_job_section(self.workflow_text, "calendar")
        self.assertIn("uses: actions/checkout@", scope_sec)
        self.assertIn("persist-credentials: false", scope_sec)
        self.assertIn("fetch-depth: 2", scope_sec)
        self.assertIn("uses: actions/checkout@", cal_sec)
        self.assertIn("persist-credentials: false", cal_sec)

    def test_pull_request_paths_match_expected_without_duplicates_or_dead_test(
        self,
    ) -> None:
        self.assertRegex(self.workflow_text, r"(?m)^  workflow_dispatch:\s*$")
        paths = _extract_pull_request_paths(self.workflow_text)
        self.assertEqual(len(paths), len(set(paths)), "Duplicate paths in workflow")
        self.assertNotIn(
            "test/widgets/home_calendar_month_header_test.dart",
            paths,
            "Unexecuted VM test must not trigger Chrome browser regression",
        )
        self.assertEqual(tuple(paths), mod.WORKFLOW_EXPECTED_PATHS)

    def test_calendar_job_is_gated_and_runs_single_chrome_compilation(self) -> None:
        cal_sec = _extract_job_section(self.workflow_text, "calendar")
        self.assertRegex(cal_sec, r"(?m)^    needs:\s*scope\s*$")
        self.assertRegex(
            cal_sec,
            r"(?m)^    if:\s*needs\.scope\.outputs\.run_calendar == 'true'\s*$",
        )
        chrome_invocations = re.findall(
            r"flutter\s+test\s+--platform\s+chrome", cal_sec
        )
        self.assertEqual(
            len(chrome_invocations),
            1,
            "All 5 Home browser test patterns must share a single Chrome compilation",
        )
        self.assertIn(mod.COMBINED_TEST_NAME_REGEX, cal_sec)
        self.assertIn("--file-reporter json:", cal_sec)
        self.assertIn("--verify-results", cal_sec)
        self.assertIn(
            "git grep -n -F -e home_section_site_guide_ai -e home_legacy_site_guide_ai -- .",
            cal_sec,
        )


class RealReadmeFeaturesTestAlignmentTests(unittest.TestCase):
    def test_combined_regex_and_block_parser_align_with_real_test_file(self) -> None:
        real_test = REPO_ROOT / mod.README_FEATURES_TEST_PATH
        if not real_test.is_file():
            self.skipTest("Real test/readme_features_test.dart not present in workspace")
        src = real_test.read_text(encoding="utf-8")
        blocks = mod.parse_readme_test_blocks(src)
        self.assertIsNotNone(blocks)
        assert blocks is not None
        target_blocks = [b for b in blocks if b.is_target]
        unrelated_blocks = [b for b in blocks if not b.is_target]
        self.assertEqual(len(target_blocks), len(mod.TARGET_TEST_PREFIXES))
        self.assertGreaterEqual(len(unrelated_blocks), 10)

        pattern = re.compile(mod.COMBINED_TEST_NAME_REGEX)
        for expected in mod.EXPECTED_BROWSER_TEST_NAMES:
            self.assertIsNotNone(
                pattern.search(expected), f"Regex failed to match {expected}"
            )

        all_names = re.findall(r"'(Feature: [^']+)'", src)
        matched_raw = [
            name
            for name in all_names
            if pattern.search(f"README Features Smoke Test {name}")
        ]
        self.assertEqual(len(matched_raw), len(mod.TARGET_TEST_PREFIXES))


class ScopeClassifierTests(unittest.TestCase):
    def test_non_pr_event_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            decision = mod.classify_changes(Path(td), "workflow_dispatch", [])
            self.assertTrue(decision.run_calendar)
            self.assertIn("non_pr_event:workflow_dispatch", decision.reason)

    def test_self_and_workflow_changes_always_run(self) -> None:
        for path in mod.SELF_AND_WORKFLOW_PATHS:
            decision = mod.classify_changes(Path("."), "pull_request", [path])
            self.assertTrue(decision.run_calendar)
            self.assertEqual(decision.reason, "self_or_workflow_changed")

    def test_shared_infra_changes_always_run(self) -> None:
        for path in (
            "pubspec.yaml",
            "pubspec.lock",
            ".github/actions/setup-flutter-sdk/action.yml",
        ):
            decision = mod.classify_changes(Path("."), "pull_request", [path])
            self.assertTrue(decision.run_calendar)
            self.assertEqual(decision.reason, "shared_infra_changed")

    def test_direct_dependencies_always_run(self) -> None:
        for path in (
            "lib/pages/home_page.dart",
            "lib/widgets/home_calendar_summary_pill.dart",
            "lib/widgets/home_calendar_detail_section.dart",
            "lib/widgets/home_curated_calendar_section.dart",
            "lib/widgets/home_tier/new_features_list.dart",
            "lib/models/home_daily_cashflow_summary.dart",
            "lib/utils/home_calendar_day_composition.dart",
            "lib/utils/home_cashflow_bundle_loader.dart",
            "lib/services/abstinence_guard_store.dart",
            "lib/services/theme_service.dart",
        ):
            decision = mod.classify_changes(Path("."), "pull_request", [path])
            self.assertTrue(decision.run_calendar, f"Expected RUN for {path}")
            self.assertEqual(decision.reason, "direct_dependency_changed")

    def test_unrelated_repo_file_skips(self) -> None:
        decision = mod.classify_changes(
            Path("."), "pull_request", ["docs/README.md", "lib/pages/note_list_page.dart"]
        )
        self.assertFalse(decision.run_calendar)
        self.assertEqual(decision.reason, "no_watched_files_changed")

    def test_readme_test_unrelated_block_edit_skips_in_real_git_repo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo = Path(td)
            _init_repo(repo, {mod.README_FEATURES_TEST_PATH: SAMPLE_README_TEST})
            updated = SAMPLE_README_TEST.replace(
                "note_list_page_fab", "note_list_page_fab_v2"
            )
            _commit_files(repo, {mod.README_FEATURES_TEST_PATH: updated})
            decision = mod.classify_changes(repo, "pull_request")
            self.assertFalse(decision.run_calendar)
            self.assertEqual(decision.reason, "readme_test_unrelated_blocks_only")

    def test_readme_test_target_block_edit_runs_in_real_git_repo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo = Path(td)
            _init_repo(repo, {mod.README_FEATURES_TEST_PATH: SAMPLE_README_TEST})
            updated = SAMPLE_README_TEST.replace(
                "expect(brightness, isNotNull);",
                "expect(brightness, isNotNull); // theme check",
            )
            _commit_files(repo, {mod.README_FEATURES_TEST_PATH: updated})
            decision = mod.classify_changes(repo, "pull_request")
            self.assertTrue(decision.run_calendar)
            self.assertEqual(decision.reason, "readme_test_target_or_shared_changed")

    def test_readme_test_shared_helper_edit_runs_in_real_git_repo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo = Path(td)
            _init_repo(repo, {mod.README_FEATURES_TEST_PATH: SAMPLE_README_TEST})
            updated = SAMPLE_README_TEST.replace(
                "Widget createTestWidget(Widget child) => child;",
                "Widget createTestWidget(Widget child) => MaterialApp(home: child);",
            )
            _commit_files(repo, {mod.README_FEATURES_TEST_PATH: updated})
            decision = mod.classify_changes(repo, "pull_request")
            self.assertTrue(decision.run_calendar)
            self.assertEqual(decision.reason, "readme_test_target_or_shared_changed")

    def test_unparseable_readme_test_fails_closed(self) -> None:
        res = mod.classify_readme_test_change(
            "void main() {}", "void main() { // edit }", "@@ -1 +1 @@\n-a\n+b\n"
        )
        self.assertTrue(res.run_calendar)
        self.assertEqual(res.reason, "readme_test_parse_fail_closed")

    def test_missing_parent_commit_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            repo = Path(td)
            _init_repo(repo, {"README.md": "hello\n"})
            decision = mod.classify_changes(repo, "pull_request")
            self.assertTrue(decision.run_calendar)
            self.assertEqual(decision.reason, "git_diff_failed_fail_closed")


class ResultVerifierAndCliTests(unittest.TestCase):
    def _write_jsonl(self, path: Path, events: list[dict[str, object]]) -> None:
        path.write_text(
            "\n".join(json.dumps(e) for e in events) + "\n",
            encoding="utf-8",
            newline="\n",
        )

    def test_all_six_expected_tests_passing_succeeds(self) -> None:
        events: list[dict[str, object]] = [
            {"type": "testStart", "test": {"id": 0, "name": "loading test/readme_features_test.dart"}},
            {"type": "testDone", "testID": 0, "result": "success", "skipped": False, "hidden": True},
        ]
        for idx, name in enumerate(mod.EXPECTED_BROWSER_TEST_NAMES, start=1):
            events.append({"type": "testStart", "test": {"id": idx, "name": name}})
            events.append(
                {
                    "type": "testDone",
                    "testID": idx,
                    "result": "success",
                    "skipped": False,
                    "hidden": False,
                }
            )
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "results.json"
            summary = Path(td) / "summary.md"
            self._write_jsonl(p, events)
            rc = mod.main(["--verify-results", str(p), "--summary-file", str(summary)])
            self.assertEqual(rc, 0)
            self.assertIn("6/6", summary.read_text(encoding="utf-8"))

    def test_missing_expected_test_fails(self) -> None:
        events: list[dict[str, object]] = []
        for idx, name in enumerate(mod.EXPECTED_BROWSER_TEST_NAMES[:-1], start=1):
            events.append({"type": "testStart", "test": {"id": idx, "name": name}})
            events.append(
                {
                    "type": "testDone",
                    "testID": idx,
                    "result": "success",
                    "skipped": False,
                    "hidden": False,
                }
            )
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "results.json"
            self._write_jsonl(p, events)
            res = mod.verify_flutter_json_results(p)
            self.assertFalse(res.ok)
            self.assertEqual(res.missing_expected, (mod.EXPECTED_BROWSER_TEST_NAMES[-1],))

    def test_skipped_or_failed_expected_test_fails(self) -> None:
        events: list[dict[str, object]] = []
        for idx, name in enumerate(mod.EXPECTED_BROWSER_TEST_NAMES, start=1):
            events.append({"type": "testStart", "test": {"id": idx, "name": name}})
            events.append(
                {
                    "type": "testDone",
                    "testID": idx,
                    "result": "failure" if idx == 2 else "success",
                    "skipped": idx == 1,
                    "hidden": False,
                }
            )
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "results.json"
            self._write_jsonl(p, events)
            res = mod.verify_flutter_json_results(p)
            self.assertFalse(res.ok)
            self.assertEqual(res.skipped_expected, (mod.EXPECTED_BROWSER_TEST_NAMES[0],))
            self.assertEqual(res.failed_tests, (mod.EXPECTED_BROWSER_TEST_NAMES[1],))

    def test_cli_writes_sanitized_github_output_and_summary(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out_file = Path(td) / "gh_output.txt"
            summary = Path(td) / "summary.md"
            rc = mod.main(
                [
                    "--repo-root",
                    td,
                    "--event-name",
                    "workflow_dispatch\ninjected",
                    "--github-output",
                    str(out_file),
                    "--summary-file",
                    str(summary),
                ]
            )
            self.assertEqual(rc, 0)
            out_text = out_file.read_text(encoding="utf-8")
            self.assertEqual(len(out_text.splitlines()), 2)
            self.assertIn("run_calendar=true", out_text)
            self.assertIn("non_pr_event:workflow_dispatch injected", out_text)


if __name__ == "__main__":
    unittest.main()
