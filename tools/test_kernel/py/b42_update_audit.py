#!/usr/bin/env python3
"""Compare committed Build 42 contract snapshot against live decompiled Java and scan 3-mod impact."""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

from .b42_contract_extractor import (
    DEFAULT_FAKES_PATH,
    DEFAULT_SNAPSHOT_PATH,
    extract_contract,
    write_contract_artifacts,
)
from .b42_signature_guard import DEFAULT_JAVA_ROOT

DEFAULT_PZ_JAVA_HARNESS = Path(
    os.environ.get(
        "PZ_JAVA_HARNESS_SCRIPT",
        "/home/psychopatz/Desktop/Projects/Zomboid-devSkills/.agents/skills/pz-java-harness/scripts/pz_java_harness.py",
    )
)


def _diff_set(old_items: list[str], new_items: list[str]) -> dict[str, list[str]]:
    old_set = set(old_items)
    new_set = set(new_items)
    return {
        "added": sorted(new_set - old_set),
        "removed": sorted(old_set - new_set),
    }


def diff_contracts(old: dict[str, Any], new: dict[str, Any]) -> dict[str, Any]:
    """Compute structured differences between two extracted B42 contracts."""
    exposed_diff = _diff_set(old.get("exposed_classes", []), new.get("exposed_classes", []))
    events_diff = _diff_set(old.get("events", []), new.get("events", []))
    packets_diff = _diff_set(old.get("network_packets", []), new.get("network_packets", []))

    old_globals = old.get("global_api", {})
    new_globals = new.get("global_api", {})
    globals_removed = sorted(set(old_globals) - set(new_globals))
    globals_added = sorted(set(new_globals) - set(old_globals))
    globals_arity_changed: dict[str, dict[str, list[int]]] = {}
    for name in sorted(set(old_globals) & set(new_globals)):
        if old_globals[name] != new_globals[name]:
            globals_arity_changed[name] = {"old": old_globals[name], "new": new_globals[name]}

    old_classes = old.get("class_methods", {})
    new_classes = new.get("class_methods", {})
    methods_removed: dict[str, list[str]] = {}
    methods_added: dict[str, list[str]] = {}
    for cls in sorted(set(old_classes) | set(new_classes)):
        rem = sorted(set(old_classes.get(cls, [])) - set(new_classes.get(cls, [])))
        add = sorted(set(new_classes.get(cls, [])) - set(old_classes.get(cls, [])))
        if rem:
            methods_removed[cls] = rem
        if add:
            methods_added[cls] = add

    block_changed = (
        old.get("global_mod_data_block_size") != new.get("global_mod_data_block_size")
    )

    return {
        "steam_build_changed": old.get("steam_build_id") != new.get("steam_build_id"),
        "old_steam_build_id": old.get("steam_build_id"),
        "new_steam_build_id": new.get("steam_build_id"),
        "exposed_classes": exposed_diff,
        "events": events_diff,
        "network_packets": packets_diff,
        "global_api": {
            "added": globals_added,
            "removed": globals_removed,
            "arity_changed": globals_arity_changed,
        },
        "class_methods": {
            "added": methods_added,
            "removed": methods_removed,
        },
        "global_mod_data_block_size": {
            "changed": block_changed,
            "old": old.get("global_mod_data_block_size"),
            "new": new.get("global_mod_data_block_size"),
        },
    }


def _collect_mod_lua_files(workshop_root: Path, fakes_path: Path) -> list[Path]:
    files: list[Path] = []
    for repo_name in ("psychopatzCore", "DynamicTrading", "ProjectHoomans"):
        mods_dir = workshop_root / repo_name / "Contents/mods"
        if mods_dir.is_dir():
            files.extend(sorted(mods_dir.rglob("*.lua")))
    if fakes_path.is_file():
        files.append(fakes_path)
    return files


def scan_impact(
    diff: dict[str, Any],
    workshop_root: Path,
    fakes_path: Path = DEFAULT_FAKES_PATH,
) -> dict[str, list[dict[str, Any]]]:
    """Cross-reference removed or arity-changed B42 symbols against 3-mod Lua + fakes."""
    candidates: list[tuple[str, str, str]] = []
    for cls in diff["exposed_classes"]["removed"]:
        candidates.append(("exposed_class_removed", cls, f"instanceof/exposure removed: {cls}"))
    for ev in diff["events"]["removed"]:
        candidates.append(("event_removed", ev, f"Events.{ev} removed"))
    for fn in diff["global_api"]["removed"]:
        candidates.append(("global_removed", fn, f"Global API {fn}() removed"))
    for fn, ar in diff["global_api"]["arity_changed"].items():
        candidates.append(("global_arity_changed", fn, f"Global API {fn}() arity {ar['old']} -> {ar['new']}"))
    for cls, methods in diff["class_methods"]["removed"].items():
        for m in methods:
            candidates.append(("method_removed", m, f"{cls}#{m}() removed"))

    if not candidates:
        return {"breaking": [], "info": []}

    symbol_patterns = {sym: re.compile(rf"\b{re.escape(sym)}\b") for _, sym, _ in candidates}
    hits_by_symbol: dict[str, list[str]] = {sym: [] for _, sym, _ in candidates}

    lua_files = _collect_mod_lua_files(workshop_root, fakes_path)
    for fp in lua_files:
        text = fp.read_text(encoding="utf-8", errors="ignore")
        rel = str(fp.relative_to(workshop_root)) if workshop_root in fp.parents else str(fp)
        for sym, pat in symbol_patterns.items():
            if len(hits_by_symbol[sym]) < 5 and pat.search(text):
                hits_by_symbol[sym].append(rel)

    breaking: list[dict[str, Any]] = []
    info: list[dict[str, Any]] = []
    for kind, sym, message in candidates:
        refs = hits_by_symbol.get(sym, [])
        entry = {"kind": kind, "symbol": sym, "message": message, "files": refs}
        if refs:
            breaking.append(entry)
        else:
            info.append(entry)
    return {"breaking": breaking, "info": info}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh", action="store_true", help="Run pz_java_harness.py decompile first")
    parser.add_argument("--write-snapshot", action="store_true", help="Update snapshot JSON and Lua exposed table")
    parser.add_argument("--json", action="store_true", help="Emit JSON output")
    parser.add_argument("--java-root", type=Path, default=DEFAULT_JAVA_ROOT)
    parser.add_argument("--snapshot", type=Path, default=DEFAULT_SNAPSHOT_PATH)
    args = parser.parse_args(argv)

    core_repo = Path(__file__).resolve().parents[3]
    workshop_root = core_repo.parent
    fakes_path = core_repo / "tools/test_kernel/lua/pz_boundary_fakes.lua"

    if args.refresh:
        if not DEFAULT_PZ_JAVA_HARNESS.is_file():
            print(f"pz_java_harness.py not found: {DEFAULT_PZ_JAVA_HARNESS}", file=sys.stderr)
            return 2
        proc = subprocess.run([sys.executable, str(DEFAULT_PZ_JAVA_HARNESS), "decompile"], check=False)
        if proc.returncode != 0:
            return proc.returncode

    if not args.java_root.is_dir():
        print(f"Decompiled Java root not found: {args.java_root}", file=sys.stderr)
        return 2

    live = extract_contract(java_root=args.java_root, fakes_path=fakes_path)
    if args.snapshot.is_file():
        old = json.loads(args.snapshot.read_text(encoding="utf-8"))
    else:
        old = {
            "steam_build_id": None,
            "exposed_classes": [],
            "events": [],
            "network_packets": [],
            "global_api": {},
            "class_methods": {},
            "global_mod_data_block_size": None,
        }

    diff = diff_contracts(old, live)
    impact = scan_impact(diff, workshop_root=workshop_root, fakes_path=fakes_path)

    if args.write_snapshot:
        write_contract_artifacts(core_repo, java_root=args.java_root)

    if args.json:
        print(json.dumps({"diff": diff, "impact": impact}, indent=2))
    else:
        breaking = impact["breaking"]
        info = impact["info"]
        print(
            f"[b42_update_audit] build={live.get('steam_build_id')} "
            f"breaking={len(breaking)} info={len(info)} "
            f"events(+{len(diff['events']['added'])}/-{len(diff['events']['removed'])}) "
            f"exposed(+{len(diff['exposed_classes']['added'])}/-{len(diff['exposed_classes']['removed'])}) "
            f"globals(+{len(diff['global_api']['added'])}/-{len(diff['global_api']['removed'])}/~{len(diff['global_api']['arity_changed'])})"
        )
        for item in breaking[:30]:
            print(f"  [BREAKING] {item['message']} -> {', '.join(item['files'])}")
        for item in info[:15]:
            print(f"  [INFO] {item['message']}")

    return 1 if impact["breaking"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
