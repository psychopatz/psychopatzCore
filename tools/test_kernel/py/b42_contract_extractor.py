#!/usr/bin/env python3
"""Extract deterministic Build 42 Java engine contracts into JSON and Lua artifacts."""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from typing import Any

from .b42_signature_guard import DEFAULT_JAVA_ROOT, extract_java_methods, parse_annotated_factories

CORE_TEST_KERNEL_DIR = Path(__file__).resolve().parents[1]
DEFAULT_SNAPSHOT_PATH = CORE_TEST_KERNEL_DIR / "b42_contract_snapshot.json"
DEFAULT_EXPOSED_LUA_PATH = CORE_TEST_KERNEL_DIR / "lua/b42_exposed_classes.lua"
DEFAULT_FAKES_PATH = CORE_TEST_KERNEL_DIR / "lua/pz_boundary_fakes.lua"

SET_EXPOSED_RE = re.compile(r"\bsetExposed\s*\(\s*([A-Za-z0-9_$.]+)\.class\s*\)")
ADD_EVENT_RE = re.compile(r'\bAddEvent\s*\(\s*"([^"]+)"\s*\)')
LUA_METHOD_RE = re.compile(r"@LuaMethod\(([^)]*)\)")
NAME_ATTR_RE = re.compile(r'\bname\s*=\s*"([^"]+)"')
GLOBAL_ATTR_RE = re.compile(r"\bglobal\s*=\s*true\b")
BLOCK_SIZE_RE = re.compile(r"\bBLOCK_SIZE\s*=\s*(\d+)\s*;")

EXTRA_CONTRACT_CLASSES = (
    "network/GameServer.java",
    "network/GameClient.java",
    "network/packets/VariableSyncPacket.java",
    "network/packets/ObjectModDataPacket.java",
    "network/packets/SyncItemModDataPacket.java",
    "network/packets/service/GlobalModDataPacket.java",
    "world/moddata/GlobalModData.java",
)


def read_baseline_manifest(java_root: Path) -> dict[str, Any]:
    """Read ZomboidDecompiler baseline-manifest.json metadata if present."""
    candidates = (
        java_root.parent.parent / "baseline-manifest.json",
        java_root.parent / "baseline-manifest.json",
    )
    for cand in candidates:
        if cand.is_file():
            try:
                data = json.loads(cand.read_text(encoding="utf-8"))
                fp = data.get("game_fingerprint", {})
                artifacts = fp.get("artifacts") or []
                sha = artifacts[0].get("sha256") if artifacts else None
                return {
                    "steam_build_id": fp.get("steam_build_id"),
                    "jar_sha256": sha,
                    "decompiler_version": data.get("decompiler_version"),
                }
            except (OSError, ValueError, TypeError, IndexError):
                pass
    return {"steam_build_id": None, "jar_sha256": None, "decompiler_version": None}


def extract_exposed_classes(java_root: Path) -> list[str]:
    lua_manager = java_root / "Lua/LuaManager.java"
    if not lua_manager.is_file():
        return []
    text = lua_manager.read_text(encoding="utf-8", errors="ignore")
    classes: set[str] = set()
    for raw in SET_EXPOSED_RE.findall(text):
        simple = raw.split(".")[-1].split("$")[-1]
        if simple:
            classes.add(simple)
    return sorted(classes)


def extract_events(java_root: Path) -> list[str]:
    event_mgr = java_root / "Lua/LuaEventManager.java"
    if not event_mgr.is_file():
        return []
    text = event_mgr.read_text(encoding="utf-8", errors="ignore")
    return sorted(set(ADD_EVENT_RE.findall(text)))


def _count_params(params_text: str) -> int:
    stripped = params_text.strip()
    if not stripped:
        return 0
    depth = 0
    count = 1
    for ch in stripped:
        if ch in "<([":
            depth += 1
        elif ch in ">)]" and depth > 0:
            depth -= 1
        elif ch == "," and depth == 0:
            count += 1
    return count


def extract_global_api(java_root: Path) -> dict[str, list[int]]:
    lua_manager = java_root / "Lua/LuaManager.java"
    if not lua_manager.is_file():
        return {}
    text = lua_manager.read_text(encoding="utf-8", errors="ignore")
    api: dict[str, set[int]] = {}
    for m in LUA_METHOD_RE.finditer(text):
        attrs = m.group(1)
        if not GLOBAL_ATTR_RE.search(attrs):
            continue
        name_match = NAME_ATTR_RE.search(attrs)
        if not name_match:
            continue
        lua_name = name_match.group(1)
        # Find the parameter list of the immediately following Java method declaration.
        pos = m.end()
        brace_or_open = text.find("(", pos)
        if brace_or_open == -1 or brace_or_open - pos > 300:
            continue
        close_idx = text.find(")", brace_or_open + 1)
        if close_idx == -1:
            continue
        arity = _count_params(text[brace_or_open + 1 : close_idx])
        api.setdefault(lua_name, set()).add(arity)
    return {k: sorted(v) for k, v in sorted(api.items())}


def extract_network_info(java_root: Path) -> tuple[list[str], int | None]:
    packets_dir = java_root / "network/packets"
    packets: set[str] = set()
    if packets_dir.is_dir():
        for fp in packets_dir.rglob("*.java"):
            stem = fp.stem
            if stem not in ("INetworkPacket", "IDescriptor"):
                packets.add(stem)

    block_size: int | None = None
    global_mod_data = java_root / "world/moddata/GlobalModData.java"
    if global_mod_data.is_file():
        text = global_mod_data.read_text(encoding="utf-8", errors="ignore")
        bm = BLOCK_SIZE_RE.search(text)
        if bm:
            block_size = int(bm.group(1))
    return sorted(packets), block_size


def extract_class_methods(java_root: Path, fakes_path: Path) -> dict[str, list[str]]:
    rel_paths: set[str] = set(EXTRA_CONTRACT_CLASSES)
    if fakes_path.is_file():
        for _factory, classes, _methods in parse_annotated_factories(fakes_path):
            rel_paths.update(classes)
    methods_by_class: dict[str, list[str]] = {}
    for rel in sorted(rel_paths):
        java_file = java_root / rel
        if java_file.is_file():
            methods_by_class[rel] = sorted(extract_java_methods(java_file))
    return methods_by_class


def extract_contract(
    java_root: Path = DEFAULT_JAVA_ROOT,
    fakes_path: Path = DEFAULT_FAKES_PATH,
) -> dict[str, Any]:
    if not java_root.is_dir():
        raise FileNotFoundError(f"Decompiled Build 42 Java root not found: {java_root}")
    meta = read_baseline_manifest(java_root)
    packets, block_size = extract_network_info(java_root)
    return {
        "schema": "psychopatz.b42-contract.v1",
        "steam_build_id": meta["steam_build_id"],
        "jar_sha256": meta["jar_sha256"],
        "decompiler_version": meta["decompiler_version"],
        "exposed_classes": extract_exposed_classes(java_root),
        "events": extract_events(java_root),
        "global_api": extract_global_api(java_root),
        "network_packets": packets,
        "global_mod_data_block_size": block_size,
        "class_methods": extract_class_methods(java_root, fakes_path),
    }


def render_lua_set(items: list[str]) -> str:
    lines = [
        "-- Auto-generated by tools/test_kernel/py/b42_contract_extractor.py; do not hand-edit.",
        "return {",
    ]
    for item in items:
        lines.append(f'    ["{item}"] = true,')
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def render_exposed_lua(exposed_classes: list[str]) -> str:
    return render_lua_set(exposed_classes)


def render_events_lua(events: list[str]) -> str:
    return render_lua_set(events)


def write_contract_artifacts(
    core_repo: Path,
    java_root: Path = DEFAULT_JAVA_ROOT,
) -> tuple[Path, Path]:
    fakes_path = core_repo / "tools/test_kernel/lua/pz_boundary_fakes.lua"
    contract = extract_contract(java_root=java_root, fakes_path=fakes_path)
    snapshot_path = core_repo / "tools/test_kernel/b42_contract_snapshot.json"
    exposed_lua_path = core_repo / "tools/test_kernel/lua/b42_exposed_classes.lua"
    events_lua_path = core_repo / "tools/test_kernel/lua/b42_events.lua"
    snapshot_path.write_text(json.dumps(contract, indent=2) + "\n", encoding="utf-8")
    exposed_lua_path.write_text(render_exposed_lua(contract["exposed_classes"]), encoding="utf-8")
    events_lua_path.write_text(render_events_lua(contract["events"]), encoding="utf-8")
    return snapshot_path, exposed_lua_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--java-root", type=Path, default=DEFAULT_JAVA_ROOT)
    parser.add_argument("--core-repo", type=Path, default=CORE_TEST_KERNEL_DIR.parents[1])
    parser.add_argument("--write", action="store_true", help="Write snapshot JSON and Lua exposed table")
    args = parser.parse_args(argv)

    if args.write:
        snap, lua_out = write_contract_artifacts(args.core_repo.resolve(), args.java_root)
        data = json.loads(snap.read_text(encoding="utf-8"))
        print(
            f"Wrote {snap.name} & {lua_out.name}: "
            f"exposed={len(data['exposed_classes'])}, events={len(data['events'])}, "
            f"globals={len(data['global_api'])}, packets={len(data['network_packets'])}, "
            f"classes={len(data['class_methods'])}"
        )
        return 0

    data = extract_contract(args.java_root, args.core_repo / "tools/test_kernel/lua/pz_boundary_fakes.lua")
    print(
        f"Extracted B42 contract: exposed={len(data['exposed_classes'])}, "
        f"events={len(data['events'])}, globals={len(data['global_api'])}, "
        f"packets={len(data['network_packets'])}, classes={len(data['class_methods'])}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
