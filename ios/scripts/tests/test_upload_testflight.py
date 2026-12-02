"""Offline tests for ios/scripts/upload-testflight.sh.

Run from the repository root:
  python3 -m unittest discover -s ios/scripts/tests -v

A fake xcodebuild on PATH stands in for Xcode, so nothing is archived or uploaded.
"""

import os
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parents[1] / "upload-testflight.sh"

FAKE_XCODEBUILD = textwrap.dedent(
    """\
    #!/usr/bin/env bash
    # Creates the directories a real archive/export would, then exits with FAKE_EXIT_<action>.
    action="archive"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -derivedDataPath) mkdir -p "$2/Build"; shift ;;
            -archivePath) [[ "${action}" == "archive" ]] && mkdir -p "$2"; shift ;;
            -exportArchive) action="export" ;;
        esac
        shift
    done
    if [[ "$action" == "archive" ]]; then exit "${FAKE_EXIT_ARCHIVE:-0}"; fi
    exit "${FAKE_EXIT_EXPORT:-0}"
    """
)


class UploadTestflightDerivedDataTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        bin_dir = root / "bin"
        bin_dir.mkdir()
        fake = bin_dir / "xcodebuild"
        fake.write_text(FAKE_XCODEBUILD)
        fake.chmod(0o755)
        self.build_root = root / "testflight"
        self.env = {
            **os.environ,
            "PATH": f"{bin_dir}{os.pathsep}{os.environ['PATH']}",
            "TESTFLIGHT_BUILD_DIR": str(self.build_root),
            "BUILD_NUMBER": "20990101",
        }
        self.env.pop("DERIVED_DATA_PATH", None)
        self.env.pop("DRY_RUN", None)

    def run_script(self, **extra_env):
        return subprocess.run(
            ["bash", str(SCRIPT_PATH)],
            env={**self.env, **extra_env},
            capture_output=True,
            text=True,
        )

    def derived_data_dirs(self):
        return sorted(p.name for p in self.build_root.glob("DerivedData*"))

    def test_removes_default_derived_data_after_success(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.derived_data_dirs(), [])
        self.assertEqual(len(list(self.build_root.glob("Dutypark-*.xcarchive"))), 1)

    def test_removes_default_derived_data_when_upload_fails(self):
        result = self.run_script(FAKE_EXIT_EXPORT="70")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.derived_data_dirs(), [])
        self.assertEqual(len(list(self.build_root.glob("Dutypark-*.xcarchive"))), 1)

    def test_keeps_caller_provided_derived_data(self):
        custom = Path(self.tmp.name) / "custom-derived-data"
        result = self.run_script(DERIVED_DATA_PATH=str(custom))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(custom.is_dir())


if __name__ == "__main__":
    unittest.main()
