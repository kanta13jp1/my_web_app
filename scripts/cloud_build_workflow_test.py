#!/usr/bin/env python3
"""Static contract test for the cloud-only build workflow (Issue #6905).

The acceptance criterion of #6905 is that the build artifact can be
reproduced with GitHub Actions alone. This test pins the properties
that make .github/workflows/cloud-build.yml cloud-only:

* it runs on a GitHub-hosted runner (never self-hosted / local),
* it installs Flutter and dependencies inside the workflow,
* it builds the Flutter Web artifact with `flutter build web`,
* it verifies the artifact and uploads it with failure on missing
  files,
* it needs no repository secrets and no local-machine paths, and
* it never deploys (deployment stays in deploy-prod.yml).
"""

from __future__ import annotations

import pathlib
import unittest

WORKFLOW = (
    pathlib.Path(__file__).resolve().parent.parent
    / ".github"
    / "workflows"
    / "cloud-build.yml"
)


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

    def test_workflow_never_deploys(self) -> None:
        self.assertNotIn("firebase deploy", self.text)
        self.assertNotIn("firebase-tools", self.text)
        self.assertNotIn("deploy --only hosting", self.text)

    def test_manual_reproduction_entry_point_exists(self) -> None:
        self.assertIn("workflow_dispatch:", self.text)


if __name__ == "__main__":
    unittest.main()
