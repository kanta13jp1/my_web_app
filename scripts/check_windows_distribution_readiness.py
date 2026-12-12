#!/usr/bin/env python3
"""Validate Windows companion distribution metadata and MSIX executable alignment."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

DEFAULT_ROOT = Path(__file__).resolve().parents[1]
MOJIBAKE_MARKERS = ("繧", "縺", "譁", "荳", "蜈", "逕", "", "\ufffd")
BINARY_NAME_RE = re.compile(r'set\(\s*BINARY_NAME\s+"([^"]+)"\s*\)')


def _read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def check_windows_distribution_readiness(root: Path = DEFAULT_ROOT) -> dict[str, Any]:
    """Return structured readiness report for Windows Companion distribution."""
    failures: list[str] = []
    checks: dict[str, Any] = {}

    cmake_path = root / "windows/CMakeLists.txt"
    binary_name = ""
    if not cmake_path.is_file():
        failures.append("windows/CMakeLists.txt is missing.")
    else:
        cmake_text = _read_text(cmake_path)
        m = BINARY_NAME_RE.search(cmake_text)
        if not m or not m.group(1).strip():
            failures.append("windows/CMakeLists.txt BINARY_NAME is missing or empty.")
        else:
            binary_name = m.group(1).strip()
    checks["binary_name"] = binary_name or None
    expected_exe = f"{binary_name}.exe" if binary_name else ""

    required_paths = (
        "lib/windows_companion_main.dart",
        "tools/windows-companion/SmartCleanup/Invoke-SmartCleanup.ps1",
        "tools/windows-companion/SmartCleanup/Invoke-ApprovedCleanup.ps1",
    )
    missing_paths = [rel for rel in required_paths if not (root / rel).is_file()]
    if missing_paths:
        failures.append(f"Required Windows companion files are missing: {', '.join(missing_paths)}")
    checks["required_files_present"] = len(missing_paths) == 0

    msix_script_path = root / "tools/windows-companion/msix/New-WindowsCompanionMsix.ps1"
    if not msix_script_path.is_file():
        failures.append("tools/windows-companion/msix/New-WindowsCompanionMsix.ps1 is missing.")
    else:
        msix_text = _read_text(msix_script_path)
        if 'Executable="my_web_app.exe"' in msix_text:
            failures.append(
                "New-WindowsCompanionMsix.ps1 still hardcodes Executable=\"my_web_app.exe\" in AppxManifest.xml."
            )
        if expected_exe and expected_exe not in msix_text and "$ExecutableName" not in msix_text:
            failures.append(
                f"New-WindowsCompanionMsix.ps1 must resolve {expected_exe} or accept -ExecutableName."
            )
        if expected_exe and expected_exe not in msix_text:
            failures.append(
                f"New-WindowsCompanionMsix.ps1 does not list CMake BINARY_NAME executable {expected_exe}."
            )
    checks["msix_script_aligned"] = len(failures) == 0

    workflow_path = root / ".github/workflows/windows-companion-build.yml"
    if not workflow_path.is_file():
        failures.append(".github/workflows/windows-companion-build.yml is missing.")
    else:
        wf_text = _read_text(workflow_path)
        for entry in (
            "check_windows_distribution_readiness.py",
            "New-WindowsCompanionMsix.ps1",
            "jibun-windows-companion.msix",
            "jibun-windows-companion.zip",
            "jibun-windows-companion.cer",
        ):
            if entry not in wf_text:
                failures.append(f"windows-companion-build.yml is missing expected entry: {entry}")

    doc_path = root / "docs/WINDOWS_COMPANION_APP.md"
    if not doc_path.is_file():
        failures.append("docs/WINDOWS_COMPANION_APP.md is missing.")
    else:
        doc_text = _read_text(doc_path)
        if any(marker in doc_text for marker in MOJIBAKE_MARKERS):
            failures.append("docs/WINDOWS_COMPANION_APP.md contains mojibake markers.")
        for entry in ("check_windows_distribution_readiness.py", "WinGet", "Microsoft Store"):
            if entry not in doc_text:
                failures.append(f"docs/WINDOWS_COMPANION_APP.md is missing guidance for: {entry}")

    return {
        "ok": len(failures) == 0,
        "binary_name": checks["binary_name"],
        "expected_executable": expected_exe or None,
        "failures": failures,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT, help="Repository root path")
    parser.add_argument("--json", action="store_true", help="Emit JSON report")
    args = parser.parse_args(argv)

    report = check_windows_distribution_readiness(args.root)
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    elif report["ok"]:
        print(f"Windows distribution readiness OK (expected_executable={report['expected_executable']})")
    else:
        for item in report["failures"]:
            print(f"FAIL: {item}", file=sys.stderr)
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
