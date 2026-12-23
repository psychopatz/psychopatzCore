#!/usr/bin/env python3
"""Generate EmmyLua Build 42 type stubs + full API JSON directly from projectzomboid.jar via javap."""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

DEFAULT_PZ_DIR = Path(
    os.environ.get(
        "PZ_GAME_DIR",
        "/home/psychopatz/.steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid",
    )
)
DEFAULT_DECOMPILED_ZOMBIE = Path(
    os.environ.get(
        "PZ_DECOMPILER_JAVA_ROOT",
        "/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie",
    )
)

IMPORT_RE = re.compile(r"^\s*import\s+([A-Za-z0-9_.$]+)\s*;", re.M)
SET_EXPOSED_RE = re.compile(r"\bsetExposed\s*\(\s*([A-Za-z0-9_$.]+)\.class\s*\)")
ADD_EVENT_RE = re.compile(r'\bAddEvent\s*\(\s*"([^"]+)"\s*\)')
LUA_METHOD_BLOCK_RE = re.compile(
    r"@LuaMethod\(([^)]*)\)\s*(?:@\w+(?:\([^)]*\))?\s*)*"
    r"public\s+(?:static\s+)?(?:final\s+)?([A-Za-z0-9_<>\[\].$,\s?]+?)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)"
)
NAME_ATTR_RE = re.compile(r'\bname\s*=\s*"([^"]+)"')
GLOBAL_ATTR_RE = re.compile(r"\bglobal\s*=\s*true\b")

JAVAP_HEADER_RE = re.compile(
    r"^\s*(?:public\s+)?(?:abstract\s+|final\s+)?(?:class|interface|enum)\s+([A-Za-z0-9_.$]+)"
    r"(?:<[^>]*>)?(?:\s+extends\s+([A-Za-z0-9_.$]+)(?:<[^>]*>)?)?"
    r"(?:\s+implements\s+([^{]+))?\s*\{"
)
JAVAP_METHOD_RE = re.compile(
    r"^\s*(?:public\s+)?(static\s+)?(?:final\s+|abstract\s+|synchronized\s+|native\s+|default\s+)*"
    r"([A-Za-z0-9_.$<>\[\], ?]+?)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)"
)
JAVAP_FIELD_RE = re.compile(
    r"^\s*(?:public\s+)(static\s+)?(?:final\s+)?([A-Za-z0-9_.$<>\[\], ?]+?)\s+([A-Za-z_][A-Za-z0-9_]*)\s*;"
)

LUA_KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function",
    "goto", "if", "in", "local", "nil", "not", "or", "repeat", "return", "then",
    "true", "until", "while",
}


def read_steam_build_id(pz_dir: Path, decompiled_zombie: Path) -> str:
    for cand in (
        decompiled_zombie.parent.parent / "baseline-manifest.json",
        decompiled_zombie.parent / "baseline-manifest.json",
    ):
        if cand.is_file():
            try:
                data = json.loads(cand.read_text(encoding="utf-8"))
                bid = data.get("game_fingerprint", {}).get("steam_build_id")
                if bid:
                    return str(bid)
            except (OSError, ValueError):
                pass
    # Fallback to Steam appmanifest if available
    appmanifest = pz_dir.parent.parent.parent / "appmanifest_108600.acf"
    if appmanifest.is_file():
        m = re.search(r'"buildid"\s+"(\d+)"', appmanifest.read_text(encoding="utf-8", errors="ignore"))
        if m:
            return m.group(1)
    return "unknown"


def java_type_to_lua(jtype: str) -> str:
    t = jtype.strip()
    # Strip generics for simple EmmyLua compatibility
    t_no_gen = re.sub(r"<.*>", "", t).strip()
    is_array = t_no_gen.endswith("[]")
    base = t_no_gen.rstrip("[]").strip()
    simple = base.split(".")[-1].replace("$", ".")
    if simple in ("void", ""):
        return "nil"
    if simple in ("boolean", "Boolean"):
        out = "boolean"
    elif simple in ("int", "long", "float", "double", "short", "byte", "Integer", "Long", "Float", "Double", "Short", "Byte", "Number"):
        out = "number"
    elif simple in ("String", "CharSequence", "char", "Character"):
        out = "string"
    elif simple in ("Object",):
        out = "any"
    elif simple in ("KahluaTable", "KahluaTableImpl", "Map", "HashMap"):
        out = "table"
    else:
        out = simple
    if is_array:
        return f"{out}[]"
    return out


def sanitize_param_name(name: str, idx: int) -> str:
    clean = re.sub(r"[^A-Za-z0-9_]", "", name)
    if not clean or clean[0].isdigit() or clean in LUA_KEYWORDS:
        return f"arg{idx}"
    return clean


def resolve_exposed_classes(jar_path: Path, lua_manager_java: Path) -> list[str]:
    text = lua_manager_java.read_text(encoding="utf-8", errors="ignore")
    imports: dict[str, str] = {}
    wildcard_pkgs: list[str] = ["zombie.Lua", "java.lang"]
    for imp in IMPORT_RE.findall(text):
        if imp.endswith(".*"):
            wildcard_pkgs.append(imp[:-2])
        else:
            imports[imp.split(".")[-1]] = imp

    with zipfile.ZipFile(jar_path) as zf:
        all_classes = {
            name[:-6].replace("/", ".")
            for name in zf.namelist()
            if name.endswith(".class")
        }
    by_simple: dict[str, list[str]] = {}
    for fq in all_classes:
        simp = fq.split(".")[-1].split("$")[-1]
        by_simple.setdefault(simp, []).append(fq)

    resolved: set[str] = set()
    for raw in SET_EXPOSED_RE.findall(text):
        if raw in all_classes:
            resolved.add(raw)
            continue
        if raw in imports:
            resolved.add(imports[raw])
            continue
        # Inner class syntax Foo.Bar -> Foo$Bar
        parts = raw.split(".")
        if len(parts) == 2 and parts[0] in imports:
            cand = f"{imports[parts[0]]}${parts[1]}"
            if cand in all_classes:
                resolved.add(cand)
                continue
        found = None
        for pkg in wildcard_pkgs:
            cand = f"{pkg}.{raw}"
            if cand in all_classes:
                found = cand
                break
        if found:
            resolved.add(found)
        elif raw in by_simple:
            # Prefer zombie.* over JDK/third-party on collision
            cands = sorted(by_simple[raw], key=lambda c: (0 if c.startswith("zombie.") else 1, c))
            resolved.add(cands[0])
    return sorted(resolved)


def run_javap_batch(jar_path: Path, classes: list[str]) -> str:
    if not classes:
        return ""
    proc = subprocess.run(
        ["javap", "-cp", str(jar_path), "-public", *classes],
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.stdout


def parse_javap_output(text: str) -> dict[str, dict[str, Any]]:
    result: dict[str, dict[str, Any]] = {}
    current_fq: str | None = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("Compiled from"):
            continue
        hm = JAVAP_HEADER_RE.match(raw)
        if hm:
            current_fq = hm.group(1)
            extends_raw = hm.group(2)
            impls_raw = hm.group(3)
            parents: list[str] = []
            if extends_raw and extends_raw != "java.lang.Object":
                parents.append(extends_raw.split(".")[-1].replace("$", "."))
            if impls_raw:
                for p in impls_raw.split(","):
                    p_clean = re.sub(r"<.*>", "", p).strip()
                    if p_clean:
                        parents.append(p_clean.split(".")[-1].replace("$", "."))
            result[current_fq] = {
                "simple": current_fq.split(".")[-1].replace("$", "."),
                "parents": parents,
                "methods": {},
                "fields": {},
            }
            continue
        if not current_fq or line == "}":
            continue
        mm = JAVAP_METHOD_RE.match(raw)
        if mm:
            is_static = bool(mm.group(1))
            ret_type = mm.group(2).strip()
            mname = mm.group(3)
            params_raw = mm.group(4).strip()
            if mname in LUA_KEYWORDS or mname == current_fq.split(".")[-1].split("$")[-1]:
                continue
            params = []
            if params_raw:
                depth = 0
                cur = []
                for ch in params_raw:
                    if ch in "<([":
                        depth += 1
                    elif ch in ">)]":
                        depth -= 1
                    if ch == "," and depth == 0:
                        params.append("".join(cur).strip())
                        cur = []
                    else:
                        cur.append(ch)
                if cur:
                    params.append("".join(cur).strip())
            lua_params = [java_type_to_lua(p) for p in params]
            lua_ret = java_type_to_lua(ret_type)
            entry = result[current_fq]["methods"].setdefault(mname, [])
            sig = {"static": is_static, "params": lua_params, "ret": lua_ret}
            if sig not in entry:
                entry.append(sig)
            continue
        fm = JAVAP_FIELD_RE.match(raw)
        if fm:
            ftype = java_type_to_lua(fm.group(2))
            fname = fm.group(3)
            if fname not in LUA_KEYWORDS:
                result[current_fq]["fields"][fname] = ftype
    return result


def extract_lua_globals_and_events(decompiled_zombie: Path) -> tuple[dict[str, list[dict[str, Any]]], list[str]]:
    lua_manager = decompiled_zombie / "Lua/LuaManager.java"
    globals_map: dict[str, list[dict[str, Any]]] = {}
    if lua_manager.is_file():
        text = lua_manager.read_text(encoding="utf-8", errors="ignore")
        for m in LUA_METHOD_BLOCK_RE.finditer(text):
            attrs, ret_raw, java_name, params_raw = m.groups()
            if not GLOBAL_ATTR_RE.search(attrs):
                continue
            nm = NAME_ATTR_RE.search(attrs)
            lua_name = nm.group(1) if nm else java_name
            if lua_name in LUA_KEYWORDS:
                continue
            params: list[tuple[str, str]] = []
            if params_raw.strip():
                depth = 0
                parts: list[str] = []
                cur: list[str] = []
                for ch in params_raw:
                    if ch in "<([":
                        depth += 1
                    elif ch in ">)]":
                        depth -= 1
                    if ch == "," and depth == 0:
                        parts.append("".join(cur).strip())
                        cur = []
                    else:
                        cur.append(ch)
                if cur:
                    parts.append("".join(cur).strip())
                for idx, p in enumerate(parts, 1):
                    tokens = p.replace("final ", "").split()
                    if len(tokens) >= 2:
                        ptype = java_type_to_lua(" ".join(tokens[:-1]))
                        pname = sanitize_param_name(tokens[-1], idx)
                    else:
                        ptype = java_type_to_lua(p)
                        pname = f"arg{idx}"
                    params.append((pname, ptype))
            globals_map.setdefault(lua_name, []).append(
                {"params": params, "ret": java_type_to_lua(ret_raw)}
            )

    events: list[str] = []
    event_mgr = decompiled_zombie / "Lua/LuaEventManager.java"
    if event_mgr.is_file():
        events = sorted(set(ADD_EVENT_RE.findall(event_mgr.read_text(encoding="utf-8", errors="ignore"))))
    return globals_map, events


def emit_emmylua_stubs(
    out_path: Path,
    steam_build_id: str,
    class_api: dict[str, dict[str, Any]],
    globals_map: dict[str, list[dict[str, Any]]],
    events: list[str],
) -> None:
    lines: list[str] = [
        "---@meta",
        f"-- Auto-generated PZ Build 42 API stubs (steam_build_id={steam_build_id})",
        f"-- Classes: {len(class_api)} | Globals: {len(globals_map)} | Events: {len(events)}",
        "",
    ]

    defined_simple: set[str] = {info["simple"] for info in class_api.values()}
    # Track emitted simple names to avoid duplicates on rare collisions
    emitted_simple: set[str] = set()
    for fq in sorted(class_api):
        info = class_api[fq]
        simple = info["simple"]
        if simple in emitted_simple or not re.match(r"^[A-Za-z_][A-Za-z0-9_.]*$", simple):
            continue
        emitted_simple.add(simple)
        parents = [p for p in info["parents"] if p in defined_simple and p != simple]
        if parents:
            lines.append(f"---@class {simple}: {', '.join(parents[:3])}")
        else:
            lines.append(f"---@class {simple}")
        for fname in sorted(info["fields"]):
            lines.append(f"---@field {fname} {info['fields'][fname]}")
        # Emit exposed classes/enums as globals so UIFont, IsoPlayer, GameClient, etc. resolve cleanly.
        lines.append(f"{simple.replace('.', '_')} = {{}}")
        for mname in sorted(info["methods"]):
            sigs = info["methods"][mname]
            primary = sigs[0]
            for ov in sigs[1:]:
                ov_args = ", ".join(f"arg{i}: {pt}" for i, pt in enumerate(ov["params"], 1))
                lines.append(f"---@overload fun({ov_args}): {ov['ret']}")
            param_names = []
            for i, pt in enumerate(primary["params"], 1):
                pname = f"arg{i}"
                param_names.append(pname)
                lines.append(f"---@param {pname} {pt}")
            lines.append(f"---@return {primary['ret']}")
            sep = "." if primary["static"] else ":"
            lines.append(f"function {simple.replace('.', '_')}{sep}{mname}({', '.join(param_names)}) end")
        lines.append("")

    # Events table
    lines.append("---@class PZEventHandle")
    lines.append("---@field Add fun(fn: fun(...))")
    lines.append("---@field Remove fun(fn: fun(...))")
    lines.append("")
    lines.append("---@class Events")
    for ev in events:
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", ev):
            lines.append(f"---@field {ev} PZEventHandle")
    lines.append("Events = {}")
    lines.append("")

    # Global @LuaMethod functions
    for gname in sorted(globals_map):
        if not re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", gname):
            continue
        sigs = globals_map[gname]
        primary = sigs[0]
        for ov in sigs[1:]:
            ov_args = ", ".join(f"{pn}: {pt}" for pn, pt in ov["params"])
            lines.append(f"---@overload fun({ov_args}): {ov['ret']}")
        for pn, pt in primary["params"]:
            lines.append(f"---@param {pn} {pt}")
        lines.append(f"---@return {primary['ret']}")
        lines.append(f"function {gname}({', '.join(pn for pn, _ in primary['params'])}) end")
    lines.append("")

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines), encoding="utf-8")


def generate_stubs(
    pz_dir: Path = DEFAULT_PZ_DIR,
    decompiled_zombie: Path = DEFAULT_DECOMPILED_ZOMBIE,
    out_dir: Path | None = None,
) -> dict[str, Any]:
    jar_path = pz_dir / "projectzomboid.jar"
    lua_manager = decompiled_zombie / "Lua/LuaManager.java"
    if out_dir is None:
        out_dir = Path(__file__).resolve().parents[2] / ".cache" / "pz_pinpointer"
    out_dir.mkdir(parents=True, exist_ok=True)

    steam_build_id = read_steam_build_id(pz_dir, decompiled_zombie)
    exposed = resolve_exposed_classes(jar_path, lua_manager)

    batch_size = 80
    batches = [exposed[i : i + batch_size] for i in range(0, len(exposed), batch_size)]
    class_api: dict[str, dict[str, Any]] = {}
    with ThreadPoolExecutor(max_workers=4) as pool:
        for output in pool.map(lambda b: run_javap_batch(jar_path, b), batches):
            class_api.update(parse_javap_output(output))

    globals_map, events = extract_lua_globals_and_events(decompiled_zombie)

    stubs_path = out_dir / "b42_stubs.d.lua"
    api_json_path = out_dir / "b42_full_api.json"
    emit_emmylua_stubs(stubs_path, steam_build_id, class_api, globals_map, events)

    api_payload = {
        "steam_build_id": steam_build_id,
        "exposed_classes_count": len(class_api),
        "globals_count": len(globals_map),
        "events_count": len(events),
        "events": events,
        "globals": {
            k: [{"params": [pt for _, pt in s["params"]], "ret": s["ret"]} for s in v]
            for k, v in globals_map.items()
        },
        "classes": class_api,
    }
    api_json_path.write_text(json.dumps(api_payload, indent=2), encoding="utf-8")
    return {
        "steam_build_id": steam_build_id,
        "stubs_path": str(stubs_path),
        "api_json_path": str(api_json_path),
        "classes": len(class_api),
        "total_methods": sum(len(c["methods"]) for c in class_api.values()),
        "globals": len(globals_map),
        "events": len(events),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Generate PZ B42 EmmyLua stubs + API snapshot via javap.")
    parser.add_argument("--pz-dir", type=Path, default=DEFAULT_PZ_DIR)
    parser.add_argument("--decompiled", type=Path, default=DEFAULT_DECOMPILED_ZOMBIE)
    parser.add_argument("--out-dir", type=Path, default=None)
    args = parser.parse_args(argv)
    summary = generate_stubs(args.pz_dir, args.decompiled, args.out_dir)
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
