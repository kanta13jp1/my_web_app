#!/usr/bin/env python3
"""Static contract and scope classifier tests for .github/workflows/cloud-build.yml (Issue #6905).

The acceptance criterion of #6905 is that the build artifact can be
reproduced with GitHub Actions alone. This test pins the properties
that make .github/workflows/cloud-build.yml cloud-only, least-privilege,
and fail-closed on scope gating:

* it runs on a GitHub-hosted runner (never self-hosted / local),
* it installs Flutter and dependencies inside the workflow,
* it builds the Flutter Web artifact with `flutter build web`,
* it verifies the artifact and uploads it with failure on missing
  files and bounded retention,
* it needs no repository secrets and no local-machine paths,
* it never deploys (deployment stays in deploy-prod.yml),
* every checkout disables `persist-credentials`, and
* the fast `contract` job runs fail-fast via shallow sparse-checkout
  and skips the heavy build only for doc/contract-test-only PR diffs.
"""

from __future__ import annotations

import importlib.util
import pathlib
import re
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
WORKFLOW = ROOT / ".github" / "workflows" / "cloud-build.yml"
CLASSIFIER_PATH = ROOT / "scripts" / "classify_cloud_build_scope.py"


def _load_classifier():
    spec = importlib.util.spec_from_file_location(
        "classify_cloud_build_scope", CLASSIFIER_PATH
    )
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def _extract_indented_block(text: str, anchor: str) -> str:
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        if line.strip() == anchor:
            base_indent = len(line) - len(line.lstrip(" "))
            block = [line]
            for nxt in lines[idx + 1 :]:
                if nxt.strip() == "":
                    block.append(nxt)
                    continue
                indent = len(nxt) - len(nxt.lstrip(" "))
                if indent <= base_indent:
                    break
                block.append(nxt)
            return "\n".join(block)
    return ""


def _parse_sparse_entries(block: str) -> list[str]:
    sparse_block = _extract_indented_block(block, "sparse-checkout: |")
    return [
        line.strip()
        for line in sparse_block.splitlines()[1:]
        if line.strip() and not line.strip().startswith("#")
    ]


def _parse_pull_request_paths(text: str) -> list[str]:
    pr_block = _extract_indented_block(text, "pull_request:")
    paths_block = _extract_indented_block(pr_block, "paths:")
    entries: list[str] = []
    for line in paths_block.splitlines()[1:]:
        stripped = line.strip()
        if stripped.startswith("- "):
            entries.append(stripped[2:].strip().strip('"').strip("'"))
    return entries


class CloudBuildWorkflowTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.text = WORKFLOW.read_text(encoding="utf-8")

    def test_workflow_file_exists(self) -> None:
        self.assertTrue(WORKFLOW.is_file())

    def test_runs_on_github_hosted_runner_only(self) -> None:
        self.assertIn("runs-on: ubuntu-latest", self.text)
        self.assertNotIn("self-hosted", self.text)

    def test_no_local_machine_paths(self) -> None:
        self.assertNotIn("C:\\", self.text)
        self.assertNotIn("/Users/", self.text)
        self.assertNotIn("localhost", self.text)

    def test_no_secrets_required(self) -> None:
        self.assertNotIn("${{ secrets.", self.text)
        self.assertNotIn("secrets.SUPABASE", self.text)

    def test_read_only_token_permissions(self) -> None:
        self.assertIn("permissions: {}", self.text)
        self.assertIn("contents: read", self.text)
        self.assertNotIn("contents: write", self.text)
        self.assertNotRegex(self.text, r":\s*write\b")

    def test_flutter_is_installed_in_the_workflow(self) -> None:
        self.assertIn("./.github/actions/setup-flutter-sdk", self.text)
        self.assertIn("flutter pub get", self.text)

    def test_builds_web_artifact_in_the_cloud(self) -> None:
        self.assertIn("flutter build web --release", self.text)
        self.assertIn("--pwa-strategy=none", self.text)

    def test_artifact_is_verified_and_uploaded(self) -> None:
        for required in ("index.html", "main.dart.js"):
            self.assertIn(required, self.text)
        self.assertIn("SHA256SUMS.txt", self.text)
        self.assertIn("actions/upload-artifact@", self.text)
        self.assertIn("if-no-files-found: error", self.text)
        retention_matches = re.findall(r"retention-days:\s*(\d+)", self.text)
        self.assertTrue(retention_matches, "upload-artifact must declare retention-days")
        for raw_days in retention_matches:
            days = int(raw_days)
            self.assertGreaterEqual(days, 1)
            self.assertLessEqual(days, 14)

    def test_workflow_never_deploys(self) -> None:
        self.assertNotIn("firebase deploy", self.text)
        self.assertNotIn("firebase-tools", self.text)
        self.assertNotIn("deploy --only hosting", self.text)

    def test_manual_reproduction_entry_point_exists(self) -> None:
        self.assertIn("workflow_dispatch:", self.text)

    def test_all_checkouts_disable_persist_credentials(self) -> None:
        checkout_count = len(re.findall(r"uses:\s*actions/checkout@[0-9a-f]{40}", self.text))
        persist_false_count = len(re.findall(r"persist-credentials:\s*false", self.text))
        self.assertEqual(checkout_count, 2)
        self.assertEqual(persist_false_count, checkout_count)

    def test_contract_job_uses_shallow_sparse_checkout_and_runs_contract_first(self) -> None:
        contract_block = _extract_indented_block(self.text, "contract:")
        self.assertIn("fetch-depth: 2", contract_block)
        self.assertIn("sparse-checkout-cone-mode: false", contract_block)
        self.assertIn("python -B scripts/cloud_build_workflow_test.py", contract_block)
        self.assertIn("python -B scripts/classify_cloud_build_scope.py", contract_block)
        sparse_entries = set(_parse_sparse_entries(contract_block))
        expected = {
            "/.github/workflows/cloud-build.yml",
            "/scripts/classify_cloud_build_scope.py",
            "/scripts/cloud_build_workflow_test.py",
        }
        self.assertTrue(expected.issubset(sparse_entries), f"missing sparse entries: {expected - sparse_entries}")

    def test_pull_request_paths_cover_build_and_contract_dependencies(self) -> None:
        paths = set(_parse_pull_request_paths(self.text))
        required_paths = {
            ".github/workflows/cloud-build.yml",
            ".github/actions/setup-flutter-sdk/**",
            "scripts/classify_cloud_build_scope.py",
            "scripts/cloud_build_workflow_test.py",
            "docs/CLOUD_FIRST_BUILD.md",
            "pubspec.yaml",
            "pubspec.lock",
        }
        self.assertTrue(required_paths.issubset(paths), f"missing PR paths: {required_paths - paths}")

    def test_no_duplicate_flutter_version_step(self) -> None:
        # ./.github/actions/setup-flutter-sdk already invokes `flutter --version`.
        self.assertNotIn("run: flutter --version", self.text)

    def test_build_job_depends_on_contract_and_gates_on_run_build(self) -> None:
        build_block = _extract_indented_block(self.text, "cloud-build-web:")
        self.assertIn("needs: contract", build_block)
        self.assertIn("if: needs.contract.outputs.run_build == 'true'", build_block)
        self.assertNotIn("scripts/cloud_build_workflow_test.py", build_block)

    def test_scope_step_avoids_inline_github_expression_in_run_block(self) -> None:
        contract_block = _extract_indented_block(self.text, "contract:")
        run_section = contract_block.split("run: |", 1)[-1]
        self.assertNotIn("${{", run_section)


class CloudBuildScopeClassifierTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.classifier = _load_classifier()

    def test_workflow_dispatch_always_runs_build(self) -> None:
        decision = self.classifier.classify_scope(
            "workflow_dispatch", ["docs/CLOUD_FIRST_BUILD.md"]
        )
        self.assertTrue(decision.run_build)
        self.assertEqual(decision.reason, "non_pull_request_event")

    def test_non_pr_event_always_runs_build(self) -> None:
        decision = self.classifier.classify_scope("push", ["docs/CLOUD_FIRST_BUILD.md"])
        self.assertTrue(decision.run_build)

    def test_docs_only_pr_skips_build(self) -> None:
        decision = self.classifier.classify_scope(
            "pull_request", ["docs/CLOUD_FIRST_BUILD.md"]
        )
        self.assertFalse(decision.run_build)
        self.assertEqual(decision.reason, "docs_or_contract_test_only")

    def test_contract_test_only_pr_skips_build(self) -> None:
        decision = self.classifier.classify_scope(
            "pull_request", ["scripts/cloud_build_workflow_test.py"]
        )
        self.assertFalse(decision.run_build)

    def test_docs_and_contract_test_only_pr_skips_build(self) -> None:
        decision = self.classifier.classify_scope(
            "pull_request",
            ["docs/CLOUD_FIRST_BUILD.md", "scripts/cloud_build_workflow_test.py"],
        )
        self.assertFalse(decision.run_build)

    def test_workflow_or_action_or_classifier_changes_run_build(self) -> None:
        for path in (
            ".github/workflows/cloud-build.yml",
            ".github/actions/setup-flutter-sdk/action.yml",
            "scripts/classify_cloud_build_scope.py",
            "pubspec.yaml",
            "pubspec.lock",
            "lib/main.dart",
        ):
            with self.subTest(path=path):
                decision = self.classifier.classify_scope("pull_request", [path])
                self.assertTrue(decision.run_build)
                self.assertEqual(decision.reason, "build_inputs_changed")

    def test_mixed_doc_and_build_input_runs_build(self) -> None:
        decision = self.classifier.classify_scope(
            "pull_request",
            ["docs/CLOUD_FIRST_BUILD.md", "pubspec.lock"],
        )
        self.assertTrue(decision.run_build)

    def test_empty_or_unavailable_diff_fails_closed(self) -> None:
        self.assertTrue(self.classifier.classify_scope("pull_request", []).run_build)
        self.assertTrue(self.classifier.classify_scope("pull_request", None).run_build)

    def test_github_output_sanitizes_newlines(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out = pathlib.Path(td) / "github_output.txt"
            decision = self.classifier.ScopeDecision(
                run_build=False, reason="ok\ninjected=true\r\n"
            )
            self.classifier.write_github_output(out, decision)
            lines = out.read_text(encoding="utf-8").splitlines()
            self.assertEqual(lines, ["run_build=false", "reason=ok injected=true"])


if __name__ == "__main__":
    unittest.main()
