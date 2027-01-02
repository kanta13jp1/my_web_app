#!/usr/bin/env python3
from __future__ import annotations

import re
import unittest
from fnmatch import fnmatchcase
from pathlib import Path

from check_cicd_path_filters import _extract_paths_ignore
from classify_ci_changes import NOTION_AUDIT_TESTS, SKILL_CONTRACT_TESTS, classify


class ClassifyCiChangesTest(unittest.TestCase):
    def test_playwright_evidence_repair_does_not_deploy_application(self) -> None:
        evidence_paths = [
            "playwright.config.ts",
            "scripts/summarize_playwright_results.mjs",
            "scripts/summarize_playwright_results_test.mjs",
            "scripts/playwright_report_persistence_test.mjs",
        ]
        changed_paths = [
            *evidence_paths,
            ".github/workflows/minimal-e2e-gate.yml",
            ".github/workflows/e2e-smoke.yml",
            ".github/workflows/deploy-prod.yml",
            "scripts/classify_ci_changes_test.py",
            "memory/vault/2026-09-21-palm-reading-integration-audit.md",
        ]
        result = classify(changed_paths)
        self.assertFalse(result["deployable"])
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/deploy-prod.yml").read_text(
            encoding="utf-8"
        )
        ignores = _extract_paths_ignore(workflow)
        for path in changed_paths:
            with self.subTest(path=path):
                self.assertTrue(any(fnmatchcase(path, pattern) for pattern in ignores))
        for path in evidence_paths:
            self.assertIn(path, ignores, "CI evidence exceptions must be explicit")
        for path in [
            "scripts/render_web_supabase_config.py", "web/index.html",
            "supabase/functions/ai-hub/index.ts",
            "supabase/migrations/20260921041500_create_palm_reading_history.sql",
        ]:
            with self.subTest(runtime_path=path):
                self.assertFalse(any(fnmatchcase(path, pattern) for pattern in ignores))
        self.assertTrue(classify([*changed_paths, "web/index.html"])["deployable"])

    def test_migration_does_not_start_flutter_deno_or_web(self) -> None:
        result = classify(["supabase/migrations/20260814000000_seed.sql"])

        self.assertTrue(result["migration"])
        self.assertFalse(result["flutter"])
        self.assertFalse(result["web"])
        self.assertFalse(result["edge"])
        self.assertFalse(result["caption"])
        self.assertTrue(result["deployable"])

    def test_seed_test_needs_flutter_but_not_web_build(self) -> None:
        result = classify(["test/services/ai_university_video_seed_test.dart"])

        self.assertTrue(result["flutter"])
        self.assertFalse(result["web"])
        self.assertFalse(result["deployable"])

    def test_business_browser_config_requires_checks_without_deployment(self) -> None:
        for path in [
            "playwright.config.ts", "playwright.business-execution.config.ts",
            "package.json", "package-lock.json",
            "test/e2e/business_execution.spec.ts",
            "test/fixtures/business_execution_app.dart",
        ]:
            with self.subTest(path=path):
                result = classify([path])
                self.assertTrue(result["flutter"])
                self.assertFalse(result["web"])
                self.assertFalse(result["deployable"])

    def test_fixture_infrastructure_changes_cannot_skip_its_browser_gate(self) -> None:
        for path in [
            ".github/workflows/ci.yml",
            "scripts/classify_ci_changes.py",
            "scripts/classify_ci_changes_test.py",
            "scripts/serve_business_execution_fixture.py",
            "scripts/serve_business_execution_fixture_test.py",
        ]:
            with self.subTest(path=path):
                result = classify([path])
                self.assertTrue(result["business_execution"])
                self.assertTrue(result["flutter"])
                self.assertFalse(result["deployable"])

    def test_lock_test_only_change_runs_its_own_required_chrome_step(self) -> None:
        result = classify(["test/web/business_execution_lock_test.dart"])
        self.assertTrue(result["business_execution"])
        self.assertTrue(result["flutter"])
        self.assertFalse(result["web"])
        self.assertFalse(result["deployable"])
        workflow = (Path(__file__).resolve().parents[1] /
                    ".github/workflows/ci.yml").read_text(encoding="utf-8")
        step = workflow.split(
            "      - name: Run business execution browser lock tests\n", 1,
        )[1].split("      - name:", 1)[0]
        self.assertIn("id: business_execution_locks", step)
        self.assertIn("if: steps.changes.outputs.business_execution == 'true'", step)
        self.assertIn(
            "run: flutter test --platform chrome "
            "test/web/business_execution_lock_test.dart", step,
        )
        self.assertIn("continue-on-error: false", step)
        self.assertNotIn("steps.changes.outputs.web", step)
        smoke = workflow.split(
            "      - name: Run web import smoke tests\n", 1,
        )[1].split("      - name:", 1)[0]
        self.assertIn("if: steps.changes.outputs.web == 'true'", smoke)
        self.assertNotIn("business_execution_lock_test.dart", smoke)

    def test_fixture_sdk_and_asset_dependencies_require_browser_gate(self) -> None:
        for path in [
            ".github/actions/setup-flutter-sdk/action.yml",
            ".github/actions/setup-flutter-sdk/install.sh",
            "assets/fonts/test.ttf",
            "assets/images/test.png",
        ]:
            with self.subTest(path=path):
                result = classify([path])
                self.assertTrue(result["business_execution"])
                self.assertTrue(result["flutter"])
        self.assertFalse(classify([
            "assets/data/tiger_remediation_status.json",
        ])["business_execution"])

    def test_unrelated_flutter_changes_do_not_build_business_fixture(self) -> None:
        for path in [
            "lib/pages/reading_page.dart",
            "test/services/unrelated_test.dart",
        ]:
            with self.subTest(path=path):
                self.assertFalse(classify([path])["business_execution"])

    def test_app_code_needs_flutter_and_web(self) -> None:
        result = classify(["lib/pages/ai_university_page.dart"])

        self.assertTrue(result["flutter"])
        self.assertTrue(result["web"])

    def test_hosting_config_needs_web_deploy(self) -> None:
        result = classify(["firebase.json"])

        self.assertTrue(result["flutter"])
        self.assertTrue(result["web"])
        self.assertTrue(result["deployable"])

    def test_edge_and_caption_are_independent(self) -> None:
        edge = classify(["supabase/functions/app-hub/index.ts"])
        caption = classify(["services/caption-transcoder/test.js"])

        self.assertTrue(edge["edge"])
        self.assertFalse(edge["caption"])
        self.assertTrue(caption["caption"])
        self.assertFalse(caption["edge"])

    def test_tiger_status_triggers_tiger_group_only(self) -> None:
        result = classify(["assets/data/tiger_remediation_status.json"])

        self.assertTrue(result["tiger"])
        self.assertFalse(result["flutter"])
        self.assertFalse(result["web"])
        self.assertFalse(result["deployable"])

    def test_skill_python_suites_do_not_start_flutter(self) -> None:
        workflow = (Path(__file__).resolve().parents[1] /
                    ".github/workflows/agent-skill-contract.yml").read_text(encoding="utf-8")
        pr_paths = workflow.split("  pull_request:", 1)[1].split("  push:", 1)[0]
        for path in SKILL_CONTRACT_TESTS:
            with self.subTest(path=path):
                self.assertFalse(classify([path])["flutter"])
                self.assertFalse(classify([path])["deployable"])
                self.assertIn('"' + path + '"', pr_paths)
                self.assertIn("python " + path, workflow)

    def test_mixed_app_or_dart_changes_still_require_flutter(self) -> None:
        for path in ["lib/main.dart", "test/scripts/tool_test.dart",
                     "test/services/example_test.dart", "pubspec.lock"]:
            with self.subTest(path=path):
                self.assertTrue(classify([*SKILL_CONTRACT_TESTS, path])["flutter"])

    def test_notion_suites_have_dedicated_pr_validation(self) -> None:
        self.assertEqual(NOTION_AUDIT_TESTS, (
            "test/scripts/test_notion_migration_cloud_audit.py",
            "test/scripts/test_notion_wbs_import_plan.py",
        ))
        workflow = (Path(__file__).resolve().parents[1] /
                    ".github/workflows/notion-migration-cloud-audit.yml").read_text(
                        encoding="utf-8")
        pr_paths = workflow.split("  pull_request:\n    paths:\n", 1)[1].split(
            "  workflow_dispatch:", 1)[0]
        paths = [line.strip().removeprefix("- ") for line in pr_paths.splitlines()
                 if line.strip().startswith("- ")]
        validate = workflow.split("  validate:\n", 1)[1].split("  audit:\n", 1)[0]
        self.assertIn("if: github.event_name == 'pull_request'", validate)
        self.assertNotIn("continue-on-error", validate)
        for path in NOTION_AUDIT_TESTS:
            with self.subTest(path=path):
                self.assertIn(path, paths)
                self.assertIn("          PYTHONPATH=. python " + path + "\n", validate)
                self.assertFalse(any(classify([path]).values()))
        self.assertFalse(any(classify([
            "scripts/notion_migration_cloud_audit.py", *NOTION_AUDIT_TESTS,
        ]).values()))

    def test_notion_exceptions_preserve_mixed_and_forced_validation(self) -> None:
        for path in ["lib/main.dart", "web/index.html", "pubspec.lock",
                     "test/scripts/tool_test.dart", "test/unknown_test.py",
                     "test/scripts/test_notion_other.py"]:
            with self.subTest(path=path):
                self.assertTrue(classify([*NOTION_AUDIT_TESTS, path])["flutter"])
        self.assertTrue(classify([*NOTION_AUDIT_TESTS, "lib/main.dart"])["web"])
        self.assertTrue(all(classify(list(NOTION_AUDIT_TESTS), force_all=True).values()))

    def test_unknown_python_tests_remain_conservative(self) -> None:
        self.assertTrue(classify(["test/scripts/new_tool_test.py"])["flutter"])

    def test_manual_gate_still_includes_all_toolchains(self) -> None:
        self.assertTrue(all(classify(list(SKILL_CONTRACT_TESTS), force_all=True).values()))

    def test_force_all_enables_every_group(self) -> None:
        self.assertTrue(all(classify([], force_all=True).values()))

    def test_web_seo_assets_scope_matches_only_font_seo_ogp_inputs(self) -> None:
        for path in (
            "web/index.html",
            "web/seo/public-routes.json",
            "assets/legal/privacy_policy.md",
            "assets/landing_journey/03-prioritized.webp",
            "scripts/optimize_web_fonts.py",
            "scripts/prerender_seo_routes.py",
            "scripts/generate_sitemap.py",
            "scripts/generate_ogp_cards.mjs",
            "scripts/ogp_cards.json",
            "test/scripts/test_optimize_web_fonts.py",
            "test/scripts/test_prerender_seo_routes.py",
            "test/scripts/test_robots_sitemap_contract.py",
            "test/web/seo_shell_handoff.test.cjs",
            "test/web/generate_ogp_cards.test.mjs",
            "tools/web_clipper/popup.js",
            "tools/web_clipper/lib/clip_formatter.mjs",
            "tools/web_clipper/test/clipper.test.mjs",
            ".github/workflows/ci.yml",
            "scripts/classify_ci_changes.py",
            "scripts/classify_ci_changes_test.py",
        ):
            with self.subTest(included=path):
                self.assertTrue(classify([path])["web_seo_assets"])

        clipper_result = classify(["tools/web_clipper/lib/clip_formatter.mjs"])
        self.assertTrue(clipper_result["web_seo_assets"])
        self.assertFalse(clipper_result["flutter"])
        self.assertFalse(clipper_result["web"])
        self.assertFalse(clipper_result["deployable"])

        for path in (
            "lib/pages/reading_page.dart",
            "supabase/functions/ai-hub/index.ts",
            "supabase/migrations/20261101000000_test.sql",
            "docs/README.md",
            "assets/data/tiger_remediation_status.json",
            "tools/web_clipper_other/helper.js",
            ".github/workflows/dependency-license-audit.yml",
        ):
            with self.subTest(excluded=path):
                self.assertFalse(classify([path])["web_seo_assets"])

    def test_web_seo_assets_covers_every_test_in_ci_step(self) -> None:
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/ci.yml").read_text(encoding="utf-8")
        marker = "      - name: Verify web font subsetting and SEO shell handoff tests\n"
        self.assertIn(marker, workflow)
        step_block = workflow.split(marker, 1)[1].split("\n      - name: ", 1)[0]
        self.assertIn(
            "if: steps.changes.outputs.web_seo_assets == 'true'",
            step_block,
        )

        invoked_tests: list[str] = []
        for directory, pattern in re.findall(
            r"-s\s+(\S+)\s+-p\s+['\"]([^'\"]+)['\"]",
            step_block,
        ):
            invoked_tests.append(f"{directory.rstrip('/')}/{pattern}")
        for node_test in re.findall(r"node\s+--test\s+(\S+)", step_block):
            invoked_tests.append(node_test.strip("'\""))

        self.assertGreaterEqual(
            len(invoked_tests),
            5,
            f"Expected >= 5 tests inside web_seo_assets step, got: {invoked_tests}",
        )
        for test_path in invoked_tests:
            with self.subTest(ci_step_test=test_path):
                self.assertTrue(
                    classify([test_path])["web_seo_assets"],
                    f"{test_path} is run under web_seo_assets in ci.yml but not matched by classify_ci_changes.py",
                )

    def test_high_risk_review_deps_covers_ci_lock_requirement_file(self) -> None:
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/ci.yml").read_text(encoding="utf-8")
        marker = "      - name: Verify high-risk security review dependency lock\n"
        self.assertIn(marker, workflow)
        step_block = workflow.split(marker, 1)[1].split("\n      - name: ", 1)[0]
        self.assertIn(
            "if: steps.changes.outputs.high_risk_review_deps == 'true'",
            step_block,
        )
        req_files = re.findall(r"-r\s+(\S+)", step_block)
        self.assertGreaterEqual(len(req_files), 1)
        for req_path in req_files:
            with self.subTest(requirement_file=req_path):
                self.assertTrue(classify([req_path])["high_risk_review_deps"])

    def test_high_risk_review_deps_scope_matches_only_lock_and_review_inputs(
        self,
    ) -> None:
        for path in (
            "scripts/requirements-high-risk-security-review.txt",
            "scripts/run_dual_security_review.py",
            "scripts/test_run_dual_security_review.py",
            ".github/workflows/high-risk-dual-security-review.yml",
            ".github/workflows/ci.yml",
            "scripts/classify_ci_changes.py",
            "scripts/classify_ci_changes_test.py",
        ):
            with self.subTest(included=path):
                self.assertTrue(classify([path])["high_risk_review_deps"])

        for path in (
            "lib/pages/reading_page.dart",
            "web/index.html",
            "docs/README.md",
            "supabase/functions/ai-hub/index.ts",
        ):
            with self.subTest(excluded=path):
                self.assertFalse(classify([path])["high_risk_review_deps"])


if __name__ == "__main__":
    unittest.main()
