#!/usr/bin/env python3
"""Validates worn/starter Base.* item IDs against installed PZ vanilla scripts."""

from __future__ import annotations

import os
import pathlib
import re
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
WORKSHOP_ROOT = REPO_ROOT.parent

_MODULE_RE = re.compile(r"^\s*module\s+([A-Za-z0-9_]+)", re.M)
_ITEM_RE = re.compile(r"^\s*item\s+([A-Za-z0-9_]+)\s*\{", re.M)
_BASE_REF_RE = re.compile(r'"(Base\.[A-Za-z0-9_]+)"')
_WORN_KEYWORDS = (
    "Tshirt", "Shirt", "Hoodie", "Jacket", "Pants", "Trousers", "Shoes",
    "Boots", "Hat_", "Glasses", "Dress_", "Skirt", "Bag_", "Vest_", "Shorts",
    "Socks", "Gloves", "Scarf", "Boilersuit", "Dungarees", "Poncho",
)


def _find_pz_scripts_dir() -> pathlib.Path | None:
    env_override = os.environ.get("PZ_SCRIPTS_DIR")
    if env_override:
        candidate = pathlib.Path(env_override)
        return candidate if candidate.is_dir() else None
    candidates = [
        pathlib.Path.home() / ".steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid/media/scripts",
        pathlib.Path.home() / ".local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid/media/scripts",
    ]
    for candidate in candidates:
        if candidate.is_dir():
            return candidate
    return None


def _load_vanilla_item_ids(scripts_dir: pathlib.Path) -> set[str]:
    valid: set[str] = set()
    for path in scripts_dir.rglob("*.txt"):
        text = path.read_text(encoding="utf-8", errors="ignore")
        mod_match = _MODULE_RE.search(text)
        module = mod_match.group(1) if mod_match else "Base"
        for match in _ITEM_RE.finditer(text):
            item_name = match.group(1)
            valid.add(f"{module}.{item_name}")
            valid.add(f"Base.{item_name}")
    return valid


def _scan_missing(paths: list[pathlib.Path], valid: set[str], worn_only: bool) -> list[str]:
    missing: list[str] = []
    for target in paths:
        if not target.exists():
            continue
        files = sorted(target.rglob("*.lua")) if target.is_dir() else [target]
        for path in files:
            for line_no, line in enumerate(
                path.read_text(encoding="utf-8", errors="ignore").splitlines(), start=1
            ):
                if line.lstrip().startswith("--"):
                    continue
                for match in _BASE_REF_RE.finditer(line):
                    full_type = match.group(1)
                    if worn_only and not any(k in full_type for k in _WORN_KEYWORDS):
                        continue
                    if full_type not in valid:
                        missing.append(f"{path}:{line_no} -> {full_type}")
    return missing


class WornItemIdValidationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        scripts_dir = _find_pz_scripts_dir()
        if scripts_dir is None:
            raise unittest.SkipTest("PZ vanilla media/scripts directory not found; set PZ_SCRIPTS_DIR")
        cls.valid_ids = _load_vanilla_item_ids(scripts_dir)
        cls.assert_min_items = len(cls.valid_ids) > 1000
        if not cls.assert_min_items:
            raise AssertionError(f"Expected >1000 vanilla item IDs, got {len(cls.valid_ids)}")

    def test_core_archetypes_and_starters_reference_valid_vanilla_items(self) -> None:
        targets = [
            REPO_ROOT / "Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Archetypes",
            REPO_ROOT / "Contents/mods/PsychopatzCore/42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzActorFactory.lua",
            REPO_ROOT / "Contents/mods/PsychopatzCore/42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzActorInventory.lua",
        ]
        missing = _scan_missing(targets, self.valid_ids, worn_only=False)
        self.assertEqual(missing, [], "Invalid Core archetype/starter item IDs:\n" + "\n".join(missing))

    def test_sibling_mod_definitions_reference_valid_worn_items(self) -> None:
        targets = [
            REPO_ROOT / "Contents/mods",
            WORKSHOP_ROOT / "ProjectHoomans/Contents/mods",
            WORKSHOP_ROOT / "DynamicTrading/Contents/mods",
        ]
        missing = _scan_missing(targets, self.valid_ids, worn_only=True)
        self.assertEqual(missing, [], "Invalid worn/bag item IDs across mods:\n" + "\n".join(missing))


if __name__ == "__main__":
    unittest.main()
