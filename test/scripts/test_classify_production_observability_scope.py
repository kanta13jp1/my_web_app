#!/usr/bin/env python3
"""Unit, git integration, and workflow contract tests for observability scope."""

from __future__ import annotations

import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from scripts import classify_production_observability_scope as classifier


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


def _git(repo: Path, *args: str) -> None:
    proc = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(f"git {args} failed: {proc.stderr}")


class ClassifierUnitTest(unittest.TestCase):
    def test_non_pull_request_fails_closed_for_all_suites(self):
        decision = classifier.classify_paths("workflow_dispatch", None)
        self.assertTrue(decision.run_flutter)
        self.assertTrue(decision.run_deno)
        self.assertTrue(decision.run_python)
        self.assertEqual(decision.reason, "non_pr_fail_closed:workflow_dispatch")

    def test_missing_or_empty_diff_fails_closed(self):
        for changed in (None, []):
            decision = classifier.classify_paths("pull_request", changed)
            self.assertTrue(decision.run_flutter)
            self.assertTrue(decision.run_deno)
            self.assertTrue(decision.run_python)

    def test_workflow_or_classifier_change_runs_all_suites(self):
        for path in classifier.SELF_AND_WORKFLOW_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_flutter)
            self.assertTrue(decision.run_deno)
            self.assertTrue(decision.run_python)
            self.assertEqual(decision.reason, "self_or_workflow_changed")

    def test_unrelated_main_dart_route_change_skips_all_heavy_suites(self):
        diff_text = "\n".join(
            [
                "diff --git a/lib/main.dart b/lib/main.dart",
                "--- a/lib/main.dart",
                "+++ b/lib/main.dart",
                "@@ -1020,0 +1021,3 @@",
                "+    case '/hosikuzu-game':",
                "+      return MaterialPageRoute(",
                "+        builder: (_) => const HosikuzuGamePage(),",
            ]
        )
        decision = classifier.classify_paths(
            "pull_request", ["lib/main.dart"], main_dart_diff=diff_text
        )
        self.assertFalse(decision.run_flutter)
        self.assertFalse(decision.run_deno)
        self.assertFalse(decision.run_python)
        self.assertEqual(decision.reason, "unrelated_main_dart_only")

    def test_main_dart_trace_or_sentry_change_runs_flutter_only(self):
        samples = [
            "+  httpClient: SupabaseTracingHttpClient(),",
            "-  await Supabase.initialize(",
            "+import 'services/supabase_trace_context.dart';",
            "+  if (MyApp._sentryNavigatorObserver != null)",
            "+    case '/ai-observability':",
        ]
        for line in samples:
            diff_text = f"--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1 +1 @@\n{line}\n"
            decision = classifier.classify_paths(
                "pull_request", ["lib/main.dart"], main_dart_diff=diff_text
            )
            self.assertTrue(decision.run_flutter, f"Missed sample: {line}")
            self.assertFalse(decision.run_deno)
            self.assertFalse(decision.run_python)
            self.assertEqual(decision.reason, "matched_flutter")

    def test_main_dart_binary_or_missing_diff_fails_closed(self):
        missing = classifier.classify_paths(
            "pull_request", ["lib/main.dart"], main_dart_diff=None
        )
        self.assertTrue(missing.run_flutter and missing.run_deno and missing.run_python)

        binary = classifier.classify_paths(
            "pull_request",
            ["lib/main.dart"],
            main_dart_diff="Binary files a/lib/main.dart and b/lib/main.dart differ\n",
        )
        self.assertTrue(binary.run_flutter)

    def test_edge_function_ts_runs_deno_only_and_skips_flutter(self):
        decision = classifier.classify_paths(
            "pull_request",
            [
                "supabase/functions/local-election-intelligence/index.ts",
                "supabase/functions/local-election-intelligence/auth.ts",
            ],
        )
        self.assertFalse(decision.run_flutter)
        self.assertTrue(decision.run_deno)
        self.assertFalse(decision.run_python)
        self.assertEqual(decision.reason, "matched_deno")

    def test_python_monitor_change_runs_python_only(self):
        decision = classifier.classify_paths(
            "pull_request", ["scripts/production_observability_monitor.py"]
        )
        self.assertFalse(decision.run_flutter)
        self.assertFalse(decision.run_deno)
        self.assertTrue(decision.run_python)
        self.assertEqual(decision.reason, "matched_python")

    def test_direct_flutter_trace_change_runs_flutter_only(self):
        for path in classifier.FLUTTER_DIRECT_PATHS:
            decision = classifier.classify_paths("pull_request", [path])
            self.assertTrue(decision.run_flutter)
            self.assertFalse(decision.run_deno)
            self.assertFalse(decision.run_python)
            self.assertEqual(decision.reason, "matched_flutter")

    def test_combined_edge_and_python_change_runs_deno_and_python(self):
        decision = classifier.classify_paths(
            "pull_request",
            [
                "supabase/functions/_shared/trace_context.ts",
                "scripts/production_observability_monitor.py",
            ],
        )
        self.assertFalse(decision.run_flutter)
        self.assertTrue(decision.run_deno)
        self.assertTrue(decision.run_python)
        self.assertEqual(decision.reason, "matched_deno_python")

    def test_github_output_sanitizes_newlines(self):
        with tempfile.TemporaryDirectory() as tmp:
            out_file = Path(tmp) / "gh_output.txt"
            classifier.write_github_output(
                out_file,
                classifier.ScopeDecision(
                    run_flutter=False,
                    run_deno=True,
                    run_python=False,
                    reason="matched_deno\ninjected=1",
                ),
            )
            lines = out_file.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines), 4)
            self.assertEqual(lines[0], "run_flutter=false")
            self.assertEqual(lines[1], "run_deno=true")
            self.assertEqual(lines[2], "run_python=false")
            self.assertEqual(lines[3], "reason=matched_deno injected=1")


class ClassifierGitIntegrationTest(unittest.TestCase):
    def test_real_git_repo_unrelated_main_dart_and_trace_main_dart(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            _git(repo, "init")
            _git(repo, "config", "user.email", "ci-test@example.com")
            _git(repo, "config", "user.name", "CI Test")

            main_dart = repo / "lib" / "main.dart"
            main_dart.parent.mkdir(parents=True, exist_ok=True)
            main_dart.write_text(
                "import 'services/supabase_trace_context.dart';\nvoid main() {}\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "base")

            # Commit 1: unrelated route addition
            main_dart.write_text(
                "import 'services/supabase_trace_context.dart';\n"
                "void main() {}\n"
                "// route /hosikuzu-game\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "unrelated route")
            d1 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertFalse(d1.run_flutter)
            self.assertFalse(d1.run_deno)
            self.assertFalse(d1.run_python)
            self.assertEqual(d1.reason, "unrelated_main_dart_only")

            # Commit 2: SupabaseTracingHttpClient wiring edit
            main_dart.write_text(
                "import 'services/supabase_trace_context.dart';\n"
                "void main() { final c = SupabaseTracingHttpClient(); }\n"
                "// route /hosikuzu-game\n",
                encoding="utf-8",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "trace wiring")
            d2 = classifier.evaluate_repo_scope(repo, "pull_request")
            self.assertTrue(d2.run_flutter)
            self.assertFalse(d2.run_deno)
            self.assertFalse(d2.run_python)
            self.assertEqual(d2.reason, "matched_flutter")


class WorkflowContractTest(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_file = REPO_ROOT / classifier.WORKFLOW_PATH
        self.workflow_text = self.workflow_file.read_text(encoding="utf-8")

    def test_workflow_pull_request_paths_match_classifier_registry(self):
        paths = _extract_pull_request_paths(self.workflow_text)
        self.assertEqual(
            len(paths),
            len(set(paths)),
            "Duplicate entries detected in on.pull_request.paths",
        )
        self.assertEqual(
            set(paths),
            set(classifier.EXPECTED_PULL_REQUEST_PATHS),
            "Workflow on.pull_request.paths drifted from classifier registry",
        )

    def test_workflow_enforces_hardening_and_step_guards(self):
        # Every actions/checkout must disable persisted credentials
        checkout_count = len(re.findall(r"uses:\s*actions/checkout@", self.workflow_text))
        persist_false_count = len(
            re.findall(r"persist-credentials:\s*false", self.workflow_text)
        )
        self.assertGreaterEqual(checkout_count, 2)
        self.assertEqual(
            checkout_count,
            persist_false_count,
            "Every actions/checkout step must set persist-credentials: false",
        )
        self.assertIn("fetch-depth: 2", self.workflow_text)
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", self.workflow_text)
        self.assertIn("steps.scope.outputs.run_flutter == 'true'", self.workflow_text)
        self.assertIn("steps.scope.outputs.run_deno == 'true'", self.workflow_text)
        self.assertIn("steps.scope.outputs.run_python == 'true'", self.workflow_text)
        self.assertIn("environment:\n      name: observability-production", self.workflow_text)
        self.assertIn(
            "python test/scripts/test_classify_production_observability_scope.py",
            self.workflow_text,
        )


if __name__ == "__main__":
    unittest.main()
