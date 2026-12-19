#!/usr/bin/env python3
"""Unit, git-diff integration, and workflow-alignment contract tests for classify_evernote_migration_scope.py."""

from __future__ import annotations

from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
WORKFLOW_PATH = REPO_ROOT / ".github/workflows/evernote-migration-cloud-check.yml"
sys.path.insert(0, str(Path(__file__).resolve().parent))

import classify_evernote_migration_scope as classifier  # noqa: E402


def _extract_event_paths(workflow_text: str, event_name: str) -> list[str]:
    lines = workflow_text.splitlines()
    in_event = False
    in_paths = False
    extracted: list[str] = []
    event_re = re.compile(rf"^\s{{2}}{re.escape(event_name)}:\s*$")
    for line in lines:
        if event_re.match(line):
            in_event = True
            in_paths = False
            continue
        if in_event and re.match(r"^\s{2}[a-zA-Z0-9_-]+:", line):
            break
        if in_event and re.match(r"^\s{4}paths:\s*$", line):
            in_paths = True
            continue
        if in_paths:
            match = re.match(r"^\s{6}-\s+['\"]?([^'\"]+)['\"]?\s*$", line)
            if match:
                extracted.append(match.group(1))
            elif line.strip() and not line.lstrip().startswith("#"):
                break
    return extracted


def _extract_job_block(workflow_text: str, job_name: str) -> str:
    pattern = re.compile(
        rf"(?ms)^  {re.escape(job_name)}:\n.*?(?=^  [a-zA-Z0-9_-]+:\n|\Z)"
    )
    match = pattern.search(workflow_text)
    if match is None:
        raise AssertionError(f"Job '{job_name}' not found in {WORKFLOW_PATH}")
    return match.group(0)


def _git(repo: Path, *args: str) -> None:
    proc = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(
            f"git {' '.join(args)} failed ({proc.returncode}): {proc.stderr}"
        )


class ClassifyEvernoteScopeUnitTest(unittest.TestCase):
    def test_unrelated_main_dart_and_route_names_skip_both_jobs(self) -> None:
        diff_main = (
            "@@ -10,0 +11,3 @@\n"
            "+case '/daily-number':\n"
            "+  return MaterialPageRoute(builder: (_) => const DailyNumberPage());\n"
        )
        diff_routes = (
            "@@ -50,0 +51,2 @@\n"
            "+'/daily-number',\n"
            "+'/ai-university',\n"
        )
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=[
                "lib/main.dart",
                "test/routes/app_route_names.dart",
                "lib/pages/daily_number_page.dart",
            ],
            shared_file_diffs={
                "lib/main.dart": diff_main,
                "test/routes/app_route_names.dart": diff_routes,
            },
        )
        self.assertFalse(decision.run_validate)
        self.assertFalse(decision.run_db_contract)
        self.assertEqual(decision.reason, "skipped_unrelated_shared_files")

    def test_unrelated_release_or_medical_notes_route_skips_both_jobs(self) -> None:
        diff_routes = (
            "@@ -230,0 +231,2 @@\n"
            "+'/medical-notes',\n"
            "+'/release-notes',\n"
        )
        decision = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["test/routes/app_route_names.dart"],
            shared_file_diffs={"test/routes/app_route_names.dart": diff_routes},
        )
        self.assertFalse(decision.run_validate)
        self.assertFalse(decision.run_db_contract)

    def test_main_dart_evernote_or_notes_route_edit_runs_validate_only(self) -> None:
        for snippet in (
            "+case '/vs-evernote':\n",
            "+case '/import':\n",
            "+case '/notes':\n",
            "+case '/notes-library':\n",
            "+case '/note-tags':\n",
            "+case '/space-sharing':\n",
            "+case '/spreadsheet-database':\n",
            "+import 'package:my_web_app/pages/note_editor_page.dart';\n",
            "+import 'package:my_web_app/utils/note_route_parameters.dart';\n",
        ):
            with self.subTest(snippet=snippet.strip()):
                decision = classifier.classify_scope(
                    event_name="pull_request",
                    changed_files=["lib/main.dart"],
                    shared_file_diffs={"lib/main.dart": f"@@ -1,0 +1,1 @@\n{snippet}"},
                )
                self.assertTrue(decision.run_validate)
                self.assertFalse(decision.run_db_contract)
                self.assertEqual(decision.reason, "matched_validate_only")

    def test_direct_dart_and_newly_covered_note_tag_files_run_validate_only(self) -> None:
        for path in (
            "lib/pages/note_tags_page.dart",
            "lib/services/note_tag_hierarchy_service.dart",
            "test/pages/note_tags_page_test.dart",
            "test/services/note_tag_hierarchy_service_test.dart",
            "lib/services/evernote_migration_commit_service.dart",
            "lib/enex_parser.dart",
            "test/unit/custom_enex_test.dart",
            "pubspec.lock",
            "tmp/sample.enex",
        ):
            with self.subTest(path=path):
                decision = classifier.classify_scope(
                    event_name="pull_request",
                    changed_files=[path],
                )
                self.assertTrue(decision.run_validate)
                self.assertFalse(decision.run_db_contract)
                self.assertEqual(decision.reason, "matched_validate_only")

    def test_sql_migrations_and_contracts_run_db_contract_only(self) -> None:
        for path in (
            "supabase/migrations/20260831005351_add_evernote_note_collections.sql",
            "supabase/migrations/20260831023000_add_note_task_assignees.sql",
            "supabase/migrations/20260831031500_add_note_feature_notifications.sql",
            "supabase/tests/evernote_note_collections_contract.sql",
        ):
            with self.subTest(path=path):
                decision = classifier.classify_scope(
                    event_name="pull_request",
                    changed_files=[path],
                )
                self.assertFalse(decision.run_validate)
                self.assertTrue(decision.run_db_contract)
                self.assertEqual(decision.reason, "matched_db_contract_only")

    def test_workflow_or_classifier_or_mixed_edits_run_both_jobs(self) -> None:
        for paths in (
            [".github/workflows/evernote-migration-cloud-check.yml"],
            ["scripts/classify_evernote_migration_scope.py"],
            ["scripts/classify_evernote_migration_scope_test.py"],
            [
                "lib/pages/note_tags_page.dart",
                "supabase/tests/evernote_nested_tags_contract.sql",
            ],
        ):
            with self.subTest(paths=paths):
                decision = classifier.classify_scope(
                    event_name="pull_request",
                    changed_files=paths,
                )
                self.assertTrue(decision.run_validate)
                self.assertTrue(decision.run_db_contract)
                self.assertEqual(decision.reason, "matched_validate_and_db_contract")

    def test_fail_closed_on_non_pr_empty_missing_diff_or_binary_diff(self) -> None:
        for event_name in ("workflow_dispatch", "push", ""):
            with self.subTest(event_name=event_name):
                decision = classifier.classify_scope(
                    event_name=event_name,
                    changed_files=["lib/main.dart"],
                    shared_file_diffs={"lib/main.dart": "+unrelated"},
                )
                self.assertTrue(decision.run_validate)
                self.assertTrue(decision.run_db_contract)

        for changed in (None, []):
            decision = classifier.classify_scope(
                event_name="pull_request",
                changed_files=changed,
            )
            self.assertTrue(decision.run_validate)
            self.assertTrue(decision.run_db_contract)

        missing_diff = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["lib/main.dart"],
            shared_file_diffs={"lib/main.dart": None},
        )
        self.assertTrue(missing_diff.run_validate)
        self.assertFalse(missing_diff.run_db_contract)

        binary_diff = classifier.classify_scope(
            event_name="pull_request",
            changed_files=["lib/main.dart"],
            shared_file_diffs={
                "lib/main.dart": "Binary files a/lib/main.dart and b/lib/main.dart differ"
            },
        )
        self.assertTrue(binary_diff.run_validate)
        self.assertFalse(binary_diff.run_db_contract)

    def test_output_sanitization_strips_newlines(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            out_path = Path(tmpdir) / "github_output.txt"
            decision = classifier.ScopeDecision(
                run_validate=False,
                run_db_contract=True,
                reason="line1\r\nline2",
            )
            classifier.write_github_output(out_path, decision)
            lines = out_path.read_text(encoding="utf-8").splitlines()
            self.assertEqual(
                lines,
                [
                    "run_validate=false",
                    "run_db_contract=true",
                    "reason=line1  line2",
                ],
            )


class ClassifyEvernoteScopeGitIntegrationTest(unittest.TestCase):
    def _init_repo(self, root: Path) -> None:
        _git(root, "init")
        _git(root, "config", "user.email", "ci-test@example.com")
        _git(root, "config", "user.name", "CI Test")
        main_dart = root / "lib/main.dart"
        main_dart.parent.mkdir(parents=True, exist_ok=True)
        main_dart.write_text(
            "void main() {\n"
            "  // case '/vs-evernote':\n"
            "  // case '/other':\n"
            "}\n",
            encoding="utf-8",
            newline="\n",
        )
        routes_dart = root / "test/routes/app_route_names.dart"
        routes_dart.parent.mkdir(parents=True, exist_ok=True)
        routes_dart.write_text(
            "const routes = <String>[\n"
            "  '/vs-evernote',\n"
            "  '/other',\n"
            "];\n",
            encoding="utf-8",
            newline="\n",
        )
        _git(root, "add", ".")
        _git(root, "commit", "-m", "base")

    def test_real_git_diff_skips_unrelated_routes_and_catches_evernote_and_sql(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = Path(tmpdir)
            self._init_repo(repo)

            # 1. Unrelated feature route edit -> skips both jobs
            (repo / "lib/main.dart").write_text(
                "void main() {\n"
                "  // case '/vs-evernote':\n"
                "  // case '/other':\n"
                "  // case '/ai-university-provider':\n"
                "}\n",
                encoding="utf-8",
                newline="\n",
            )
            (repo / "test/routes/app_route_names.dart").write_text(
                "const routes = <String>[\n"
                "  '/vs-evernote',\n"
                "  '/other',\n"
                "  '/ai-university-provider',\n"
                "];\n",
                encoding="utf-8",
                newline="\n",
            )
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "unrelated route")

            changed, diffs = classifier.collect_git_changes(repo)
            decision = classifier.classify_scope("pull_request", changed, diffs)
            self.assertFalse(decision.run_validate)
            self.assertFalse(decision.run_db_contract)

            # 2. Evernote route edit -> runs validate only
            (repo / "lib/main.dart").write_text(
                "void main() {\n"
                "  // case '/vs-evernote':\n"
                "  // case '/note-tags':\n"
                "  // case '/other':\n"
                "  // case '/ai-university-provider':\n"
                "}\n",
                encoding="utf-8",
                newline="\n",
            )
            _git(repo, "add", "lib/main.dart")
            _git(repo, "commit", "-m", "note tags route")

            changed2, diffs2 = classifier.collect_git_changes(repo)
            decision2 = classifier.classify_scope("pull_request", changed2, diffs2)
            self.assertTrue(decision2.run_validate)
            self.assertFalse(decision2.run_db_contract)

            # 3. SQL migration edit -> runs db_contract only
            sql_file = (
                repo
                / "supabase/migrations/20260831023000_add_note_task_assignees.sql"
            )
            sql_file.parent.mkdir(parents=True, exist_ok=True)
            sql_file.write_text("-- assignee migration\n", encoding="utf-8", newline="\n")
            _git(repo, "add", ".")
            _git(repo, "commit", "-m", "sql migration")

            changed3, diffs3 = classifier.collect_git_changes(repo)
            decision3 = classifier.classify_scope("pull_request", changed3, diffs3)
            self.assertFalse(decision3.run_validate)
            self.assertTrue(decision3.run_db_contract)

    def test_real_git_missing_parent_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = Path(tmpdir)
            self._init_repo(repo)
            changed, diffs = classifier.collect_git_changes(repo)
            self.assertIsNone(changed)
            decision = classifier.classify_scope("pull_request", changed, diffs)
            self.assertTrue(decision.run_validate)
            self.assertTrue(decision.run_db_contract)


class EvernoteWorkflowContractTest(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")

    def test_pr_and_push_paths_match_classifier_registry_without_duplicates(
        self,
    ) -> None:
        expected = set(classifier.WORKFLOW_TRIGGER_PATHS)
        for event_name in ("pull_request", "push"):
            with self.subTest(event_name=event_name):
                wf_paths = _extract_event_paths(self.workflow_text, event_name)
                self.assertEqual(
                    set(wf_paths),
                    expected,
                    f"on.{event_name}.paths must stay 1:1 aligned with classifier paths",
                )
                self.assertEqual(
                    len(wf_paths),
                    len(set(wf_paths)),
                    f"on.{event_name}.paths must not contain duplicates",
                )

    def test_every_scoped_dart_file_and_sql_file_is_covered_by_workflow_and_classifier(
        self,
    ) -> None:
        validate_block = _extract_job_block(self.workflow_text, "validate")
        db_block = _extract_job_block(self.workflow_text, "hierarchy-db-contract")

        dart_files = sorted(
            set(re.findall(r"(?:lib|test)/[A-Za-z0-9_./-]+\.dart", validate_block))
        )
        # Filter out optional smoke test only invoked on workflow_dispatch
        dart_files = [p for p in dart_files if p != "test/web_import_smoke_test.dart"]
        self.assertGreaterEqual(len(dart_files), 40)

        for path in dart_files:
            with self.subTest(dart_file=path):
                self.assertIn(
                    path,
                    classifier.WORKFLOW_TRIGGER_PATHS,
                    f"validate checks {path} but it is missing from WORKFLOW_TRIGGER_PATHS",
                )
                if path in classifier.SHARED_ROUTER_FILES:
                    decision = classifier.classify_scope(
                        "pull_request",
                        [path],
                        shared_file_diffs={path: "+case '/vs-evernote':\n"},
                    )
                else:
                    decision = classifier.classify_scope("pull_request", [path])
                self.assertTrue(
                    decision.run_validate,
                    f"classifier did not enable run_validate for {path}",
                )

        sql_files = sorted(
            set(
                re.findall(
                    r"supabase/(?:migrations|tests)/[A-Za-z0-9_./-]+\.sql",
                    db_block,
                )
            )
        )
        self.assertGreaterEqual(len(sql_files), 15)
        for sql_path in sql_files:
            with self.subTest(sql_file=sql_path):
                decision = classifier.classify_scope("pull_request", [sql_path])
                self.assertTrue(
                    decision.run_db_contract,
                    f"hierarchy-db-contract runs {sql_path} but classifier did not enable run_db_contract",
                )
                self.assertFalse(
                    decision.run_validate,
                    f"SQL-only edit {sql_path} should not unnecessarily enable run_validate",
                )
                # Ensure path matches either an exact trigger or one of the SQL globs
                covered = (
                    sql_path in classifier.WORKFLOW_TRIGGER_PATHS
                    or (
                        sql_path.startswith("supabase/migrations/")
                        and "evernote" in sql_path
                    )
                    or sql_path.startswith("supabase/tests/evernote_")
                )
                self.assertTrue(
                    covered,
                    f"hierarchy-db-contract runs {sql_path} but on.paths does not cover it",
                )

    def test_scope_job_wiring_hardening_and_archive_guard(self) -> None:
        scope_block = _extract_job_block(self.workflow_text, "scope")
        validate_block = _extract_job_block(self.workflow_text, "validate")
        db_block = _extract_job_block(self.workflow_text, "hierarchy-db-contract")

        self.assertIn("fetch-depth: 2", scope_block)
        self.assertIn("persist-credentials: false", scope_block)
        self.assertIn("persist-credentials: false", validate_block)
        self.assertIn("persist-credentials: false", db_block)
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", scope_block)
        self.assertIn("Reject personal Evernote archives in Git", scope_block)
        self.assertIn("scripts/classify_evernote_migration_scope_test.py", scope_block)
        self.assertIn("scripts/classify_evernote_migration_scope.py", scope_block)
        self.assertNotIn(
            '${{ github.event_name }}"',
            scope_block.split("Classify Evernote migration verification scope", 1)[-1],
        )

        self.assertIn("needs: scope", validate_block)
        self.assertIn(
            "if: needs.scope.outputs.run_validate == 'true'",
            validate_block,
        )
        self.assertIn("needs: scope", db_block)
        self.assertIn(
            "if: needs.scope.outputs.run_db_contract == 'true'",
            db_block,
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
