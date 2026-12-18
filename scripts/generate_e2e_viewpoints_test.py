#!/usr/bin/env python3
"""Unit and workflow-alignment contract tests for the E2E viewpoint generator."""

from __future__ import annotations

import fnmatch
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import generate_e2e_viewpoints as gen  # noqa: E402

# The changed-file list of merged PR #7030 (ai-hub config-driven model
# routing), captured via pull_request_read get_files. Used as the
# representative real-world fixture.
PR_7030_CHANGED_FILES = [
    "supabase/functions/ai-hub/index.ts",
    "supabase/functions/ai-hub/model_routing_config.ts",
    "supabase/functions/ai-hub/model_routing_config_test.ts",
]

STANDARD_LABELS = (
    "Happy path",
    "Error case 1",
    "Error case 2",
    "Permission/auth boundary",
)


class GenerateE2EViewpointsTest(unittest.TestCase):
    def read(self, relative: str) -> str:
        return (ROOT / relative).read_text(encoding="utf-8")

    def assert_standard_set(self, checklist: str) -> None:
        """Each generated area carries exactly the standard 4 viewpoints."""
        for label in STANDARD_LABELS:
            self.assertEqual(checklist.count(label), 1, label)
        self.assertEqual(checklist.count("- [ ]"), 4)
        # Every viewpoint is an input -> expected output pair.
        for line in checklist.splitlines():
            if line.startswith("- [ ]"):
                self.assertIn("Input:", line)
                self.assertIn("Expected output:", line)

    def test_ai_hub_fixture_from_pr_7030(self) -> None:
        checklist = gen.generate_checklist(PR_7030_CHANGED_FILES)
        self.assertIn(gen.MARKER, checklist)
        self.assertIn("### ai-hub Edge Function", checklist)
        self.assertIn("`supabase/functions/ai-hub/model_routing_config.ts`", checklist)
        self.assertIn("provider.chat", checklist)
        self.assertIn("HTTP 401", checklist)
        self.assert_standard_set(checklist)

    def test_growth_hub_fixture(self) -> None:
        checklist = gen.generate_checklist(
            ["supabase/functions/growth-hub/x_growth_data_report.ts"]
        )
        self.assertIn("### growth-hub Edge Function", checklist)
        self.assertIn("acquisition.get", checklist)
        self.assertIn("HTTP 401", checklist)
        self.assert_standard_set(checklist)

    def test_flutter_fixture_names_changed_page(self) -> None:
        checklist = gen.generate_checklist(
            ["lib/pages/asset_management_page.dart", "lib/services/asset_service.dart"]
        )
        self.assertIn("### Flutter app (lib/)", checklist)
        self.assertIn("`asset_management`", checklist)
        self.assert_standard_set(checklist)

    def test_generic_edge_function_fixture(self) -> None:
        checklist = gen.generate_checklist(
            ["supabase/functions/shop-checkout/index.ts"]
        )
        self.assertIn("### shop-checkout Edge Function", checklist)
        self.assertIn("/functions/v1/shop-checkout", checklist)
        self.assert_standard_set(checklist)

    def test_multiple_areas_each_get_the_standard_set(self) -> None:
        checklist = gen.generate_checklist(
            PR_7030_CHANGED_FILES + ["lib/pages/home_page.dart"]
        )
        self.assertIn("### ai-hub Edge Function", checklist)
        self.assertIn("### Flutter app (lib/)", checklist)
        self.assertEqual(checklist.count("- [ ]"), 8)

    def test_non_target_changes_generate_nothing(self) -> None:
        self.assertEqual(
            gen.generate_checklist(
                ["docs/README.md", "scripts/some_tool.py", ".github/workflows/ci.yml"]
            ),
            "",
        )
        self.assertEqual(gen.generate_checklist([]), "")

    def test_shared_edge_helpers_are_not_an_area(self) -> None:
        self.assertEqual(
            gen.generate_checklist(["supabase/functions/_shared/auth.ts"]),
            "",
        )

    def test_windows_and_dot_slash_paths_are_normalized(self) -> None:
        groups = gen.group_changed_files(
            [".\\supabase\\functions\\ai-hub\\index.ts", "./lib/main.dart"]
        )
        self.assertEqual(sorted(groups), ["ai-hub", "flutter"])

    def test_cli_writes_checklist_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            changed = Path(tmp) / "changed.txt"
            changed.write_text(
                "\n".join(PR_7030_CHANGED_FILES) + "\n", encoding="utf-8"
            )
            out = Path(tmp) / "checklist.md"
            rc = gen.main(
                ["--changed-files", str(changed), "--out", str(out)]
            )
            self.assertEqual(rc, 0)
            self.assertIn("### ai-hub Edge Function", out.read_text(encoding="utf-8"))

    def test_workflow_is_comment_only_and_uses_this_generator(self) -> None:
        workflow = self.read(".github/workflows/e2e-viewpoint-checklist.yml")
        self.assertIn("scripts/generate_e2e_viewpoints.py", workflow)
        self.assertIn("scripts/generate_e2e_viewpoints_test.py", workflow)
        self.assertIn(gen.MARKER, workflow)
        # Comment-only: the job must never fail the PR.
        self.assertIn("continue-on-error: true", workflow)
        self.assertIn("pull-requests: write", workflow)
        self.assertIn("issues: write", workflow)


    @staticmethod
    def _extract_pr_paths(workflow_text: str) -> list[str]:
        """Extract on.pull_request.paths entries using stdlib only."""
        lines = workflow_text.splitlines()
        in_pr = False
        in_paths = False
        paths_indent = -1
        items: list[str] = []
        for line in lines:
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            indent = len(line) - len(line.lstrip(" "))
            if indent == 2 and stripped == "pull_request:":
                in_pr = True
                in_paths = False
                continue
            if in_pr and indent <= 2 and stripped.endswith(":"):
                break
            if in_pr and stripped == "paths:":
                in_paths = True
                paths_indent = indent
                continue
            if in_paths:
                if indent <= paths_indent:
                    break
                if stripped.startswith("- "):
                    value = stripped[2:].strip().strip('"').strip("'")
                    items.append(value)
        return items

    @staticmethod
    def _matches_workflow_paths(path: str, patterns: list[str]) -> bool:
        """Evaluate GitHub Actions ordered include/exclude path globs."""
        normalized = gen.normalize_path(path)
        matched = False
        for pattern in patterns:
            negated = pattern.startswith("!")
            glob = pattern[1:] if negated else pattern
            if glob.endswith("/**"):
                prefix = glob[:-3]
                if "*" in prefix:
                    hit = fnmatch.fnmatchcase(normalized, f"{prefix}/*")
                else:
                    hit = normalized.startswith(f"{prefix}/")
            else:
                hit = fnmatch.fnmatchcase(normalized, glob)
            if hit:
                matched = not negated
        return matched

    def test_workflow_paths_align_with_generator_scope(self) -> None:
        workflow = self.read(".github/workflows/e2e-viewpoint-checklist.yml")
        paths = self._extract_pr_paths(workflow)
        flutter_glob = f"{gen.FLUTTER_PREFIX}**"
        edge_glob = f"{gen.EDGE_FUNCTION_PREFIX}**"
        helper_exclude = f"!{gen.EDGE_FUNCTION_PREFIX}_*/**"
        self.assertIn(flutter_glob, paths)
        self.assertIn(edge_glob, paths)
        self.assertIn(helper_exclude, paths)
        self.assertLess(
            paths.index(edge_glob),
            paths.index(helper_exclude),
            "helper exclusion must follow the broad edge function glob",
        )
        for self_file in (
            ".github/workflows/e2e-viewpoint-checklist.yml",
            "scripts/generate_e2e_viewpoints.py",
            "scripts/generate_e2e_viewpoints_test.py",
        ):
            self.assertIn(self_file, paths)
            self.assertTrue(self._matches_workflow_paths(self_file, paths))

        for target_path in (
            "lib/pages/asset_management_page.dart",
            "supabase/functions/ai-hub/index.ts",
            "supabase/functions/growth-hub/x_growth_data_report.ts",
            "supabase/functions/shop-checkout/index.ts",
        ):
            self.assertIsNotNone(gen.classify_file(target_path))
            self.assertTrue(
                self._matches_workflow_paths(target_path, paths),
                f"target path must trigger workflow: {target_path}",
            )

        for skipped_path in (
            "docs/README.md",
            "scripts/some_tool.py",
            ".github/workflows/ci.yml",
            "supabase/functions/_shared/auth.ts",
            "supabase/functions/_shared/nested/helper.ts",
        ):
            self.assertIsNone(gen.classify_file(skipped_path))
            self.assertFalse(
                self._matches_workflow_paths(skipped_path, paths),
                f"non-target path must skip workflow: {skipped_path}",
            )

    def test_workflow_uses_shallow_sparse_checkout_and_env_diff_refs(self) -> None:
        workflow = self.read(".github/workflows/e2e-viewpoint-checklist.yml")
        self.assertNotIn("fetch-depth: 0", workflow)
        self.assertIn("fetch-depth: 2", workflow)
        self.assertIn("persist-credentials: false", workflow)
        self.assertIn("sparse-checkout:", workflow)
        self.assertIn("sparse-checkout-cone-mode: false", workflow)
        for sparse_file in (
            ".github/workflows/e2e-viewpoint-checklist.yml",
            "scripts/generate_e2e_viewpoints.py",
            "scripts/generate_e2e_viewpoints_test.py",
        ):
            self.assertIn(f"            {sparse_file}", workflow)
        self.assertIn("git diff --no-renames --name-only HEAD^1 HEAD", workflow)
        self.assertNotIn(
            "${{ github.event.pull_request.base.sha }}...${{ github.event.pull_request.head.sha }}",
            workflow,
        )
        self.assertIn("PR_BASE_SHA: ${{ github.event.pull_request.base.sha }}", workflow)
        self.assertIn("PR_HEAD_SHA: ${{ github.event.pull_request.head.sha }}", workflow)

if __name__ == "__main__":
    unittest.main()
