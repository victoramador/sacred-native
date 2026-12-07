#!/usr/bin/env python3
"""Unit checks for SaveSync slot names, recovery paths, and folder preference logic."""

import re
import unittest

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


class SaveSyncTests(unittest.TestCase):
    def test_slot_pattern(self):
        self.assertTrue(SLOT.match("GAME01.PAK"))
        self.assertTrue(SLOT.match("hero02.pax"))
        self.assertTrue(SLOT.match("SAVE02.PAK"))
        self.assertTrue(SLOT.match("GAMEF3.PAK"))
        self.assertFalse(SLOT.match("SETTINGS.CFG"))

    def test_recovery_name_short(self):
        name = recovery_name("GAME01.PAK", "a" * 64)
        self.assertEqual(name, "GAME01-" + "a" * 16 + ".bak")
        self.assertLess(len(name), 40)

    def test_prefer_save_folder(self):
        self.assertTrue(prefer_dir("SAVE", "mods"))
        self.assertFalse(prefer_dir("mods", "SAVE"))
        # `save` and `SAVE` case-fold to the same canonical folder name in sync code.
        self.assertTrue(prefer_dir("SAVE", "save"))


if __name__ == "__main__":
    unittest.main()