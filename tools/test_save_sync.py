#!/usr/bin/env python3
"""Unit checks for SaveSync slot names, recovery paths, and folder preference logic.

The Java and C# checks compile the real Android and Windows SaveSync sources against a fake Drive store. They are
skipped when javac (PATH or JAVA_HOME) or the .NET Framework csc.exe is not available.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ANDROID = REPO / "android" / "app" / "src" / "dev" / "sacredgold" / "android"
CHECKS = REPO / "tools" / "save_sync_check"

SLOT = re.compile(
    r"^(GAME[0-9]{2}\.PAK|HERO[0-9]{2}\.PAX|SAVE[0-9]{2}\.PAK|GAMEF[0-9]\.PAK)$",
    re.IGNORECASE,
)


def recovery_name(slot: str, digest: str) -> str:
    stem = slot.split(".", 1)[0]
    return f"{stem}-{digest[:16]}.bak"


def prefer_dir(candidate_dir: str, current_dir: str) -> bool:
    candidate_dir = candidate_dir.upper()
    current_dir = current_dir.upper()
    if candidate_dir == "SAVE" and current_dir != "SAVE":
        return True
    if candidate_dir != "SAVE" and current_dir == "SAVE":
        return False
    return True


def find_javac():
    found = shutil.which("javac")
    if found:
        return found
    home = os.environ.get("JAVA_HOME")
    if home:
        for name in ("javac", "javac.exe"):
            candidate = Path(home) / "bin" / name
            if candidate.is_file():
                return str(candidate)
    return None


def find_csc():
    windir = os.environ.get("WINDIR")
    if windir:
        candidate = Path(windir) / "Microsoft.NET" / "Framework64" / "v4.0.30319" / "csc.exe"
        if candidate.is_file():
            return str(candidate)
    return None


def run_checked(test, command):
    result = subprocess.run(command, capture_output=True, text=True)
    output = result.stdout + result.stderr
    test.assertEqual(result.returncode, 0, output)
    return output


class SaveSyncTests(unittest.TestCase):
    def test_slot_pattern(self):
        self.assertTrue(SLOT.match("GAME01.PAK"))
        self.assertTrue(SLOT.match("hero02.pax"))
        self.assertTrue(SLOT.match("SAVE02.PAK"))
        self.assertTrue(SLOT.match("GAMEF3.PAK"))
        self.assertFalse(SLOT.match("SETTINGS.CFG"))

    def test_slot_pattern_matches_sources(self):
        java = (ANDROID / "SaveSync.java").read_text(encoding="utf-8").replace("\\\\", "\\")
        csharp = (REPO / "windows" / "launcher" / "SaveSync.cs").read_text(encoding="utf-8")
        self.assertIn(SLOT.pattern, java)
        self.assertIn(SLOT.pattern, csharp)

    def test_recovery_name_short(self):
        name = recovery_name("GAME01.PAK", "a" * 64)
        self.assertEqual(name, "GAME01-" + "a" * 16 + ".bak")
        self.assertLess(len(name), 40)

    def test_prefer_save_folder(self):
        self.assertTrue(prefer_dir("SAVE", "mods"))
        self.assertFalse(prefer_dir("mods", "SAVE"))
        # `save` and `SAVE` case-fold to the same canonical folder name in sync code.
        self.assertTrue(prefer_dir("SAVE", "save"))


class AndroidSaveSyncSourceTests(unittest.TestCase):
    def test_real_android_save_sync(self):
        javac = find_javac()
        if not javac:
            self.skipTest("javac not found (PATH or JAVA_HOME)")
        java = str(Path(javac).with_name("java.exe" if javac.endswith(".exe") else "java"))
        with tempfile.TemporaryDirectory() as classes:
            run_checked(self, [javac, "-d", classes, str(ANDROID / "SaveSync.java"), str(ANDROID / "ProfileSave.java"),
                               str(CHECKS / "SaveSyncCheck.java")])
            output = run_checked(self, [java, "-cp", classes, "dev.sacredgold.android.SaveSyncCheck"])
        sys.stdout.write(output)
        self.assertNotIn("FAIL", output)


class WindowsSaveSyncSourceTests(unittest.TestCase):
    def test_real_windows_save_sync(self):
        csc = find_csc()
        if not csc:
            self.skipTest(".NET Framework csc.exe not found")
        with tempfile.TemporaryDirectory() as build:
            program = os.path.join(build, "SaveSyncCheck.exe")
            run_checked(self, [csc, "/nologo", "/langversion:5", "/target:exe", "/out:" + program,
                               str(REPO / "windows" / "launcher" / "SaveSync.cs"), str(CHECKS / "SaveSyncCheck.cs")])
            output = run_checked(self, [program])
        sys.stdout.write(output)
        self.assertNotIn("FAIL", output)


if __name__ == "__main__":
    unittest.main()
