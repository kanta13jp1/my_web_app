#!/usr/bin/env python3
"""Tests for mobile release readiness metadata & Android permission policy."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/check_mobile_release_readiness.py"
SPEC = importlib.util.spec_from_file_location("mobile_release_readiness", SCRIPT)
assert SPEC and SPEC.loader
mobile_release_readiness = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mobile_release_readiness)


def write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8", newline="\n")


class MobileReleaseReadinessTest(unittest.TestCase):
    def make_android_root(
        self,
        *,
        application_id: str = "jp.kanta13.jibun",
        permissions_xml: str = '<uses-permission android:name="android.permission.INTERNET" />',
    ) -> tempfile.TemporaryDirectory[str]:
        temp = tempfile.TemporaryDirectory()
        root = Path(temp.name)
        write(
            root / "android/app/build.gradle",
            "\n".join(
                (
                    "android {",
                    f'    namespace = "{application_id}"',
                    "    compileOptions {",
                    "        sourceCompatibility = JavaVersion.VERSION_17",
                    "        targetCompatibility = JavaVersion.VERSION_17",
                    "    }",
                    "    defaultConfig {",
                    f'        applicationId = "{application_id}"',
                    "    }",
                    "}",
                )
            ),
        )
        write(
            root / "android/app/src/main/AndroidManifest.xml",
            "\n".join(
                (
                    '<manifest xmlns:android="http://schemas.android.com/apk/res/android">',
                    f"    {permissions_xml}" if permissions_xml else "",
                    '    <application android:label="自分株式会社" />',
                    "</manifest>",
                )
            ),
        )
        pkg_dir = root / "android/app/src/main/kotlin" / Path(*application_id.split("."))
        write(pkg_dir / "MainActivity.kt", f"package {application_id}\nclass MainActivity\n")
        return temp

    def test_valid_phase0_manifest_passes(self) -> None:
        with self.make_android_root() as temp_dir:
            failures: list[str] = []
            mobile_release_readiness.check_android(failures, root=Path(temp_dir))
            self.assertEqual(failures, [])

    def test_missing_internet_permission_fails(self) -> None:
        with self.make_android_root(permissions_xml="") as temp_dir:
            failures: list[str] = []
            mobile_release_readiness.check_android(failures, root=Path(temp_dir))
            self.assertTrue(any("INTERNET" in item for item in failures), failures)

    def test_restricted_phase0_permissions_fail(self) -> None:
        perms = "\n    ".join(
            (
                '<uses-permission android:name="android.permission.INTERNET" />',
                '<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />',
                '<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />',
            )
        )
        with self.make_android_root(permissions_xml=perms) as temp_dir:
            failures: list[str] = []
            mobile_release_readiness.check_android(failures, root=Path(temp_dir))
            self.assertTrue(any("READ_MEDIA_IMAGES" in item for item in failures), failures)
            self.assertTrue(any("SCHEDULE_EXACT_ALARM" in item for item in failures), failures)

    def test_example_application_id_fails(self) -> None:
        with self.make_android_root(application_id="com.example.app") as temp_dir:
            failures: list[str] = []
            mobile_release_readiness.check_android(failures, root=Path(temp_dir))
            self.assertTrue(any("com.example" in item for item in failures), failures)


if __name__ == "__main__":
    unittest.main()
