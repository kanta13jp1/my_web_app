#!/usr/bin/env python3
"""Unit and workflow-alignment contract tests for classify_visual_regression_scope.py."""

from __future__ import annotations

from pathlib import Path
import re
import sys
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import classify_visual_regression_scope as scope  # noqa: E402


class VisualRegressionScopeTest(unittest.TestCase):
    def test_unrelated_flutter_page_skips_all_isolated_suites(self) -> None:
        decisions = scope.classify_suites(
            ["lib/pages/asset_management_page.dart"],
            repo_root=REPO_ROOT,
            event_name="pull_request",
        )
        self.assertEqual(decisions, {name: False for name in scope.SUITE_NAMES})

    def test_fail_closed_on_non_pr_empty_or_missing_diff(self) -> None:
        expected_all = {name: True for name in scope.SUITE_NAMES}
        self.assertEqual(
            scope.classify_suites(
                ["lib/pages/asset_management_page.dart"],
                repo_root=REPO_ROOT,
                event_name="workflow_dispatch",
            ),
            expected_all,
        )
        self.assertEqual(
            scope.classify_suites([], repo_root=REPO_ROOT, event_name="pull_request"),
            expected_all,
        )
        self.assertEqual(
            scope.classify_suites(None, repo_root=REPO_ROOT, event_name="pull_request"),
            expected_all,
        )
        self.assertEqual(
            scope.classify_suites(
                ["lib/pages/asset_management_page.dart"],
                repo_root=REPO_ROOT,
                event_name="pull_request",
                force_all=True,
            ),
            expected_all,
        )

    def test_shared_infra_and_web_shell_trigger_all_suites(self) -> None:
        expected_all = {name: True for name in scope.SUITE_NAMES}
        shared_samples = [
            ".github/workflows/visual-regression.yml",
            ".github/actions/setup-flutter-sdk/action.yml",
            "pubspec.yaml",
            "pubspec.lock",
            "package.json",
            "package-lock.json",
            "playwright.config.ts",
            "scripts/flutter_spa_server.py",
            "scripts/classify_visual_regression_scope.py",
            "scripts/classify_visual_regression_scope_test.py",
            "web/index.html",
            "web/manifest.json",
            "web/flutter_bootstrap.js",
        ]
        for sample in shared_samples:
            with self.subTest(sample=sample):
                self.assertEqual(
                    scope.classify_suites(
                        [sample], repo_root=REPO_ROOT, event_name="pull_request"
                    ),
                    expected_all,
                )

    def test_dynamic_transitive_dart_deps_match_chat_replay_and_inbox(self) -> None:
        chat_deps, chat_complete = scope.trace_dart_transitive_deps(
            REPO_ROOT, scope.DART_FIXTURE_ENTRIES["chat_replay"]
        )
        self.assertTrue(chat_complete)
        self.assertIn("lib/widgets/critical_action_dialog.dart", chat_deps)
        self.assertIn("lib/pages/chat_replay_page.dart", chat_deps)

        decisions = scope.classify_suites(
            ["lib/widgets/critical_action_dialog.dart"],
            repo_root=REPO_ROOT,
            event_name="pull_request",
        )
        self.assertTrue(decisions["chat_replay"])
        for suite in scope.SUITE_NAMES:
            if suite != "chat_replay":
                self.assertFalse(decisions[suite], f"unexpected trigger for {suite}")

        inbox_decisions = scope.classify_suites(
            ["lib/widgets/inbox_quick_capture_dialog.dart"],
            repo_root=REPO_ROOT,
            event_name="pull_request",
        )
        self.assertTrue(inbox_decisions["inbox_adaptive"])
        for suite in scope.SUITE_NAMES:
            if suite != "inbox_adaptive":
                self.assertFalse(
                    inbox_decisions[suite], f"unexpected trigger for {suite}"
                )

    def test_missing_dart_import_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_root = Path(tmp)
            fixture = tmp_root / "test/fixtures/inbox_adaptive_app.dart"
            fixture.parent.mkdir(parents=True, exist_ok=True)
            fixture.write_text(
                "import 'package:my_web_app/widgets/missing_widget.dart';\n",
                encoding="utf-8",
            )
            deps, complete = scope.trace_dart_transitive_deps(
                tmp_root, ("test/fixtures/inbox_adaptive_app.dart",)
            )
            self.assertFalse(complete)
            self.assertIn("lib/widgets/missing_widget.dart", deps)

            decisions = scope.classify_suites(
                ["lib/pages/unrelated_page.dart"],
                repo_root=tmp_root,
                event_name="pull_request",
            )
            self.assertTrue(decisions["inbox_adaptive"])
            self.assertTrue(decisions["chat_replay"])

    def test_static_lab_suites_and_shared_lab_helpers(self) -> None:
        lab_cases = [
            ("web/labs/jwenv/index.html", {"jwenv"}),
            ("firebase.json", {"jwenv"}),
            ("web/labs/hiragana-garden/model.mjs", {"hiragana"}),
            ("test/hiragana/model.test.mjs", {"hiragana"}),
            ("web/labs/blur-studio/index.html", {"blur_studio"}),
            ("web/labs/sound-bloom/index.html", {"lab_json_download"}),
            ("web/labs/jev-mario/index.html", {"lab_json_download"}),
            ("test/e2e/lab_api_reference.spec.ts", {"lab_api_reference"}),
            (
                "web/labs/shared/download-json.mjs",
                {"jwenv", "hiragana", "blur_studio", "lab_json_download", "lab_api_reference"},
            ),
        ]
        for changed, expected_true in lab_cases:
            with self.subTest(changed=changed):
                decisions = scope.classify_suites(
                    [changed], repo_root=REPO_ROOT, event_name="pull_request"
                )
                actual_true = {k for k, v in decisions.items() if v}
                self.assertEqual(actual_true, expected_true)

    def test_cli_writes_sanitized_github_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            changed_file = tmp_dir / "changed.txt"
            changed_file.write_text(
                "lib/pages/asset_management_page.dart\n", encoding="utf-8"
            )
            gh_out = tmp_dir / "github_output.txt"
            rc = scope.main(
                [
                    "--repo-root",
                    str(REPO_ROOT),
                    "--event-name",
                    "pull_request",
                    "--changed-files",
                    str(changed_file),
                    "--github-output",
                    str(gh_out),
                ]
            )
            self.assertEqual(rc, 0)
            lines = gh_out.read_text(encoding="utf-8").splitlines()
            self.assertEqual(
                lines, [f"{suite}=false" for suite in scope.SUITE_NAMES]
            )

    def test_workflow_alignment_contract(self) -> None:
        wf_path = REPO_ROOT / ".github/workflows/visual-regression.yml"
        text = wf_path.read_text(encoding="utf-8")

        # 1. Shallow merge-parent checkout preserved without expanding permissions.
        self.assertIn("persist-credentials: false", text)
        self.assertIn("fetch-depth: 2", text)
        self.assertNotIn("pull-requests:", text)

        # 2. PR paths cover classifier, tests, and fixture entrypoints.
        for required_path in (
            "scripts/classify_visual_regression_scope.py",
            "scripts/classify_visual_regression_scope_test.py",
            "test/fixtures/chat_replay_app.dart",
            "test/fixtures/inbox_adaptive_app.dart",
            "test/pages/chat_replay_page_test.dart",
            "test/pages/asset_chat_history_page_test.dart",
            "test/web/jwenv_hosting.test.mjs",
            "test/web/jwenv_validation.test.mjs",
            "test/hiragana/**",
        ):
            self.assertIn(f"- {required_path}", text)

        # 3. Every gated step uses Fail-Closed != 'false' and its referenced
        #    test/fixture files trigger that exact suite.
        expected_step_contracts = [
            (
                "Verify saved chat presentation without requests",
                "chat_replay",
                (
                    "test/pages/chat_replay_page_test.dart",
                    "test/pages/asset_chat_history_page_test.dart",
                    "test/fixtures/chat_replay_app.dart",
                    "test/e2e/chat_replay.spec.ts",
                ),
            ),
            (
                "Verify model-free Jwenv input checks",
                "jwenv",
                (
                    "test/web/jwenv_hosting.test.mjs",
                    "test/web/jwenv_validation.test.mjs",
                    "test/e2e/jwenv_lab.spec.ts",
                ),
            ),
            (
                "Verify hiragana tracing and recovery",
                "hiragana",
                (
                    "test/hiragana/model.test.mjs",
                    "test/e2e/hiragana_garden.spec.ts",
                ),
            ),
            (
                "Verify Blur Studio controls and fallbacks",
                "blur_studio",
                ("test/e2e/blur_studio.spec.ts",),
            ),
            (
                "Verify shared JSON download consumers",
                "lab_json_download",
                ("test/e2e/lab_json_download.spec.ts",),
            ),
            (
                "Verify generated API reference usability",
                "lab_api_reference",
                ("test/e2e/lab_api_reference.spec.ts",),
            ),
            (
                "Verify Inbox platform dismissal and save recovery",
                "inbox_adaptive",
                (
                    "test/fixtures/inbox_adaptive_app.dart",
                    "test/e2e/inbox_adaptive.spec.ts",
                ),
            ),
        ]

        step_blocks = re.split(r"\n(?=\s{6}- name: )", text)
        steps_by_name: dict[str, str] = {}
        for block in step_blocks:
            m = re.match(r"\s{6}- name: (.+)", block)
            if m:
                steps_by_name[m.group(1).strip()] = block

        for step_name, suite_key, invoked_files in expected_step_contracts:
            with self.subTest(step=step_name):
                self.assertIn(step_name, steps_by_name)
                block = steps_by_name[step_name]
                self.assertIn(
                    f"if: steps.suite_scope.outputs.{suite_key} != 'false'", block
                )
                for fpath in invoked_files:
                    self.assertIn(fpath, block)
                    decisions = scope.classify_suites(
                        [fpath], repo_root=REPO_ROOT, event_name="pull_request"
                    )
                    self.assertTrue(
                        decisions[suite_key],
                        f"{fpath} must trigger suite {suite_key}",
                    )

        # 4. Core visual baseline and main-app route steps remain ungated.
        for core_step in (
            "Build isolated Flutter Web fixture",
            "Start short-lived SPA server",
            "Compare or generate reviewed baselines",
            "Verify monthly budget allocation and recovery",
            "Verify integrated Lumen Path route",
        ):
            with self.subTest(core_step=core_step):
                self.assertIn(core_step, steps_by_name)
                self.assertNotIn("steps.suite_scope.outputs.", steps_by_name[core_step])


if __name__ == "__main__":
    unittest.main()
