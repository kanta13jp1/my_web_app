"""Unit tests for check_windows_distribution_readiness.py."""

from __future__ import annotations

import shutil
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_windows_distribution_readiness as readiness  # noqa: E402


class WindowsDistributionReadinessTests(unittest.TestCase):
    def _seed_valid_tree(self, root: Path) -> None:
        rel_files = (
            "windows/CMakeLists.txt",
            "lib/windows_companion_main.dart",
            "tools/windows-companion/SmartCleanup/Invoke-SmartCleanup.ps1",
            "tools/windows-companion/SmartCleanup/Invoke-ApprovedCleanup.ps1",
            "tools/windows-companion/msix/New-WindowsCompanionMsix.ps1",
            ".github/workflows/windows-companion-build.yml",
            "docs/WINDOWS_COMPANION_APP.md",
        )
        for rel in rel_files:
            dst = root / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPO_ROOT / rel, dst)

    def test_real_repo_passes_readiness_check(self) -> None:
        report = readiness.check_windows_distribution_readiness(REPO_ROOT)
        self.assertTrue(report["ok"], msg=f"Unexpected failures: {report['failures']}")
        self.assertEqual(report["binary_name"], "JibunSpreadsheet")
        self.assertEqual(report["expected_executable"], "JibunSpreadsheet.exe")

    def test_hardcoded_my_web_app_exe_regression_fails(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            self._seed_valid_tree(root)
            msix = root / "tools/windows-companion/msix/New-WindowsCompanionMsix.ps1"
            msix.write_text(
                'param([string]$ReleaseDir, [string]$OutputDir)\n'
                '<Application Id="JibunWindowsCompanion" Executable="my_web_app.exe" />\n',
                encoding="utf-8",
            )
            report = readiness.check_windows_distribution_readiness(root)
            self.assertFalse(report["ok"])
            self.assertTrue(any("hardcodes" in f for f in report["failures"]))

    def test_missing_cmake_binary_name_fails(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            self._seed_valid_tree(root)
            (root / "windows/CMakeLists.txt").write_text("cmake_minimum_required(VERSION 3.14)\n", encoding="utf-8")
            report = readiness.check_windows_distribution_readiness(root)
            self.assertFalse(report["ok"])
            self.assertTrue(any("BINARY_NAME" in f for f in report["failures"]))

    def test_missing_workflow_readiness_step_fails(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            self._seed_valid_tree(root)
            wf = root / ".github/workflows/windows-companion-build.yml"
            wf.write_text(
                wf.read_text(encoding="utf-8").replace("check_windows_distribution_readiness.py", "removed.py"),
                encoding="utf-8",
            )
            report = readiness.check_windows_distribution_readiness(root)
            self.assertFalse(report["ok"])
            self.assertTrue(any("check_windows_distribution_readiness.py" in f for f in report["failures"]))


if __name__ == "__main__":
    unittest.main()
